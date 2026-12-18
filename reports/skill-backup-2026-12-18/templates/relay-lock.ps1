<#
.SYNOPSIS
  Relay chain cross-session mutex lock (agentask-relay kit).

.DESCRIPTION
  Guarantees that at most ONE relay session may act as writer for a project.
  The lock is a single file created with CreateNew semantics, which is atomic
  on NTFS: the loser of a race gets IOException instead of overwriting.

  Lock file contents (ASCII JSON):
    holder      : session id or "start-relay:<pid>" that owns the lock
    prev_holder : previous owner, for audit trail
    stage       : stage number the owner is working on
    title       : human readable title
    acquired_at : ISO8601
    heartbeat_at: ISO8601, refreshed by -Action renew
    ttl_seconds : stale threshold

  A lock whose heartbeat is older than ttl is considered abandoned and is
  taken over (the stale file is kept as .stale.<epoch_ms> for forensics). The
  ttl comes from the runtime descriptor the installer stamped next to this
  script (lock_ttl_seconds); a caller that passes -TtlSeconds explicitly
  overrides it, and a lock that was written with a ttl keeps that ttl when it
  is renewed. A lock whose heartbeat cannot be read, or whose heartbeat lies
  in the future, is treated like an abandoned lock: nobody can prove that its
  holder is alive.

  HAND-OVER GATE (the reason a stopped foreground cannot start a second ring)
    A link may start the next link only after it has taken a one-time permit:
      relay-lock.ps1 -Action prespawn -SessionId <me> -Stage <next stage>
    prespawn refuses when the chain is stopped, when the lock belongs to
    another session, when a background job registered by this session is still
    alive, or when an unused, unexpired permit is outstanding. The printed
    nonce must travel inside the next prompt; the next link consumes it as its
    first action:
      relay-lock.ps1 -Action verify -SessionId <me> -Nonce <nonce>
    verify re-checks the permit, rotates the lock onto the new session and
    marks the permit consumed. The nonce is not optional: a verify without it
    is refused, because a call that carries no proof proves nothing. The same
    rule guards the hand-over: -Action adopt refuses without an outstanding
    permit and with a wrong nonce, and it refuses while the chain is stopped.
    A duplicate ring (same prompt, spawned twice)
    therefore loses: the second verify finds the permit consumed, the first
    verify already moved the lock, and the second session must stop without
    writing anything. A session whose foreground was stopped but whose
    background job wakes up again cannot spawn either: it is no longer the
    holder, it has no permit, or it still holds the one it never consumed.

  SIBLING STATE FILES (same directory as the lock)
    .spawn-permit.json : one-time spawn permit, ttl 300s
    .jobs.json         : background jobs registered by a session (pid + owner)
    .stop              : stop sentinel; whoever creates it stops the chain.
                         -Action stop-clear marks it cleared instead of
                         deleting it, so the audit trail survives.

.EXAMPLE
  pwsh -NoProfile -File relay-lock.ps1 -Action acquire -Stage 1 -Title relay-1
  pwsh -NoProfile -File relay-lock.ps1 -Action renew
  pwsh -NoProfile -File relay-lock.ps1 -Action adopt -SessionId mvs_xxx -Nonce <nonce from SPAWN_PERMIT>
  pwsh -NoProfile -File relay-lock.ps1 -Action prespawn -SessionId mvs_xxx -Stage 2
  pwsh -NoProfile -File relay-lock.ps1 -Action verify -SessionId mvs_yyy -Nonce <nonce>
  pwsh -NoProfile -File relay-lock.ps1 -Action stop-mark -SessionId mvs_xxx -Note "human stop"
  pwsh -NoProfile -File relay-lock.ps1 -Action job-register -SessionId mvs_xxx -ProcId 4242
  pwsh -NoProfile -File relay-lock.ps1 -Action job-clear -ProcId 4242
  pwsh -NoProfile -File relay-lock.ps1 -Action gate-status
  pwsh -NoProfile -File relay-lock.ps1 -Action release
  pwsh -NoProfile -File relay-lock.ps1 -Action status
#>
param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('acquire', 'renew', 'release', 'status', 'adopt', 'prespawn', 'verify', 'stop-mark', 'stop-clear', 'job-register', 'job-clear', 'gate-status', 'inflight-check', 'inflight-claim', 'inflight-record', 'inflight-beat', 'inflight-clear')]
  [string]$Action,

  [string]$SessionId = '',
  [string]$Title = '',
  [int]$Stage = 0,
  # 0 means the caller did not choose a ttl. The effective value then comes from
  # the runtime descriptor the installer stamped and falls back to the built-in
  # default; a number that is passed always wins.
  [int]$TtlSeconds = 0,
  [string]$LockPath = '',
  [string]$Nonce = '',
  [int]$ProcId = 0,
  # The driver that starts the runtime records its own pid too (B49). With two
  # pids on the attempt the gate can tell a dead attempt from a quiet one: a
  # driver that was killed leaves two processes that are both gone, and that is
  # hard evidence, not a guess.
  [int]$DriverPid = 0,
  [string]$Note = '',
  # In-flight bookkeeping (B43). The attempt id names one recorded attempt of
  # one stage, the state is starting/running/finished/failed/cleared (R3: the
  # state starting is what the claim writes, the state running is what a
  # heartbeat turns it into, and the terminal state is written once) and the
  # output file is the evidence that the attempt is still alive. The heartbeat
  # fields (last_beat_at, beats) tell a running attempt from a stuck one.
  [string]$AttemptId = '',
  [string]$State = '',
  [string]$OutputFile = '',
  [string]$Runtime = '',
  [string]$Model = ''
)

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if ([string]::IsNullOrWhiteSpace($LockPath)) {
  $LockPath = Join-Path $repoRoot 'docs\relay\.relay.lock'
}

$lockDir = Split-Path -Parent $LockPath
if ([string]::IsNullOrWhiteSpace($lockDir)) { $lockDir = '.' }
$permitPath = Join-Path $lockDir '.spawn-permit.json'
$jobPath = Join-Path $lockDir '.jobs.json'
$stopPath = Join-Path $lockDir '.stop'
$permitTtlSeconds = 300
# The in-flight ledger (B43): one record per attempt of one stage. It lives next
# to the lock, because it is the state of the same chain.
$inflightPath = Join-Path $lockDir '.spawn-inflight.json'
# The claim of an attempt is serialised through this file, so that two drivers
# that race for the same stage cannot both pass the gate.
$inflightLockPath = Join-Path $lockDir '.spawn-inflight.lock'
# An attempt whose output has not moved for this long is called stale. A stale
# attempt is NOT retried automatically: the gate refuses it and a human decides.
$inflightStaleSeconds = 1800
# The age of the output file is a weak signal: a long running attempt keeps
# quiet while it works, so a healthy attempt of a long batch looks old. The
# hard ceiling is the last resort: only past it an attempt without a process
# is called dead. (B46)
$inflightHardSeconds = 7200
$bootstrapHolderPrefix = 'start-relay:'
# The ttl has to outlast the longest atomic action of one link. A test run that
# takes 35 minutes outlived the old 30 minute ttl, and the lock expired
# underneath it: in that window anybody could take the chain over while it was
# still writing. 90 minutes leaves room for a long run and for the reminder
# that comes with renew_after.
$defaultTtlSeconds = 5400
# The runtime descriptor the installer stamped lives next to this script. It
# carries the project level ttl (lock_ttl_seconds), so that the installer
# parameter is not a dead one and no caller has to remember the number.
$descriptorPath = Join-Path $PSScriptRoot 'relay-runtime.json'

function Get-LockRecord {
  param([string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  try {
    return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
  } catch {
    return $null
  }
}

function Save-LockRecord {
  param([string]$Path, $Record)
  $json = $Record | ConvertTo-Json -Depth 4
  $tmp = "$Path.tmp"
  [IO.File]::WriteAllText($tmp, $json, [Text.UTF8Encoding]::new($false))
  Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function New-LockAtomically {
  param([string]$Path, $Record)
  $json = $Record | ConvertTo-Json -Depth 4
  try {
    $fs = [IO.File]::Open($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
  } catch [System.IO.IOException] {
    return $false
  }
  try {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
    $fs.Write($bytes, 0, $bytes.Length)
    $fs.Flush($true)
  } finally {
    $fs.Dispose()
  }
  return $true
}

function New-LockRecord {
  param([string]$Holder, [string]$PrevHolder, [int]$StageNo, [string]$TaskTitle, [int]$Ttl)
  $nowRec = [DateTimeOffset]::Now
  return [ordered]@{
    holder       = $Holder
    prev_holder  = $PrevHolder
    stage        = $StageNo
    title        = $TaskTitle
    acquired_at  = $nowRec.ToString('o')
    heartbeat_at = $nowRec.ToString('o')
    ttl_seconds  = $Ttl
    # When the holder should renew. Half of the ttl leaves room for the renew
    # to happen before the lock expires, even when a link is busy for a while.
    renew_after  = $nowRec.AddSeconds([Math]::Max(60, [int]($Ttl / 2))).ToString('o')
    repo_root    = $repoRoot
  }
}

function Read-JsonFile {
  param([string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  try {
    return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
  } catch {
    return $null
  }
}

function Get-RecordHeartbeat {
  param($Record)
  if ($null -eq $Record) { return $null }
  $raw = ''
  try { $raw = [string]$Record.heartbeat_at } catch { $raw = '' }
  if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
  $parsed = [DateTimeOffset]::MinValue
  if (-not [DateTimeOffset]::TryParse($raw, [ref]$parsed)) { return $null }
  return $parsed
}

function Get-RecordTtl {
  param($Record)
  if ($null -eq $Record) { return 0 }
  try { return [int]$Record.ttl_seconds } catch { return 0 }
}

# The ttl of a lock is a project level decision: the installer stamps it into
# the runtime descriptor, a caller may pass it explicitly, and a lock that was
# written with a ttl keeps that ttl when it is renewed. Precedence: explicit
# parameter, recorded value, descriptor, built-in default.
function Resolve-EffectiveTtl {
  param([int]$RecordedTtl = 0)
  if ($TtlSeconds -gt 0) { return @{ Value = $TtlSeconds; Source = 'parameter' } }
  if ($RecordedTtl -gt 0) { return @{ Value = $RecordedTtl; Source = 'recorded' } }
  $descriptorTtl = 0
  $descriptor = Read-JsonFile -Path $descriptorPath
  if ($null -ne $descriptor) {
    try { $descriptorTtl = [int]$descriptor.lock_ttl_seconds } catch { $descriptorTtl = 0 }
  }
  if ($descriptorTtl -gt 0) { return @{ Value = $descriptorTtl; Source = 'descriptor' } }
  return @{ Value = $defaultTtlSeconds; Source = 'default' }
}

function Write-JsonAtomic {
  param([string]$Path, $Record)
  $json = $Record | ConvertTo-Json -Depth 6
  $tmp = "$Path.tmp"
  [IO.File]::WriteAllText($tmp, $json, [Text.UTF8Encoding]::new($false))
  Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Test-StopActive {
  if (-not (Test-Path -LiteralPath $stopPath)) { return $false }
  $stopRec = Read-JsonFile -Path $stopPath
  if ($null -eq $stopRec) { return $true }
  return [string]::IsNullOrWhiteSpace([string]$stopRec.cleared_at)
}

function Get-StopNote {
  $stopRec = Read-JsonFile -Path $stopPath
  if ($null -eq $stopRec) { return '' }
  return [string]$stopRec.note
}

function Get-LiveJobPids {
  param([string]$Owner)
  $result = @()
  $doc = Read-JsonFile -Path $jobPath
  if ($null -eq $doc) { return $result }
  foreach ($job in @($doc.jobs)) {
    if ($null -eq $job) { continue }
    if (-not [string]::IsNullOrWhiteSpace($Owner) -and [string]$job.owner -ne $Owner) { continue }
    if ([string]$job.state -eq 'done') { continue }
    $procId = 0
    if (-not [int]::TryParse([string]$job.pid, [ref]$procId)) { continue }
    if ($null -ne (Get-Process -Id $procId -ErrorAction SilentlyContinue)) { $result += [string]$procId }
  }
  return $result
}

function Test-PermitExpired {
  param($Permit, $Now)
  try {
    return (([DateTimeOffset]::Parse([string]$Permit.expires_at)) -le $Now)
  } catch {
    return $true
  }
}

# --- the in-flight ledger (B43) ------------------------------------------------
# Every attempt of a stage is written here before the child process starts, so
# that the next attempt of the same stage can be refused while the previous one
# is alive. The record is never deleted: a cleared attempt stays as history.
function Get-InflightDoc {
  $doc = Read-JsonFile -Path $inflightPath
  if ($null -eq $doc) { return [ordered]@{ updated_at = ''; attempts = @() } }
  $list = @()
  if ($null -ne $doc.attempts) { $list = @($doc.attempts | Where-Object { $null -ne $_ }) }
  return [ordered]@{ updated_at = [string]$doc.updated_at; attempts = $list }
}

function Save-InflightDoc {
  param($Doc)
  $Doc.updated_at = $now.ToString('o')
  Write-JsonAtomic -Path $inflightPath -Record $Doc
}

function Get-AttemptStage([object]$Attempt) {
  $v = 0
  if ([int]::TryParse([string]$Attempt.stage, [ref]$v)) { return $v }
  return 0
}

# The heartbeat of an attempt (R3). The state machine used to have only
# starting and the terminal states, so a reader could not tell a running
# attempt from a stuck one. The beat closes that gap: last_beat_at says when
# the attempt was last seen alive and beats counts how often that happened.
function Get-AttemptBeatStamp {
  param($Attempt)
  if ($null -eq $Attempt) { return '' }
  $raw = ''
  try { $raw = [string]$Attempt.last_beat_at } catch { $raw = '' }
  if ([string]::IsNullOrWhiteSpace($raw)) { return '' }
  # A stamp that came back from the json file is a DateTime, and a DateTime
  # prints in the shape of the machine. The reader wants the same ISO shape the
  # writer used, so the stamp goes back to ISO here.
  $value = $null
  try { $value = $Attempt.last_beat_at } catch { $value = $null }
  if ($value -is [datetime]) {
    try { return ([datetimeoffset]$value).ToString('o') } catch { }
  }
  return $raw
}

function Get-AttemptBeatCount {
  param($Attempt)
  if ($null -eq $Attempt) { return 0 }
  $v = 0
  if (-not [int]::TryParse([string]$Attempt.beats, [ref]$v)) { return 0 }
  return $v
}

# The age of the last beat in seconds. A missing or unreadable beat is -1, so
# a reader never mistakes "no beat at all" for "a beat just now".
function Get-AttemptBeatAge {
  param($Attempt, [DateTimeOffset]$Now)
  $stamp = Get-AttemptBeatStamp -Attempt $Attempt
  if ([string]::IsNullOrWhiteSpace($stamp)) { return -1 }
  $parsed = [DateTimeOffset]::MinValue
  if (-not [DateTimeOffset]::TryParse($stamp, [ref]$parsed)) { return -1 }
  $age = ($Now - $parsed).TotalSeconds
  if ($age -lt 0) { return 0 }
  return [int]$age
}

# The two heartbeat fields as they are printed by the gate. The existing
# fields of the line stay exactly where they were; these two are appended.
function Get-AttemptBeatFields {
  param($Attempt, [DateTimeOffset]$Now)
  $stamp = Get-AttemptBeatStamp -Attempt $Attempt
  $shown = if ([string]::IsNullOrWhiteSpace($stamp)) { '-' } else { $stamp }
  return ('last_beat_at=' + $shown + ' beat_age_s=' + (Get-AttemptBeatAge -Attempt $Attempt -Now $Now))
}

# The liveness of an attempt has three states (B46).
#   live    hard evidence that it is running: its runtime process is there, its
#           driver process is there, or its output file moved recently and
#           carries no end marker.
#   suspect weak evidence only: the output file is missing or stopped moving,
#           but the attempt itself is younger than the hard ceiling. A long
#           test batch keeps quiet while it works, so this state must not be
#           read as death (that once made the doctor report a false
#           "stage_session_dead" on a live chain).
#   dead    hard evidence that it is gone: a terminal state, both recorded
#           processes gone (B49), an end marker in the output file, or the hard
#           ceiling is passed.
function Get-AttemptDeathProof {
  # The proof needs BOTH pids and both processes gone (B49). One missing pid is
  # not proof: the runtime process may be gone while the worker that writes the
  # output is still running, and that worker is the one that matters.
  param($Attempt)
  $runtimePid = 0
  if (-not [int]::TryParse([string]$Attempt.pid, [ref]$runtimePid)) { $runtimePid = 0 }
  $driverPid = 0
  if (-not [int]::TryParse([string]$Attempt.driver_pid, [ref]$driverPid)) { $driverPid = 0 }
  if ($runtimePid -le 0 -or $driverPid -le 0) { return '' }
  if ($null -ne (Get-Process -Id $runtimePid -ErrorAction SilentlyContinue)) { return '' }
  if ($null -ne (Get-Process -Id $driverPid -ErrorAction SilentlyContinue)) { return '' }
  return 'runtime_and_driver_processes_gone'
}
function Get-AttemptLiveness {
  param($Attempt, [DateTimeOffset]$Now)
  $state = [string]$Attempt.state
  if ($state -eq 'finished' -or $state -eq 'failed' -or $state -eq 'cleared') { return 'dead' }
  $procId = 0
  if ([int]::TryParse([string]$Attempt.pid, [ref]$procId) -and $procId -gt 0) {
    if ($null -ne (Get-Process -Id $procId -ErrorAction SilentlyContinue)) { return 'live' }
  }
  $driverPid = 0
  if ([int]::TryParse([string]$Attempt.driver_pid, [ref]$driverPid) -and $driverPid -gt 0) {
    if ($null -ne (Get-Process -Id $driverPid -ErrorAction SilentlyContinue)) { return 'live' }
  }
  # The death proof comes BEFORE the age rules (B49). An attempt whose driver was
  # killed a minute ago still has a fresh output file, so the age rule alone
  # would call it live; and a long running attempt stops moving its output
  # file, so the age rule alone would call a healthy attempt dead.
  if ((Get-AttemptDeathProof -Attempt $Attempt) -ne '') { return 'dead' }
  $outFile = [string]$Attempt.output_file
  if (-not [string]::IsNullOrWhiteSpace($outFile) -and (Test-Path -LiteralPath $outFile -PathType Leaf)) {
    try {
      $text = [IO.File]::ReadAllText($outFile)
      if ($text -match 'SPAWN_EXIT') { return 'dead' }
      $stamp = [DateTimeOffset]$((Get-Item -LiteralPath $outFile).LastWriteTime)
      $age = ($Now - $stamp).TotalSeconds
      if ($age -ge 0 -and $age -le $inflightStaleSeconds) { return 'live' }
    } catch {
    }
  }
  # The output file is missing, or it did not move for a while. That alone
  # does not prove death: an attempt keeps quiet while it works, and its output
  # file does not exist yet in the first moments. The hard ceiling of the
  # attempt itself is the last resort. (B46)
  $startedAt = [DateTimeOffset]::MinValue
  if ([DateTimeOffset]::TryParse([string]$Attempt.started_at, [ref]$startedAt)) {
    $runAge = ($Now - $startedAt).TotalSeconds
    if ($runAge -ge 0 -and $runAge -le $inflightHardSeconds) { return 'suspect' }
  }
  return 'dead'
}

# A live or suspect attempt blocks a second writer of its stage: a false
# "dead" opens the door to two writers, a false "live" only makes a human
# look twice. (B46)
function Test-AttemptLive {
  param($Attempt, [DateTimeOffset]$Now)
  $liveness = Get-AttemptLiveness -Attempt $Attempt -Now $Now
  return ($liveness -ne 'dead')
}

# The attempt that blocks this stage (or this session id). A terminal attempt
# never blocks: a finished or failed attempt is history, not a live writer.
function Find-BlockingAttempt {
  param($Doc, [int]$StageNo, [string]$Session)
  $hit = $null
  foreach ($a in @($Doc.attempts)) {
    if ($null -eq $a) { continue }
    $state = [string]$a.state
    if ($state -eq 'finished' -or $state -eq 'failed' -or $state -eq 'cleared') { continue }
    $stageHit = ($StageNo -gt 0 -and (Get-AttemptStage $a) -eq $StageNo)
    $sessionHit = (-not [string]::IsNullOrWhiteSpace($Session) -and [string]$a.session_id -eq $Session)
    if (-not ($stageHit -or $sessionHit)) { continue }
    $hit = $a
  }
  return $hit
}

function Get-BlockingReason([object]$Attempt, [int]$StageNo, [string]$Session) {
  if ($StageNo -gt 0 -and (Get-AttemptStage $Attempt) -eq $StageNo) { return 'stage_already_spawned' }
  return 'session_already_spawned'
}

$now = [DateTimeOffset]::Now

switch ($Action) {

  'acquire' {
    if (-not (Test-Path -LiteralPath $lockDir -PathType Container)) {
      Write-Host "LOCK_DIR_MISSING path=$lockDir"
      exit 2
    }
    $ttl = Resolve-EffectiveTtl
    $effectiveTtl = $ttl.Value
    $ttlSource = $ttl.Source
    $existing = Get-LockRecord -Path $LockPath
    if ($null -eq $existing) {
      if (Test-Path -LiteralPath $LockPath) {
        # The lock file is there but cannot be read as json. Nobody can prove
        # that its holder is alive, so the chain may take it over and the broken
        # file is kept for forensics.
        $stale = "$LockPath.stale.$($now.ToUnixTimeMilliseconds())"
        Move-Item -LiteralPath $LockPath -Destination $stale -Force
        Write-Host "LOCK_TAKEOVER stale_holder=unknown age_s=-1 reason=unreadable_lock kept=$stale"
      }
    } else {
      $hb = Get-RecordHeartbeat -Record $existing
      $age = if ($null -eq $hb) { -1.0 } else { ($now - $hb).TotalSeconds }
      # A heartbeat in the future proves nothing either: the holder cannot be
      # shown to be alive, so such a lock is treated like an abandoned one.
      $alive = ($null -ne $hb) -and ($age -ge 0) -and ($age -le $effectiveTtl)
      if ($alive) {
        Write-Host "LOCK_HELD holder=$($existing.holder) stage=$($existing.stage) age_s=$([int]$age) ttl_s=$effectiveTtl path=$LockPath"
        exit 2
      }
      $reason = if ($null -eq $hb) { 'unreadable_heartbeat' } elseif ($age -lt 0) { 'future_heartbeat' } else { 'expired' }
      $stale = "$LockPath.stale.$($now.ToUnixTimeMilliseconds())"
      Move-Item -LiteralPath $LockPath -Destination $stale -Force
      Write-Host "LOCK_TAKEOVER stale_holder=$($existing.holder) age_s=$([int]$age) reason=$reason kept=$stale"
    }

    $holder = if ([string]::IsNullOrWhiteSpace($SessionId)) { "start-relay:$PID" } else { $SessionId }
    $rec = New-LockRecord -Holder $holder -PrevHolder '' -StageNo $Stage -TaskTitle $Title -Ttl $effectiveTtl
    if (-not (New-LockAtomically -Path $LockPath -Record $rec)) {
      Write-Host "LOCK_RACE holder=$holder path=$LockPath"
      exit 2
    }
    # A new chain starts with a clean permit. A permit left over by a dead
    # holder would refuse the first link, whose verify is the bootstrap one.
    $leftoverPermit = Read-JsonFile -Path $permitPath
    if ($null -ne $leftoverPermit) {
      Remove-Item -LiteralPath $permitPath -Force -ErrorAction SilentlyContinue
      Write-Host "LOCK_PERMIT_CLEARED path=$permitPath"
    }
    Write-Host "LOCK_ACQUIRED holder=$holder stage=$Stage ttl_s=$effectiveTtl ttl_source=$ttlSource path=$LockPath"
    exit 0
  }

  'renew' {
    $existing = Get-LockRecord -Path $LockPath
    if ($null -eq $existing) {
      Write-Host 'LOCK_MISSING action=renew'
      exit 3
    }
    if (-not [string]::IsNullOrWhiteSpace($SessionId) -and $existing.holder -ne $SessionId) {
      Write-Host "LOCK_NOT_MINE holder=$($existing.holder) requester=$SessionId"
      exit 5
    }
    $ttl = Resolve-EffectiveTtl -RecordedTtl (Get-RecordTtl -Record $existing)
    $existing.heartbeat_at = $now.ToString('o')
    $existing.ttl_seconds = $ttl.Value
    $existing.renew_after = $now.AddSeconds([Math]::Max(60, [int]($ttl.Value / 2))).ToString('o')
    Save-LockRecord -Path $LockPath -Record $existing
    Write-Host "LOCK_RENEWED holder=$($existing.holder) heartbeat_at=$($existing.heartbeat_at) ttl_s=$($ttl.Value) ttl_source=$($ttl.Source)"
    exit 0
  }

  'adopt' {
    if ([string]::IsNullOrWhiteSpace($SessionId)) {
      Write-Host 'LOCK_BAD_ARG action=adopt missing -SessionId'
      exit 6
    }
    if (Test-StopActive) {
      Write-Host "LOCK_REFUSED reason=chain_stopped note=$(Get-StopNote) path=$stopPath"
      exit 3
    }
    $existing = Get-LockRecord -Path $LockPath
    if ($null -eq $existing) {
      Write-Host 'LOCK_MISSING action=adopt'
      exit 3
    }
    # The hand-over is a one-time permit, exactly like the verify flow: the
    # driver takes a permit first and hands it over together with its nonce.
    # Without that, any session could take the lock away from a running chain.
    $permit = Read-JsonFile -Path $permitPath
    if ($null -eq $permit) {
      Write-Host 'LOCK_REFUSED reason=permit_required hint=take a permit with -Action prespawn before the hand-over'
      exit 3
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$permit.consumed_at)) {
      Write-Host "LOCK_REFUSED reason=permit_consumed consumed_by=$($permit.consumed_by)"
      exit 3
    }
    if ([string]::IsNullOrWhiteSpace($Nonce)) {
      Write-Host 'LOCK_REFUSED reason=nonce_required'
      exit 3
    }
    if ([string]$permit.nonce -ne $Nonce) {
      Write-Host "LOCK_REFUSED reason=nonce_mismatch permit_nonce=$($permit.nonce)"
      exit 3
    }
    if (Test-PermitExpired -Permit $permit -Now $now) {
      Write-Host "LOCK_REFUSED reason=permit_expired expires_at=$($permit.expires_at)"
      exit 3
    }
    $permit.consumed_at = $now.ToString('o')
    $permit.consumed_by = $SessionId
    Write-JsonAtomic -Path $permitPath -Record $permit
    $existing.prev_holder = $existing.holder
    $existing.holder = $SessionId
    $existing.heartbeat_at = $now.ToString('o')
    if ($Stage -gt 0) { $existing.stage = $Stage }
    if (-not [string]::IsNullOrWhiteSpace($Title)) { $existing.title = $Title }
    Save-LockRecord -Path $LockPath -Record $existing
    Write-Host "LOCK_ADOPTED holder=$SessionId prev_holder=$($existing.prev_holder) stage=$($existing.stage) nonce=$($permit.nonce)"
    exit 0
  }

  'prespawn' {
    if ([string]::IsNullOrWhiteSpace($SessionId)) {
      # The mcoderuntime link cannot read its own session id, so the recorded
      # holder is the identity of the caller. An explicit id still wins.
      $probe = Get-LockRecord -Path $LockPath
      if ($null -ne $probe) { $SessionId = [string]$probe.holder }
    }
    if ([string]::IsNullOrWhiteSpace($SessionId)) {
      Write-Host 'SPAWN_REFUSED reason=missing_session'
      exit 6
    }
    if (Test-StopActive) {
      Write-Host "SPAWN_REFUSED reason=chain_stopped note=$(Get-StopNote) path=$stopPath"
      exit 3
    }
    $existing = Get-LockRecord -Path $LockPath
    if ($null -eq $existing) {
      Write-Host 'SPAWN_REFUSED reason=lock_missing'
      exit 3
    }
    if ($existing.holder -ne $SessionId) {
      Write-Host "SPAWN_REFUSED reason=lock_not_mine holder=$($existing.holder) requester=$SessionId"
      exit 5
    }
    $livePids = @(Get-LiveJobPids -Owner $SessionId)
    if ($livePids.Count -gt 0) {
      Write-Host "SPAWN_REFUSED reason=background_jobs_live owner=$SessionId pids=$($livePids -join ',') hint=clear them with -Action job-clear once they finished"
      exit 5
    }
    $permit = Read-JsonFile -Path $permitPath
    if ($null -ne $permit -and [string]::IsNullOrWhiteSpace([string]$permit.consumed_at)) {
      if (-not (Test-PermitExpired -Permit $permit -Now $now)) {
        Write-Host "SPAWN_REFUSED reason=permit_outstanding nonce=$($permit.nonce) expires_at=$($permit.expires_at)"
        exit 3
      }
    }
    $newNonce = [guid]::NewGuid().ToString('N').Substring(0, 16)
    $permitRec = [ordered]@{
      nonce       = $newNonce
      owner       = $SessionId
      stage       = $Stage
      issued_at   = $now.ToString('o')
      expires_at  = $now.AddSeconds($permitTtlSeconds).ToString('o')
      consumed_at = ''
      consumed_by = ''
      repo_root   = $repoRoot
    }
    Write-JsonAtomic -Path $permitPath -Record $permitRec
    Write-Host "SPAWN_PERMIT ok nonce=$newNonce owner=$SessionId stage=$Stage expires_in_s=$permitTtlSeconds path=$permitPath"
    Write-Host "NEXT put the nonce into the next prompt, then spawn; the next link must run relay-lock.ps1 -Action verify -SessionId <its own session id> -Nonce $newNonce as its first action"
    exit 0
  }

  'verify' {
    if ([string]::IsNullOrWhiteSpace($SessionId)) {
      Write-Host 'PERMIT_INVALID reason=missing_session'
      exit 6
    }
    if (Test-StopActive) {
      Write-Host "PERMIT_INVALID reason=chain_stopped note=$(Get-StopNote)"
      exit 3
    }
    $existing = Get-LockRecord -Path $LockPath
    if ($null -eq $existing) {
      Write-Host 'PERMIT_INVALID reason=lock_missing'
      exit 3
    }
    $permit = Read-JsonFile -Path $permitPath
    if ($null -eq $permit) {
      # Bootstrap: only the very first link, before any permit was ever issued,
      # may take a lock that still carries the launcher placeholder holder.
      if ($existing.holder -eq $SessionId) {
        Write-Host "SPAWN_VERIFIED ok bootstrap=false already_holder=$SessionId"
        exit 0
      }
      if ([string]$existing.holder -like ($bootstrapHolderPrefix + '*')) {
        $existing.prev_holder = $existing.holder
        $existing.holder = $SessionId
        $existing.heartbeat_at = $now.ToString('o')
        if ($Stage -gt 0) { $existing.stage = $Stage }
        Save-LockRecord -Path $LockPath -Record $existing
        Write-Host "SPAWN_VERIFIED ok bootstrap=true from=$($existing.prev_holder) to=$SessionId"
        exit 0
      }
      Write-Host "PERMIT_INVALID reason=no_permit holder=$($existing.holder)"
      exit 3
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$permit.consumed_at)) {
      Write-Host "PERMIT_INVALID reason=permit_consumed consumed_by=$($permit.consumed_by)"
      exit 3
    }
    # The nonce IS the permit: a verify that carries none proves nothing, so it
    # is refused instead of silently accepted.
    if ([string]::IsNullOrWhiteSpace($Nonce)) {
      Write-Host 'PERMIT_INVALID reason=nonce_required'
      exit 6
    }
    if ([string]$permit.nonce -ne $Nonce) {
      Write-Host "PERMIT_INVALID reason=nonce_mismatch permit_nonce=$($permit.nonce)"
      exit 3
    }
    if (Test-PermitExpired -Permit $permit -Now $now) {
      Write-Host "PERMIT_INVALID reason=permit_expired expires_at=$($permit.expires_at)"
      exit 3
    }
    $permitOwner = [string]$permit.owner
    $driverAdopted = ($existing.holder -eq $SessionId)
    if (-not $driverAdopted -and $existing.holder -ne $permitOwner) {
      Write-Host "PERMIT_INVALID reason=holder_changed holder=$($existing.holder) permit_owner=$permitOwner"
      exit 3
    }
    $permit.consumed_at = $now.ToString('o')
    $permit.consumed_by = $SessionId
    Write-JsonAtomic -Path $permitPath -Record $permit
    if (-not $driverAdopted) {
      $existing.prev_holder = $permitOwner
      $existing.holder = $SessionId
      $existing.heartbeat_at = $now.ToString('o')
      if ($Stage -gt 0) { $existing.stage = $Stage }
      Save-LockRecord -Path $LockPath -Record $existing
    } else {
      $existing.heartbeat_at = $now.ToString('o')
      Save-LockRecord -Path $LockPath -Record $existing
    }
    Write-Host "SPAWN_VERIFIED ok nonce=$($permit.nonce) from=$permitOwner to=$SessionId driver_adopted=$($driverAdopted.ToString().ToLower()) stage=$($existing.stage)"
    exit 0
  }

  'stop-mark' {
    $rec = [ordered]@{
      marked_at  = $now.ToString('o')
      marked_by  = $SessionId
      note       = $Note
      cleared_at = ''
      cleared_by = ''
      repo_root  = $repoRoot
    }
    Write-JsonAtomic -Path $stopPath -Record $rec
    Write-Host "STOP_MARKED marked_by=$SessionId note=$Note path=$stopPath"
    Write-Host 'NEXT every prespawn and every verify is refused until a human clears it with relay-lock.ps1 -Action stop-clear'
    exit 0
  }

  'stop-clear' {
    if (-not (Test-Path -LiteralPath $stopPath)) {
      Write-Host 'STOP_NOT_MARKED nothing_to_clear'
      exit 0
    }
    $rec = Read-JsonFile -Path $stopPath
    if ($null -eq $rec) {
      $rec = [ordered]@{ marked_at = ''; marked_by = ''; note = '' }
    }
    $rec | Add-Member -NotePropertyName cleared_at -NotePropertyValue $now.ToString('o') -Force
    $rec | Add-Member -NotePropertyName cleared_by -NotePropertyValue $SessionId -Force
    Write-JsonAtomic -Path $stopPath -Record $rec
    Write-Host "STOP_CLEARED cleared_by=$SessionId path=$stopPath"
    exit 0
  }

  'job-register' {
    if ([string]::IsNullOrWhiteSpace($SessionId)) {
      Write-Host 'LOCK_BAD_ARG action=job-register missing -SessionId'
      exit 6
    }
    if ($ProcId -le 0) {
      Write-Host 'LOCK_BAD_ARG action=job-register missing -ProcId'
      exit 6
    }
    $doc = Read-JsonFile -Path $jobPath
    $list = @()
    if ($null -ne $doc) { $list = @($doc.jobs | Where-Object { $null -ne $_ }) }
    $entry = [ordered]@{
      pid           = $ProcId
      owner         = $SessionId
      label         = $Title
      state         = 'registered'
      registered_at = $now.ToString('o')
      cleared_at    = ''
    }
    $list = @($list) + $entry
    if ($list.Count -gt 40) { $list = @($list | Where-Object { [string]$_.state -ne 'done' }) }
    Write-JsonAtomic -Path $jobPath -Record ([ordered]@{ updated_at = $now.ToString('o'); jobs = @($list) })
    Write-Host "JOB_REGISTERED pid=$ProcId owner=$SessionId total=$(@($list).Count)"
    exit 0
  }

  'job-clear' {
    $doc = Read-JsonFile -Path $jobPath
    if ($null -eq $doc) {
      Write-Host 'JOB_NOT_FOUND nothing_to_clear'
      exit 0
    }
    $list = @($doc.jobs | Where-Object { $null -ne $_ })
    $changed = 0
    foreach ($job in $list) {
      if ([string]$job.state -eq 'done') { continue }
      $match = $false
      if ($ProcId -gt 0) { $match = ([string]$job.pid -eq [string]$ProcId) }
      elseif (-not [string]::IsNullOrWhiteSpace($SessionId)) { $match = ([string]$job.owner -eq $SessionId) }
      if (-not $match) { continue }
      $job | Add-Member -NotePropertyName state -NotePropertyValue 'done' -Force
      $job | Add-Member -NotePropertyName cleared_at -NotePropertyValue $now.ToString('o') -Force
      $changed++
    }
    Write-JsonAtomic -Path $jobPath -Record ([ordered]@{ updated_at = $now.ToString('o'); jobs = @($list) })
    Write-Host "JOB_CLEARED changed=$changed pid=$ProcId owner=$SessionId"
    exit 0
  }

  'inflight-check' {
    $doc = Get-InflightDoc
    $hit = Find-BlockingAttempt -Doc $doc -StageNo $Stage -Session $SessionId
    if ($null -eq $hit) {
      Write-Host "SPAWN_INFLIGHT none stage=$Stage sid=$SessionId path=$inflightPath last_beat_at=- beat_age_s=-1"
      exit 0
    }
    # The heartbeat fields are appended to the line, the existing fields keep
    # their name and their place (R3).
    $beatFields = Get-AttemptBeatFields -Attempt $hit -Now $now
    $liveness = Get-AttemptLiveness -Attempt $hit -Now $now
    if ($liveness -eq 'live') {
      $why = Get-BlockingReason -Attempt $hit -StageNo $Stage -Session $SessionId
      Write-Host "SPAWN_REFUSED reason=$why stage=$(Get-AttemptStage $hit) sid=$([string]$hit.session_id) pid=$([string]$hit.pid) driver_pid=$([string]$hit.driver_pid) attempt=$([string]$hit.attempt_id) state=$([string]$hit.state) started_at=$([string]$hit.started_at) $beatFields"
      exit 5
    }
    if ($liveness -eq 'suspect') {
      Write-Host "SPAWN_INFLIGHT suspect stage=$(Get-AttemptStage $hit) sid=$([string]$hit.session_id) pid=$([string]$hit.pid) driver_pid=$([string]$hit.driver_pid) attempt=$([string]$hit.attempt_id) state=$([string]$hit.state) started_at=$([string]$hit.started_at) hint=the_attempt_is_quiet_but_not_proven_dead_a_human_decides $beatFields"
      exit 5
    }
    # The check only reports, it never changes data (B49). The death proof is
    # named here so that the reader knows whether a claim may take the stage
    # over on its own or a human has to clear it.
    $proof49 = Get-AttemptDeathProof -Attempt $hit
    if ($proof49 -ne '') {
      Write-Host "SPAWN_INFLIGHT stale stage=$(Get-AttemptStage $hit) sid=$([string]$hit.session_id) pid=$([string]$hit.pid) driver_pid=$([string]$hit.driver_pid) attempt=$([string]$hit.attempt_id) state=$([string]$hit.state) reason=$proof49 hint=the_previous_attempt_is_provably_dead_an_inflight_claim_takes_the_stage_over $beatFields"
      exit 3
    }
    Write-Host "SPAWN_INFLIGHT stale stage=$(Get-AttemptStage $hit) sid=$([string]$hit.session_id) pid=$([string]$hit.pid) driver_pid=$([string]$hit.driver_pid) attempt=$([string]$hit.attempt_id) state=$([string]$hit.state) reason=no_death_proof hint=the_previous_attempt_is_not_alive_but_it_was_not_closed_clear_it_with_-Action_inflight-clear $beatFields"
    exit 3
  }

  'inflight-claim' {
    if (-not (Test-Path -LiteralPath $lockDir -PathType Container)) {
      Write-Host "LOCK_DIR_MISSING path=$lockDir"
      exit 2
    }
    # The claim is atomic: the check and the write happen under one file lock,
    # so two drivers that race for the same stage cannot both pass the gate.
    $taken = $false
    for ($i = 0; $i -lt 100 -and -not $taken; $i++) {
      try {
        $claimFs = [IO.File]::Open($inflightLockPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        $claimFs.Dispose()
        $taken = $true
      } catch [System.IO.IOException] {
        # A claim lock older than a minute belongs to a driver that died.
        try {
          $claimAge = ($now - [DateTimeOffset]$((Get-Item -LiteralPath $inflightLockPath).LastWriteTime)).TotalSeconds
          if ($claimAge -gt 60) { Remove-Item -LiteralPath $inflightLockPath -Force -ErrorAction SilentlyContinue }
        } catch {
        }
        Start-Sleep -Milliseconds 50
      }
    }
    if (-not $taken) {
      Write-Host "SPAWN_REFUSED reason=inflight_ledger_busy path=$inflightLockPath"
      exit 5
    }
    $claimCode = 0
    $claimLines = @()
    try {
      $doc = Get-InflightDoc
      $hit = Find-BlockingAttempt -Doc $doc -StageNo $Stage -Session $SessionId
      # The death proof takes the stage over (B49): two processes that are both
      # gone is hard evidence, so the gate may close the old attempt itself and
      # let the new one start. The old attempt stays in the ledger as history
      # with its own end marker. A quiet attempt (suspect) and a dead attempt
      # without a proof still need a human.
      if ($null -ne $hit) {
        $proof49 = Get-AttemptDeathProof -Attempt $hit
        if ($proof49 -ne '') {
          $hit | Add-Member -NotePropertyName state -NotePropertyValue 'cleared' -Force
          $hit | Add-Member -NotePropertyName ended_at -NotePropertyValue $now.ToString('o') -Force
          $hit | Add-Member -NotePropertyName ended_by -NotePropertyValue ('gate:auto-clear:' + $proof49) -Force
          Save-InflightDoc -Doc $doc
          $claimLines += "SPAWN_INFLIGHT_AUTO_CLEARED attempt=$([string]$hit.attempt_id) stage=$(Get-AttemptStage $hit) sid=$([string]$hit.session_id) pid=$([string]$hit.pid) driver_pid=$([string]$hit.driver_pid) reason=$proof49"
          $hit = $null
        }
      }
      if ($null -ne $hit) {
        if (Test-AttemptLive -Attempt $hit -Now $now) {
          $why = Get-BlockingReason -Attempt $hit -StageNo $Stage -Session $SessionId
          $claimLines += "SPAWN_REFUSED reason=$why stage=$(Get-AttemptStage $hit) sid=$([string]$hit.session_id) pid=$([string]$hit.pid) driver_pid=$([string]$hit.driver_pid) attempt=$([string]$hit.attempt_id) state=$([string]$hit.state) started_at=$([string]$hit.started_at)"
          $claimCode = 5
        } else {
          $claimLines += "SPAWN_INFLIGHT stale stage=$(Get-AttemptStage $hit) sid=$([string]$hit.session_id) pid=$([string]$hit.pid) driver_pid=$([string]$hit.driver_pid) attempt=$([string]$hit.attempt_id) state=$([string]$hit.state) reason=no_death_proof hint=the_previous_attempt_is_not_alive_but_it_was_not_closed_clear_it_with_-Action_inflight-clear"
          $claimCode = 3
        }
      } else {
        $newAttemptId = 'a-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + ([guid]::NewGuid().ToString('N').Substring(0, 8))
        $attempt = [ordered]@{
          attempt_id  = $newAttemptId
          stage       = $Stage
          session_id  = $SessionId
          pid         = 0
          driver_pid  = 0
          started_at  = $now.ToString('o')
          ended_at    = ''
          state       = 'starting'
          runtime     = $Runtime
          model       = $Model
          output_file = $OutputFile
          ended_by    = ''
          # The heartbeat of the attempt (R3). A claimed attempt has not
          # beaten yet: the stamp is empty and the counter is zero.
          last_beat_at = ''
          beats        = 0
        }
        $doc.attempts = @($doc.attempts) + $attempt
        if (@($doc.attempts).Count -gt 100) {
          $doc.attempts = @($doc.attempts | Select-Object -Last 100)
        }
        Save-InflightDoc -Doc $doc
        $claimLines += "SPAWN_INFLIGHT_CLAIMED attempt=$newAttemptId stage=$Stage sid=$SessionId runtime=$Runtime output=$OutputFile path=$inflightPath"
        $claimCode = 0
      }
    } catch {
      $claimLines += "SPAWN_INFLIGHT_CLAIM_FAILED error=$($_.Exception.Message)"
      $claimCode = 3
    } finally {
      Remove-Item -LiteralPath $inflightLockPath -Force -ErrorAction SilentlyContinue
    }
    foreach ($claimLine in $claimLines) { Write-Host $claimLine }
    exit $claimCode
  }

  'inflight-record' {
    $doc = Get-InflightDoc
    $target = $null
    foreach ($a in @($doc.attempts)) {
      if ($null -eq $a) { continue }
      if (-not [string]::IsNullOrWhiteSpace($AttemptId)) {
        if ([string]$a.attempt_id -eq $AttemptId) { $target = $a; break }
      } elseif ((-not [string]::IsNullOrWhiteSpace($SessionId)) -and ([string]$a.session_id -eq $SessionId) -and (([string]$a.state -eq 'starting') -or ([string]$a.state -eq 'running'))) {
        $target = $a
      }
    }
    if ($null -eq $target) {
      Write-Host "SPAWN_INFLIGHT_NOT_FOUND attempt=$AttemptId sid=$SessionId path=$inflightPath"
      exit 3
    }
    if (-not [string]::IsNullOrWhiteSpace($State)) { $target.state = $State }
    if ($ProcId -gt 0) { $target.pid = $ProcId }
    # Add-Member, not a plain assignment (B49): an attempt that an older kit
    # wrote has no driver_pid property at all, and assigning to a property that
    # a record read back from JSON does not carry is an error.
    if ($DriverPid -gt 0) {
      $target | Add-Member -NotePropertyName driver_pid -NotePropertyValue $DriverPid -Force
    }
    if (-not [string]::IsNullOrWhiteSpace($OutputFile)) { $target.output_file = $OutputFile }
    # A record that says running is a heartbeat too (R3): the stamp of the last
    # beat moves, so a reader can tell a running attempt from a quiet one.
    if ($State -eq 'running') {
      $target | Add-Member -NotePropertyName last_beat_at -NotePropertyValue $now.ToString('o') -Force
    }
    if ($State -eq 'finished' -or $State -eq 'failed' -or $State -eq 'cleared') {
      $target.ended_at = $now.ToString('o')
      $target.ended_by = $SessionId
    }
    Save-InflightDoc -Doc $doc
    Write-Host "SPAWN_INFLIGHT_RECORDED attempt=$([string]$target.attempt_id) stage=$(Get-AttemptStage $target) state=$([string]$target.state) pid=$([string]$target.pid) driver_pid=$([string]$target.driver_pid)"
    exit 0
  }

  'inflight-beat' {
    # The heartbeat of a live attempt (R3). The state machine used to have only
    # starting and the terminal states, so nothing could tell a running attempt
    # from a stuck one. A beat says: this attempt is alive right now.
    $doc = Get-InflightDoc
    $target = $null
    foreach ($a in @($doc.attempts)) {
      if ($null -eq $a) { continue }
      if (-not [string]::IsNullOrWhiteSpace($AttemptId)) {
        if ([string]$a.attempt_id -eq $AttemptId) { $target = $a; break }
      } elseif ((-not [string]::IsNullOrWhiteSpace($SessionId)) -and ([string]$a.session_id -eq $SessionId) -and (([string]$a.state -eq 'starting') -or ([string]$a.state -eq 'running'))) {
        $target = $a
      }
    }
    if ($null -eq $target) {
      Write-Host "SPAWN_INFLIGHT_NOT_FOUND attempt=$AttemptId sid=$SessionId path=$inflightPath"
      exit 3
    }
    $beats = (Get-AttemptBeatCount -Attempt $target) + 1
    $stamp = $now.ToString('o')
    # Add-Member, not a plain assignment (B49): an attempt that an older kit
    # wrote has neither last_beat_at nor beats, and assigning to a property
    # that a record read back from JSON does not carry is an error.
    $target | Add-Member -NotePropertyName last_beat_at -NotePropertyValue $stamp -Force
    $target | Add-Member -NotePropertyName beats -NotePropertyValue $beats -Force
    # A beat turns an attempt that was still starting into a running one.
    if ([string]$target.state -eq 'starting') {
      $target | Add-Member -NotePropertyName state -NotePropertyValue 'running' -Force
    }
    Save-InflightDoc -Doc $doc
    Write-Host "SPAWN_INFLIGHT_BEAT attempt=$([string]$target.attempt_id) stage=$(Get-AttemptStage $target) state=$([string]$target.state) beats=$beats last_beat_at=$stamp"
    exit 0
  }

  'inflight-clear' {
    $doc = Get-InflightDoc
    $changed = 0
    foreach ($a in @($doc.attempts)) {
      if ($null -eq $a) { continue }
      $state = [string]$a.state
      if ($state -eq 'finished' -or $state -eq 'failed' -or $state -eq 'cleared') { continue }
      $stageHit = ($Stage -gt 0 -and (Get-AttemptStage $a) -eq $Stage)
      $sessionHit = ((-not [string]::IsNullOrWhiteSpace($SessionId)) -and ([string]$a.session_id -eq $SessionId))
      if (-not ($stageHit -or $sessionHit)) { continue }
      $a.state = 'cleared'
      $a.ended_at = $now.ToString('o')
      $a.ended_by = $SessionId
      $changed++
    }
    Save-InflightDoc -Doc $doc
    Write-Host "SPAWN_INFLIGHT_CLEARED changed=$changed stage=$Stage sid=$SessionId path=$inflightPath"
    Write-Host 'NEXT the stage may be started again; the cleared attempt stays in the ledger as history'
    exit 0
  }

  'gate-status' {
    $existing = Get-LockRecord -Path $LockPath
    $holderText = if ($null -eq $existing) { 'none' } else { [string]$existing.holder }
    $stopText = if (Test-StopActive) { 'yes' } else { 'no' }
    $permitText = 'none'
    $permit = Read-JsonFile -Path $permitPath
    if ($null -ne $permit) {
      if (-not [string]::IsNullOrWhiteSpace([string]$permit.consumed_at)) { $permitText = 'consumed' }
      elseif (Test-PermitExpired -Permit $permit -Now $now) { $permitText = 'expired' }
      else { $permitText = 'outstanding' }
    }
    $livePids = @(Get-LiveJobPids -Owner '')
    Write-Host "GATE holder=$holderText stop=$stopText permit=$permitText jobs_live=$($livePids.Count) pids=$($livePids -join ',') lock=$LockPath"
    $inflightDoc = Get-InflightDoc
    $inflightLive = 0
    $inflightPid = ''
    foreach ($a in @($inflightDoc.attempts)) {
      if ($null -eq $a) { continue }
      if (Test-AttemptLive -Attempt $a -Now $now) {
        $inflightLive++
        $inflightPid = [string]$a.pid
      }
    }
    Write-Host "GATE_INFLIGHT live=$inflightLive pid=$inflightPid path=$inflightPath"
    exit 0
  }

  'release' {
    $existing = Get-LockRecord -Path $LockPath
    if ($null -eq $existing) {
      Write-Host 'LOCK_FREE action=release'
      exit 0
    }
    if (-not [string]::IsNullOrWhiteSpace($SessionId) -and $existing.holder -ne $SessionId) {
      Write-Host "LOCK_NOT_MINE holder=$($existing.holder) requester=$SessionId"
      exit 5
    }
    Remove-Item -LiteralPath $LockPath -Force
    Write-Host "LOCK_RELEASED holder=$($existing.holder)"
    exit 0
  }

  'status' {
    $existing = Get-LockRecord -Path $LockPath
    if ($null -eq $existing) {
      if (Test-Path -LiteralPath $LockPath) {
        Write-Host "LOCK_STATE state=UNREADABLE holder=unknown prev_holder= stage= age_s=-1 ttl_s=0 path=$LockPath reason=unreadable_lock"
        exit 0
      }
      Write-Host "LOCK_FREE path=$LockPath"
      exit 0
    }
    $ttl = Resolve-EffectiveTtl -RecordedTtl (Get-RecordTtl -Record $existing)
    $hb = Get-RecordHeartbeat -Record $existing
    $age = if ($null -eq $hb) { -1.0 } else { ($now - $hb).TotalSeconds }
    $state = if ($null -eq $hb) { 'UNREADABLE' } elseif ($age -lt 0) { 'STALE' } elseif ($age -le $ttl.Value) { 'LIVE' } else { 'STALE' }
    Write-Host "LOCK_STATE state=$state holder=$($existing.holder) prev_holder=$($existing.prev_holder) stage=$($existing.stage) age_s=$([int]$age) ttl_s=$($ttl.Value) path=$LockPath"
    exit 0
  }
}