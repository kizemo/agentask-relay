<#
.SYNOPSIS
  Relay chain watchdog: notices a dead link and closes it out (agentask-relay kit).

.DESCRIPTION
  A relay link can die silently: the runtime process exits, the spawn driver goes
  with it, and the chain lock simply ages out. Without a watcher nobody notices
  until a human asks "is it done?", often hours later. On 2026-12-09 a chain link
  was dead for 87 minutes while the ledger still said running and the stage still
  said in_progress. Human beings were the only watchdog there was.

  This script is an OBSERVER, not a gate. It asks the gate that already knows
  whether an attempt of a stage is alive - relay-lock.ps1 -Action inflight-check -
  and classifies the chain into one of these states:

    TERMINAL   the ledger status is done or blocked; nothing to do (watch exits)
    RUNNING    the in-flight gate says the attempt of the current stage is alive
    STARTING   the current stage is already done and the next link has not
               adopted yet
    DEAD       the in-flight gate says the attempt is not alive any more
    SUSPECT    the attempt just died, the grace polls are not over yet, or it is
               only quiet (weak evidence, not proven dead) and a human decides
    IDLE       the chain is running but no attempt of this stage was ever claimed

  Every poll writes one WATCH line to stdout and appends the same line to the
  log file, so a silent multi-hour wait is impossible while the watcher runs.

  When a link is DEAD the watcher closes it out, and every step goes through a
  gate that already exists (no raw writes):
    1. the evidence file gets the end marker SPAWN_EXIT, otherwise the gate
       keeps calling the attempt alive;
    2. the attempt is closed with relay-lock.ps1 -Action inflight-record;
    3. the death is appended to the ledger notes through relay-ledger.ps1
       -Action commit (CAS, dry run first);
    4. the chain lock is released, and the chain is written as blocked, so that
       it stops pretending to run. A dead link is a human question, not a
       silent one.

  With -AutoRespawn a dead link is restarted the way a human would do it: a
  fresh session id, a ledger gate patch, the prompt rewritten, the lock taken
  over and the spawn driver started again. Auto respawn is off by default: the
  project rule is "rather blocked than two writers".

  -Once is read only: it reports one state and writes no log, no state file and
  no watch lock. The one write it does is the heartbeat of a live attempt into
  the in-flight ledger (R3), because that heartbeat is what tells a running
  attempt from a stuck one.

.EXAMPLE
  pwsh -NoProfile -File docs/relay/relay-watch.ps1 -Once

.EXAMPLE
  pwsh -NoProfile -File docs/relay/relay-watch.ps1 -IntervalSeconds 60

.EXAMPLE
  pwsh -NoProfile -File docs/relay/relay-watch.ps1 -AutoRespawn -MaxRespawn 3

.NOTES
  Exit codes: 0 = watched or terminal, 2 = bad setup, 3 = the chain is dead
  (see the log), 4 = a watcher is already running for this repository.
#>
param(
  [int]$IntervalSeconds = 60,
  [int]$GracePolls = 3,
  # The wall clock of one chain (B49). A link that runs far longer than any
  # real link is stuck, and nothing else can move such a chain: the gate only
  # reports and the driver only waits. Six hours is far above the length of a
  # real link (measured: 14 to 39 minutes) and above the ttl of the lock
  # (90 minutes), so the ceiling only fires on a chain that is really stuck.
  # 0 turns the ceiling off.
  [int]$ChainMaxSeconds = 21600,
  [switch]$Once,
  [switch]$AutoRespawn,
  [int]$MaxRespawn = 3,
  [int]$MinRespawnGapMinutes = 10,
  [string]$RepoRoot = '',
  [string]$LockPath = '',
  [string]$LedgerPath = '',
  [string]$PromptPath = '',
  [string]$SpawnScript = '',
  [string]$StatePath = '',
  [string]$LogPath = ''
)

$ErrorActionPreference = 'Stop'

# The watcher lives next to the gates it asks: docs\relay in the target
# repository, tool\templates in this repository. The repository root is searched
# for instead of assumed, so that the script works from either place.
function Resolve-RepoRoot {
  param([string]$Start)
  $dir = $Start
  for ($i = 0; $i -lt 6; $i++) {
    if (Test-Path -LiteralPath (Join-Path $dir 'docs\relay.json') -PathType Leaf) { return $dir }
    $parent = Split-Path -Parent $dir
    if ([string]::IsNullOrWhiteSpace($parent) -or ($parent -eq $dir)) { break }
    $dir = $parent
  }
  try { return (Resolve-Path -LiteralPath (Join-Path $Start '..\..')).Path } catch { return $Start }
}

$here = $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($RepoRoot)) { $RepoRoot = Resolve-RepoRoot -Start $here }
$repoRootResolved = (Resolve-Path -LiteralPath $RepoRoot).Path
$relayDir = Join-Path $repoRootResolved 'docs\relay'
$lockScript = Join-Path $here 'relay-lock.ps1'
# The lock gate is always called with an absolute path (B50): the watcher runs
# with a working directory that is not the repository root, and a relative path
# would be resolved against the wrong directory.
$lockScriptAbs = $lockScript
try { $lockScriptAbs = (Resolve-Path -LiteralPath $lockScript).Path } catch { }
$ledgerScript = Join-Path $here 'relay-ledger.ps1'
if ([string]::IsNullOrWhiteSpace($LockPath)) { $LockPath = Join-Path $relayDir '.relay.lock' }
$lockDir = Split-Path -Parent $LockPath
if ([string]::IsNullOrWhiteSpace($lockDir)) { $lockDir = '.' }
$inflightDocPath = Join-Path $lockDir '.spawn-inflight.json'
if ([string]::IsNullOrWhiteSpace($LedgerPath)) { $LedgerPath = Join-Path $repoRootResolved 'docs\relay.json' }
if ([string]::IsNullOrWhiteSpace($PromptPath)) { $PromptPath = Join-Path $relayDir 'next-relay-prompt.txt' }
if ([string]::IsNullOrWhiteSpace($SpawnScript)) { $SpawnScript = Join-Path $relayDir 'relay-spawn.ps1' }
if ([string]::IsNullOrWhiteSpace($StatePath)) { $StatePath = Join-Path $relayDir '.watch-state.json' }
if ([string]::IsNullOrWhiteSpace($LogPath)) { $LogPath = Join-Path $relayDir 'relay-watch.log' }
$watchLockPath = Join-Path $relayDir '.relay-watch.lock'

function Write-WatchLine {
  param([string]$Line)
  $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
  $full = "$stamp $Line"
  Write-Host $full
  # -Once is read only: it reports one state and writes nothing at all, not even
  # the log. A diagnostic run must not leave a trace in the chain directory.
  if ($Once) { return }
  try { Add-Content -LiteralPath $LogPath -Value $full -Encoding utf8 } catch { }
}

function Read-Json {
  param([string]$Path)
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
  try { return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Write-JsonAtomic {
  param([string]$Path, $Record)
  $json = $Record | ConvertTo-Json -Depth 6
  $tmp = "$Path.tmp"
  [IO.File]::WriteAllText($tmp, $json, [Text.UTF8Encoding]::new($false))
  Move-Item -LiteralPath $tmp -Destination $Path -Force
}

# Every gate call goes through here, so that the exit code and the output of the
# gate are read the same way every time.
function Invoke-Script {
  param([string]$Script, [string[]]$ScriptArgs)
  $out = @(& (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $Script @ScriptArgs 2>&1 | ForEach-Object { [string]$_ })
  return [pscustomobject]@{ Code = $LASTEXITCODE; Text = ($out -join "`n"); Lines = $out }
}

function Invoke-Gate {
  param([string[]]$GateArgs)
  return Invoke-Script -Script $lockScript -ScriptArgs $GateArgs
}

# The attempt of a stage that is still open: it was claimed, but nobody closed
# it. A closed attempt (finished, failed, cleared) is history, not a live writer.
function Get-OpenAttempt {
  param([int]$StageNo, [string]$SessionId)
  $doc = Read-Json -Path $inflightDocPath
  if ($null -eq $doc) { return $null }
  $fallback = $null
  foreach ($a in @($doc.attempts)) {
    if ($null -eq $a) { continue }
    $state = [string]$a.state
    if ($state -eq 'finished' -or $state -eq 'failed' -or $state -eq 'cleared') { continue }
    $attemptStage = 0
    if (-not [int]::TryParse([string]$a.stage, [ref]$attemptStage)) { continue }
    if ($attemptStage -ne $StageNo) { continue }
    if ([string]$a.session_id -eq $SessionId) { return $a }
    if ($null -eq $fallback) { $fallback = $a }
  }
  return $fallback
}

# How long the open attempt of a stage has been running, and which processes
# belong to it (B49). The two pids are the ones the driver wrote into the
# attempt when it started the runtime.
function Get-AttemptAge49 {
  param([int]$StageNo, [string]$SessionId)
  $attempt = Get-OpenAttempt -StageNo $StageNo -SessionId $SessionId
  if ($null -eq $attempt) { return $null }
  $started = [DateTimeOffset]::MinValue
  if (-not [DateTimeOffset]::TryParse([string]$attempt.started_at, [ref]$started)) { return $null }
  $runtimePid49 = 0
  if (-not [int]::TryParse([string]$attempt.pid, [ref]$runtimePid49)) { $runtimePid49 = 0 }
  $driverPid49 = 0
  if (-not [int]::TryParse([string]$attempt.driver_pid, [ref]$driverPid49)) { $driverPid49 = 0 }
  return [pscustomobject]@{
    AgeSeconds = ([DateTimeOffset]::Now - $started).TotalSeconds
    Pid        = $runtimePid49
    DriverPid  = $driverPid49
    AttemptId  = [string]$attempt.attempt_id
  }
}

# The process tree of a stuck attempt is ended, not only the runtime: the driver
# waits for the runtime, so the runtime alone would not free the stage.
function Stop-ProcessTree49 {
  param([int]$TargetPid)
  if ($TargetPid -le 0) { return 'no_pid' }
  if ($TargetPid -eq $PID) { return 'refused_self' }
  try {
    $out = @(& taskkill.exe /PID $TargetPid /T /F 2>&1 | ForEach-Object { [string]$_ })
    $code = $LASTEXITCODE
    $last = ''
    if ($out.Count -gt 0) { $last = [string]$out[$out.Count - 1] }
    return ('exit=' + $code + ' ' + (($last -replace '\s+', ' ').Trim()))
  } catch {
    return 'taskkill_failed'
  }
}

# The ledger is only ever written through its own gate: read the sha, write a
# pure ASCII patch, dry run it, then commit it with the same sha.
function Commit-LedgerPatch {
  param([string]$Name, $Patch)
  if (-not (Test-Path -LiteralPath $ledgerScript -PathType Leaf)) {
    Write-WatchLine ('WATCH_PATCH_SKIPPED reason=ledger_script_missing name=' + $Name)
    return $false
  }
  if (-not (Test-Path -LiteralPath $LedgerPath -PathType Leaf)) {
    Write-WatchLine ('WATCH_PATCH_SKIPPED reason=ledger_missing name=' + $Name)
    return $false
  }
  $sha = ''
  try {
    $status = Invoke-Script -Script $ledgerScript -ScriptArgs @('-Action', 'status')
    if ($status.Text -match 'sha256=([0-9a-fA-F]{64})') { $sha = $matches[1] }
  } catch { }
  if ($sha -eq '') {
    Write-WatchLine ('WATCH_PATCH_SKIPPED reason=ledger_sha_unreadable name=' + $Name)
    return $false
  }
  $rel = 'docs/relay/' + $Name
  $abs = Join-Path $repoRootResolved ($rel -replace '/', '\')
  try {
    [IO.File]::WriteAllText($abs, ($Patch | ConvertTo-Json -Depth 5), [Text.ASCIIEncoding]::new())
  } catch {
    Write-WatchLine ('WATCH_PATCH_SKIPPED reason=patch_write_failed name=' + $Name + ' error=' + $_.Exception.Message)
    return $false
  }
  # The gate resolves a relative patch path against the working directory of
  # the process, and a watcher is started from anywhere (B50). A relative path
  # was refused with patch_missing, both patches were skipped, and the chain
  # stayed running forever. The gate gets the absolute path of the file that
  # was just written.
  $dry = Invoke-Script -Script $ledgerScript -ScriptArgs @('-Action', 'commit', '-ExpectSha256', $sha, '-Patch', $abs, '-DryRun')
  if ($dry.Code -ne 0) {
    Write-WatchLine ('WATCH_PATCH_SKIPPED reason=dryrun_failed name=' + $Name + ' exit=' + $dry.Code + ' detail=' + (Get-GateDetail49 -Text $dry.Text))
    return $false
  }
  $commit = Invoke-Script -Script $ledgerScript -ScriptArgs @('-Action', 'commit', '-ExpectSha256', $sha, '-Patch', $abs)
  if ($commit.Code -eq 0) {
    Write-WatchLine ('WATCH_PATCH_COMMITED name=' + $Name)
    return $true
  }
  Write-WatchLine ('WATCH_PATCH_FAILED name=' + $Name + ' exit=' + $commit.Code + ' detail=' + (Get-GateDetail49 -Text $commit.Text))
  return $false
}

# Why a gate refused: the first verdict line of its output, folded into one
# token so that a WATCH line stays one line. A refusal without its reason was
# undiagnosable from the log alone (B50).
function Get-GateDetail49 {
  param([string]$Text)
  if ([string]::IsNullOrWhiteSpace($Text)) { return 'no_output' }
  $line = (($Text -split "`n") | Where-Object { $_ -match 'LEDGER_FAIL|SPAWN_|LOCK_' } | Select-Object -First 1)
  if ([string]::IsNullOrWhiteSpace($line)) {
    $line = (($Text -split "`n") | Where-Object { $_.Trim() -ne '' } | Select-Object -First 1)
  }
  if ([string]::IsNullOrWhiteSpace($line)) { return 'no_output' }
  return (($line -replace '\s+', '_').Trim())
}

# Close a dead link out: end the evidence file, close the attempt, leave a note
# in the ledger and release the lock of the dead session.
function Close-DeadAttempt {
  param([int]$StageNo, [string]$SessionId, [string]$Reason)
  $attempt = Get-OpenAttempt -StageNo $StageNo -SessionId $SessionId
  $attemptId = ''
  $outFile = ''
  if ($null -ne $attempt) {
    $attemptId = [string]$attempt.attempt_id
    $outFile = [string]$attempt.output_file
  }
  if (-not [string]::IsNullOrWhiteSpace($outFile) -and (Test-Path -LiteralPath $outFile -PathType Leaf)) {
    try {
      $text = [IO.File]::ReadAllText($outFile)
      if ($text -notmatch 'SPAWN_EXIT') {
        $tail = 'SPAWN_EXIT code=watchdog ended_at=' + [DateTimeOffset]::Now.ToString('o') + "`n"
        [IO.File]::AppendAllText($outFile, $tail, [Text.UTF8Encoding]::new($false))
        Write-WatchLine ('WATCH_EVIDENCE_CLOSED path=' + $outFile)
      }
    } catch {
      Write-WatchLine ('WATCH_EVIDENCE_CLOSE_FAILED path=' + $outFile + ' error=' + $_.Exception.Message)
    }
  }
  if ($attemptId -ne '') {
    $rec = Invoke-Gate @('-Action', 'inflight-record', '-AttemptId', $attemptId, '-State', 'failed', '-SessionId', $SessionId)
    if ($rec.Code -eq 0) {
      Write-WatchLine ('WATCH_ATTEMPT_CLOSED attempt=' + $attemptId + ' state=failed')
    } else {
      Write-WatchLine ('WATCH_ATTEMPT_CLOSE_FAILED attempt=' + $attemptId + ' exit=' + $rec.Code)
    }
  }
  $note = 'relay-watch: the link of stage ' + $StageNo + ' died (attempt ' + $attemptId + ', reason ' + $Reason + '). The chain made no progress; a human has to look at it.'
  $patch = [ordered]@{ notes_append = @($note) }
  $name = 'watch-note-stage' + $StageNo + '-' + [DateTimeOffset]::Now.ToUnixTimeMilliseconds() + '.json'
  [void](Commit-LedgerPatch -Name $name -Patch $patch)
  if (-not [string]::IsNullOrWhiteSpace($SessionId)) {
    $lockRec = Read-Json -Path $LockPath
    if ($null -ne $lockRec -and [string]$lockRec.holder -eq $SessionId) {
      $rel = Invoke-Gate @('-Action', 'release', '-SessionId', $SessionId)
      if ($rel.Code -eq 0) {
        Write-WatchLine ('WATCH_LOCK_RELEASED holder=' + $SessionId)
      } else {
        Write-WatchLine ('WATCH_LOCK_RELEASE_FAILED exit=' + $rel.Code)
      }
    }
  }
  return $attemptId
}

# A chain that lost its link must not pretend to run: it is written as blocked
# with the reason, and the next session id is taken away so that no leftover
# pointer keeps it looking alive.
function Set-ChainBlocked {
  param([int]$StageNo, [string]$AttemptId)
  $reason = 'the link of stage ' + $StageNo + ' died and the chain made no progress (attempt ' + $AttemptId + ')'
  $patch = [ordered]@{ set_status = 'blocked'; blocked_on_append = @($reason); next_session_id = '' }
  $name = 'watch-blocked-stage' + $StageNo + '-' + [DateTimeOffset]::Now.ToUnixTimeMilliseconds() + '.json'
  return (Commit-LedgerPatch -Name $name -Patch $patch)
}

# Restart a dead link the way a human would: a fresh session id, a ledger gate
# patch, the prompt rewritten, the lock taken over and the driver started.
function Invoke-AutoRespawn {
  param([int]$StageNo, [string]$OldSessionId, [string]$Reason)
  if ([string]::IsNullOrWhiteSpace($OldSessionId)) {
    Write-WatchLine 'WATCH_RESPAWN_ABORT reason=session_id_empty'
    return $false
  }
  if (-not (Test-Path -LiteralPath $PromptPath -PathType Leaf)) {
    Write-WatchLine ('WATCH_RESPAWN_ABORT reason=prompt_missing path=' + $PromptPath)
    return $false
  }
  if (-not (Test-Path -LiteralPath $SpawnScript -PathType Leaf)) {
    Write-WatchLine ('WATCH_RESPAWN_ABORT reason=spawn_script_missing path=' + $SpawnScript)
    return $false
  }
  $promptRaw = ''
  try { $promptRaw = [IO.File]::ReadAllText($PromptPath) } catch { }
  $hits = ([regex]::Matches($promptRaw, [regex]::Escape($OldSessionId))).Count
  if ($hits -lt 1) {
    Write-WatchLine ('WATCH_RESPAWN_ABORT reason=session_id_not_in_prompt count=' + $hits)
    return $false
  }
  $newId = [guid]::NewGuid().ToString()
  $note = 'relay-watch auto-respawn of stage ' + $StageNo + ' after the link died (reason ' + $Reason + '). Fresh session id ' + $newId + '.'
  $patch = [ordered]@{ next_session_id = $newId; notes_append = @($note) }
  $name = 'watch-respawn-stage' + $StageNo + '-' + [DateTimeOffset]::Now.ToUnixTimeMilliseconds() + '.json'
  if (-not (Commit-LedgerPatch -Name $name -Patch $patch)) {
    Write-WatchLine 'WATCH_RESPAWN_ABORT reason=ledger_patch_failed'
    return $false
  }
  $newPrompt = $promptRaw -replace [regex]::Escape($OldSessionId), $newId
  try { [IO.File]::WriteAllText($PromptPath, $newPrompt, [Text.UTF8Encoding]::new($false)) } catch { }
  $acquire = Invoke-Gate @('-Action', 'acquire', '-SessionId', $newId, '-Stage', [string]$StageNo, '-Title', ('relay-watch auto-respawn stage ' + $StageNo))
  if ($acquire.Code -ne 0) {
    Write-WatchLine ('WATCH_RESPAWN_ABORT reason=lock_acquire_failed exit=' + $acquire.Code)
    return $false
  }
  $runtime = 'claude-code'
  $descriptor = Read-Json -Path (Join-Path $relayDir 'relay-runtime.json')
  if ($null -ne $descriptor -and -not [string]::IsNullOrWhiteSpace([string]$descriptor.runtime)) {
    $runtime = [string]$descriptor.runtime
  }
  $outDir = Join-Path $relayDir 'relay-spawn-output'
  if (-not (Test-Path -LiteralPath $outDir -PathType Container)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
  }
  $outFile = Join-Path $outDir ('watch-' + $newId + '.log')
  $errFile = Join-Path $outDir ('watch-' + $newId + '.err.log')
  $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $SpawnScript,
    '-Runtime', $runtime, '-PromptFile', $PromptPath, '-WorkspaceDir', $repoRootResolved,
    '-Execute', '-AdoptLock')
  try {
    $proc = Start-Process -FilePath 'pwsh' -ArgumentList $argv -WindowStyle Hidden -PassThru `
      -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    Write-WatchLine ('WATCH_RESPAWNED stage=' + $StageNo + ' old_id=' + $OldSessionId + ' new_id=' + $newId + ' driver_pid=' + $proc.Id + ' runtime=' + $runtime)
    return $true
  } catch {
    Write-WatchLine ('WATCH_RESPAWN_ABORT reason=driver_start_failed error=' + $_.Exception.Message)
    return $false
  }
}

# The attempt of the current stage that the gate calls alive. The gate already
# made the verdict (live means: the runtime or the driver process is there, or
# the output file moved recently); the watcher only reads the attempt id out
# of that verdict, it does not judge the liveness a second time.
function Get-GateLiveAttemptId {
  param([string]$GateText)
  if ([string]::IsNullOrWhiteSpace($GateText)) { return '' }
  foreach ($line in @($GateText -split "`n")) {
    if ([string]$line -notmatch 'SPAWN_REFUSED') { continue }
    $m = [regex]::Match([string]$line, 'attempt=(\S+)')
    if (-not $m.Success) { continue }
    return $m.Groups[1].Value
  }
  return ''
}

# The heartbeat of a live attempt (R3). The watchdog is the only thing that
# knows the attempt is alive between two polls, so it writes the beat back
# into the attempt. Without that a running attempt and a stuck attempt look
# the same in the ledger: the state says starting in both cases.
# The beat is best effort: a gate that refuses it warns and the poll goes on,
# a heartbeat must never stop the watcher.
# The lock gate is called with an absolute path (B50): the watcher runs with a
# working directory that is not the repository root.
function Write-AttemptHeartbeat {
  param([string]$GateText, [int]$StageNo)
  $attemptId = Get-GateLiveAttemptId -GateText $GateText
  if ([string]::IsNullOrWhiteSpace($attemptId)) { return }
  $beat = Invoke-Script -Script $lockScriptAbs -ScriptArgs @('-Action', 'inflight-beat', '-AttemptId', $attemptId)
  if ($beat.Code -ne 0) {
    Write-WatchLine ('WATCH_HEARTBEAT_FAILED attempt=' + $attemptId + ' exit=' + $beat.Code + ' detail=' + (Get-GateDetail49 -Text $beat.Text))
    return
  }
  $beats = '-'
  $stage = $StageNo
  foreach ($line in @($beat.Text -split "`n")) {
    if ([string]$line -notmatch 'SPAWN_INFLIGHT_BEAT') { continue }
    $m = [regex]::Match([string]$line, 'beats=(\d+)')
    if ($m.Success) { $beats = $m.Groups[1].Value }
    $s = [regex]::Match([string]$line, 'stage=(\d+)')
    if ($s.Success) { $stage = [int]$s.Groups[1].Value }
  }
  Write-WatchLine ('WATCH_HEARTBEAT attempt=' + $attemptId + ' stage=' + $stage + ' beats=' + $beats)
}

# --- setup ---------------------------------------------------------------------
if (-not (Test-Path -LiteralPath $lockScript -PathType Leaf)) {
  Write-Host ('WATCH_SETUP_FAIL reason=lock_script_missing path=' + $lockScript)
  exit 2
}
if (-not (Test-Path -LiteralPath $LedgerPath -PathType Leaf)) {
  Write-Host ('WATCH_SETUP_FAIL reason=ledger_missing path=' + $LedgerPath)
  exit 2
}
if ($IntervalSeconds -lt 1) {
  Write-Host 'WATCH_SETUP_FAIL reason=interval_invalid'
  exit 2
}
if ($GracePolls -lt 1) {
  Write-Host 'WATCH_SETUP_FAIL reason=grace_polls_invalid'
  exit 2
}

# One watcher per repository: a second watcher would race the first one.
if (-not $Once) {
  if (-not (Test-Path -LiteralPath $relayDir -PathType Container)) {
    Write-Host ('WATCH_SETUP_FAIL reason=relay_dir_missing path=' + $relayDir)
    exit 2
  }
  try {
    $fs = [IO.File]::Open($watchLockPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    $bytes = [Text.Encoding]::ASCII.GetBytes('pid=' + $PID + ' started_at=' + [DateTimeOffset]::Now.ToString('o'))
    $fs.Write($bytes, 0, $bytes.Length)
    $fs.Dispose()
  } catch {
    $existing = ''
    try { $existing = Get-Content -LiteralPath $watchLockPath -Raw } catch { }
    Write-Host ('WATCH_ALREADY_RUNNING lock=' + $watchLockPath + ' detail=' + $existing)
    exit 4
  }
}

$deadStreak = 0
$respawnCount = 0
$lastRespawnAt = [DateTimeOffset]::MinValue
$exitCode = 0
# A dead link whose chain could not be written as blocked (B50): the attempt is
# closed, so no poll ever reports DEAD again and the block would never be
# retried. The pending block is remembered and tried on every poll until the
# ledger takes it.
$blockRetry49 = $null

try {
  while ($true) {
    $ledger = Read-Json -Path $LedgerPath
    $ledgerStatus = 'unreadable'
    $stageNo = 0
    $maxStages = 0
    $stageStatus = 'unknown'
    $sessionId = ''
    if ($null -ne $ledger) {
      $ledgerStatus = [string]$ledger.status
      try { $stageNo = [int]$ledger.current_stage } catch { $stageNo = 0 }
      try { $maxStages = [int]$ledger.max_stages } catch { $maxStages = 0 }
      $sessionId = [string]$ledger.next_session_id
      foreach ($s in @($ledger.stages)) {
        if ($null -eq $s) { continue }
        if ([string]$s.id -eq [string]$stageNo) { $stageStatus = [string]$s.status; break }
      }
    }

    if ($null -ne $blockRetry49 -and $ledgerStatus -eq 'running') {
      $retry49 = Set-ChainBlocked -StageNo $blockRetry49.StageNo -AttemptId $blockRetry49.AttemptId
      if ($retry49) {
        Write-WatchLine ('WATCH_BLOCKED stage=' + $blockRetry49.StageNo + ' attempt=' + $blockRetry49.AttemptId + ' detail=the chain was written as blocked on a retry, a human has to look at it')
        $blockRetry49 = $null
      } else {
        Write-WatchLine ('WATCH_BLOCK_RETRY_FAILED stage=' + $blockRetry49.StageNo + ' attempt=' + $blockRetry49.AttemptId)
      }
    }

    $state = 'UNKNOWN'
    $reason = ''
    $gateCode = -1
    if ($null -eq $ledger) {
      $state = 'UNKNOWN'
      $reason = 'ledger_unreadable'
    } elseif ($ledgerStatus -ne 'running') {
      $state = 'TERMINAL'
      $reason = 'ledger_' + $ledgerStatus
    } else {
      $gate = Invoke-Gate @('-Action', 'inflight-check', '-Stage', [string]$stageNo)
      $gateCode = $gate.Code
      if ($gateCode -eq 5) {
        if ($gate.Text -match 'SPAWN_INFLIGHT suspect') {
          # Weak evidence only: the attempt is quiet but not proven dead. A long
          # test batch keeps quiet while it works, so this state must never be
          # escalated to DEAD here - that would kill a live batch. The gate
          # itself turns the attempt into a dead one once it passes the hard
          # ceiling of the attempt. (B46)
          $state = 'SUSPECT'
          $reason = 'inflight_suspect'
        } else {
          $state = 'RUNNING'
          $reason = 'inflight_live'
        }
      } elseif ($stageStatus -eq 'done') {
        $state = 'STARTING'
        $reason = 'stage_done_awaiting_next_link'
      } elseif ($gateCode -eq 3 -and ($gate.Text -match 'SPAWN_INFLIGHT stale')) {
        $deadStreak++
        if ($deadStreak -ge $GracePolls) {
          $state = 'DEAD'
          $reason = 'inflight_stale'
        } else {
          $state = 'SUSPECT'
          $reason = 'inflight_stale streak=' + $deadStreak + '/' + $GracePolls
        }
      } else {
        $state = 'IDLE'
        $reason = 'no_inflight_attempt'
      }
    }
    # The wall clock of the chain (B49). A link that runs far longer than any
    # real link is stuck. The gate calls it alive (the process is there) and
    # the driver only waits, so nothing else can move such a chain.
    $chainAge49 = -1
    if ($ChainMaxSeconds -gt 0 -and ($state -eq 'RUNNING' -or $state -eq 'SUSPECT')) {
      $info49 = Get-AttemptAge49 -StageNo $stageNo -SessionId $sessionId
      if ($null -ne $info49) {
        $chainAge49 = [int]$info49.AgeSeconds
        if ($info49.AgeSeconds -gt $ChainMaxSeconds) {
          $state = 'DEAD'
          $reason = 'chain_wall_clock_exceeded'
        }
      }
    }
    if ($state -ne 'DEAD' -and $state -ne 'SUSPECT') { $deadStreak = 0 }

    Write-WatchLine ('WATCH state=' + $state + ' chain_status=' + $ledgerStatus +
      ' stage=' + $stageNo + '/' + $maxStages + ' stage_state=' + $stageStatus +
      ' holder=' + $sessionId + ' gate=' + $gateCode + ' reason=' + $reason +
      ' dead_streak=' + $deadStreak + ' respawn_count=' + $respawnCount +
      ' chain_age_s=' + $chainAge49 + ' chain_max_s=' + $ChainMaxSeconds)

    # The heartbeat of a live attempt (R3). The gate already said the attempt
    # of this stage is alive; the watchdog writes that fact back into the
    # attempt, so the ledger tells a running attempt from a stuck one. The
    # verdict itself is not changed here: the gate made it, the watcher only
    # repeats it. A quiet attempt (the gate says suspect) and a dead one get no
    # beat, because a beat must not turn a quiet attempt into a running one.
    if ($null -ne $gate -and [string]$gate.Text -match 'SPAWN_REFUSED') {
      Write-AttemptHeartbeat -GateText $gate.Text -StageNo $stageNo
    }

    if (-not $Once) {
      try {
        Write-JsonAtomic -Path $StatePath -Record ([ordered]@{
          updated_at    = [DateTimeOffset]::Now.ToString('o')
          state         = $state
          reason        = $reason
          chain_status  = $ledgerStatus
          stage         = $stageNo
          max_stages    = $maxStages
          stage_state   = $stageStatus
          holder        = $sessionId
          gate_exit     = $gateCode
          dead_streak   = $deadStreak
          respawn_count = $respawnCount
          watcher_pid   = $PID
        })
      } catch { }
    }

    if ($state -eq 'TERMINAL') {
      Write-WatchLine 'WATCH_STOP reason=ledger_terminal detail=the chain is done or blocked, the watcher exits'
      $exitCode = 0
      break
    }

    if ($state -eq 'DEAD') {
      if ($Once) {
        Write-WatchLine 'WATCH_DEAD action=report_only detail=-Once never writes, run it without -Once to close the link out'
        $exitCode = 3
        break
      }
      # A link that broke the wall clock is stuck, not dead: its runtime and its
      # driver are still there and still hold the stage, so the whole tree is
      # ended before the link is closed out. Every other dead reason means the
      # processes are gone already and nothing has to be killed.
      if ($reason -eq 'chain_wall_clock_exceeded') {
        $killInfo49 = Get-AttemptAge49 -StageNo $stageNo -SessionId $sessionId
        if ($null -ne $killInfo49) {
          $killRuntime49 = Stop-ProcessTree49 -TargetPid ([int]$killInfo49.Pid)
          $killDriver49 = Stop-ProcessTree49 -TargetPid ([int]$killInfo49.DriverPid)
          Write-WatchLine ('WATCH_KILL reason=chain_wall_clock_exceeded runtime_pid=' + $killInfo49.Pid +
            ' runtime=' + $killRuntime49 + ' driver_pid=' + $killInfo49.DriverPid + ' driver=' + $killDriver49)
        } else {
          Write-WatchLine 'WATCH_KILL reason=chain_wall_clock_exceeded detail=no_open_attempt_nothing_to_kill'
        }
      }
      $attemptId = Close-DeadAttempt -StageNo $stageNo -SessionId $sessionId -Reason $reason
      $respawned = $false
      if ($AutoRespawn) {
        $gapOk = (([DateTimeOffset]::Now - $lastRespawnAt).TotalMinutes -ge $MinRespawnGapMinutes)
        if ($respawnCount -ge $MaxRespawn) {
          Write-WatchLine ('WATCH_RESPAWN_EXHAUSTED count=' + $respawnCount + ' max=' + $MaxRespawn)
        } elseif (-not $gapOk) {
          Write-WatchLine ('WATCH_RESPAWN_COOLDOWN remaining_min=' + [Math]::Ceiling($MinRespawnGapMinutes - ([DateTimeOffset]::Now - $lastRespawnAt).TotalMinutes))
        } else {
          $respawned = Invoke-AutoRespawn -StageNo $stageNo -OldSessionId $sessionId -Reason $reason
          if ($respawned) {
            $respawnCount++
            $lastRespawnAt = [DateTimeOffset]::Now
            $deadStreak = 0
          }
        }
      }
      if (-not $respawned) {
        $blocked = Set-ChainBlocked -StageNo $stageNo -AttemptId $attemptId
        if ($blocked) {
          Write-WatchLine ('WATCH_BLOCKED stage=' + $stageNo + ' attempt=' + $attemptId + ' detail=the chain was written as blocked, a human has to look at it')
          $blockRetry49 = $null
        } else {
          Write-WatchLine ('WATCH_BLOCK_FAILED stage=' + $stageNo + ' attempt=' + $attemptId + ' detail=the chain still says running, the watcher retries the block on every poll')
          $blockRetry49 = [pscustomobject]@{ StageNo = $stageNo; AttemptId = $attemptId }
        }
      }
    }

    if ($Once) {
      $exitCode = 0
      break
    }
    Start-Sleep -Seconds $IntervalSeconds
  }
}
finally {
  if (-not $Once) {
    try { Remove-Item -LiteralPath $watchLockPath -Force -ErrorAction SilentlyContinue } catch { }
  }
}

exit $exitCode
