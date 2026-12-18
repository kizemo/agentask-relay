<#
.SYNOPSIS
  Relay chain status notifier: turns "the chain is flying / the chain is over"
  into a fact the activating side can read (agentask-relay kit).

.DESCRIPTION
  A relay chain runs on its own, unattended. The side that activated it has
  no channel at all: nothing shows the progress while the chain is in flight,
  and nothing reports the result when the chain is finished. The human then
  waits for a chain that ended an hour ago.

  This script is that channel. It does three things:

    1. Status file: every read of the ledger and of the in-flight record writes
       one small docs/relay/chain-status.json (chain status / current stage /
       last attempt / artifacts / human next items). The file is rewritten on
       every poll, so it is alive while the chain runs.
    2. Completion report: when the chain status becomes done or blocked, the
       script appends a status block to the handoff (append only, human text is
       never touched), updates the prompt pointer, writes the machine made
       summary docs/relay/CHAIN-RESULT.md and asks msg.exe for a desktop
       notification (best effort, never fatal).
    3. Judgement without guessing: the watch mode polls at a fixed interval
       and handles every status transition exactly once, so a long wait never
       repeats itself.

  All files are written atomically (write to .tmp, then move), UTF-8 without
  BOM and LF line endings, so a reader never sees a half written file.

.EXAMPLE
  pwsh -NoProfile -File docs/relay/relay-notify.ps1 -Action status

.EXAMPLE
  pwsh -NoProfile -File docs/relay/relay-notify.ps1 -Action once `
      -HandoffPath handoff-relay.md -PromptPath next-relay-prompt.md

.EXAMPLE
  pwsh -NoProfile -File docs/relay/relay-notify.ps1 -Action watch -IntervalSec 20 -MaxMinutes 240 `
      -HandoffPath handoff-relay.md -PromptPath next-relay-prompt.md

.NOTES
  Exit code: 0 for every action, including a watch that timed out.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('status', 'once', 'watch')]
  [string]$Action,

  [string]$RepoRoot = '',
  [string]$LedgerPath = '',
  [string]$InflightPath = '',
  [string]$OutPath = '',
  [string]$HandoffPath = '',
  [string]$PromptPath = '',
  [int]$IntervalSec = 20,
  [int]$MaxMinutes = 240,
  [switch]$NoNotify
)

$ErrorActionPreference = 'Stop'

# --- paths ------------------------------------------------------------------
if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
  $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
} else {
  try { $RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).Path } catch { }
}

if ([string]::IsNullOrWhiteSpace($LedgerPath))   { $LedgerPath   = Join-Path $RepoRoot 'docs\relay.json' }
if ([string]::IsNullOrWhiteSpace($InflightPath)) { $InflightPath = Join-Path $RepoRoot 'docs\relay\.spawn-inflight.json' }
if ([string]::IsNullOrWhiteSpace($OutPath))      { $OutPath      = Join-Path $RepoRoot 'docs\relay\chain-status.json' }

# A relative path is always read against the repository root, never against
# the working directory of the caller.
foreach ($name in @('LedgerPath', 'InflightPath', 'OutPath')) {
  $value = (Get-Variable -Name $name -ValueOnly)
  if (-not [IO.Path]::IsPathRooted($value)) { $value = Join-Path $RepoRoot $value }
  Set-Variable -Name $name -Value ([IO.Path]::GetFullPath($value))
}

$relayDir = Split-Path -Parent $OutPath
$logPath  = Join-Path $relayDir 'relay-notify.log'
$resultPath = Join-Path $relayDir 'CHAIN-RESULT.md'

if ($IntervalSec -lt 1) { $IntervalSec = 1 }
if ($MaxMinutes -lt 0)  { $MaxMinutes = 0 }

# --- helpers ----------------------------------------------------------------
function New-Utf8NoBom {
  return (New-Object System.Text.UTF8Encoding($false))
}

function Write-Log {
  param([string]$Message)
  try {
    $dir = Split-Path -Parent $logPath
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
      New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $line = ('[{0}] {1}' -f $stamp, $Message) + "`n"
    [IO.File]::AppendAllText($logPath, $line, (New-Utf8NoBom))
  } catch {
    # The log is a diagnostic, never a reason to fail the run.
  }
}

function Ensure-ParentDir {
  param([string]$Path)
  $dir = Split-Path -Parent $Path
  if ($dir -and -not (Test-Path -LiteralPath $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
  }
}

# Atomic write: the reader either sees the old file or the new one, never a
# half written one.
function Write-AtomicFile {
  param([string]$Path, [string]$Content)
  Ensure-ParentDir -Path $Path
  $tmp = "$Path.tmp"
  [IO.File]::WriteAllText($tmp, $Content, (New-Utf8NoBom))
  try {
    Move-Item -LiteralPath $tmp -Destination $Path -Force -ErrorAction Stop
  } catch {
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue }
    Move-Item -LiteralPath $tmp -Destination $Path -Force
  }
}

function Append-TextFile {
  param([string]$Path, [string]$Content)
  Ensure-ParentDir -Path $Path
  [IO.File]::AppendAllText($Path, $Content, (New-Utf8NoBom))
}

# PowerShell 7 turns an ISO timestamp into a DateTime while Windows PowerShell
# 5.1 keeps the string. The status file has to carry the timestamp of the
# attempt as it was written, so the date kinds are asked for explicitly where
# the cmdlet supports it, and a DateTime is formatted back when it does not.
function ConvertFrom-JsonRaw {
  param([string]$Raw)
  $cmd = Get-Command -Name ConvertFrom-Json -ErrorAction SilentlyContinue
  if ($null -ne $cmd -and $cmd.Parameters.ContainsKey('DateKind')) {
    try { return ($Raw | ConvertFrom-Json -DateKind String) } catch { }
  }
  return ($Raw | ConvertFrom-Json)
}

function ConvertTo-RawString {
  param($Value)
  if ($null -eq $Value) { return '' }
  if ($Value -is [datetime]) {
    return $Value.ToString('yyyy-MM-ddTHH:mm:ss.FFFFFFFK', [Globalization.CultureInfo]::InvariantCulture)
  }
  return [string]$Value
}

function Read-JsonSafe {
  param([string]$Path)
  if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
  try {
    $raw = [IO.File]::ReadAllText($Path)
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    return (ConvertFrom-JsonRaw -Raw $raw)
  } catch {
    return $null
  }
}

function Resolve-TargetPath {
  param([string]$Path)
  if ([string]::IsNullOrWhiteSpace($Path)) { return '' }
  if ([IO.Path]::IsPathRooted($Path)) { return [IO.Path]::GetFullPath($Path) }
  return [IO.Path]::GetFullPath((Join-Path $RepoRoot $Path))
}

# The chain status of the last status block that was written into a file.
# An empty result means: no status block in that file.
function Get-LastMarkedStatus {
  param([string]$Path)
  if ([string]::IsNullOrWhiteSpace($Path)) { return '' }
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
  $raw = ''
  try { $raw = [IO.File]::ReadAllText($Path) } catch { return '' }
  $idx = $raw.LastIndexOf('RELAY-STATUS-BEGIN')
  if ($idx -lt 0) { return '' }
  $tail = $raw.Substring($idx)
  $m = [regex]::Match($tail, '(?m)^- chain status:[ ]*(\S+)')
  if ($m.Success) { return $m.Groups[1].Value }
  return ''
}

function Send-DesktopNotify {
  param([string]$Message)
  if ($NoNotify) { return }
  try {
    $null = & msg.exe '*' $Message 2>&1
  } catch {
    # No message queue, no interactive session: the notification is optional.
  }
}

# --- state ------------------------------------------------------------------
function Get-ChainState {
  $state = [ordered]@{
    updated_at    = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
    chain_status  = 'unknown'
    current_stage = 0
    max_stages    = 0
    notes_count   = 0
    next_session  = ''
    last_attempt  = $null
    artifacts     = @()
    human_next    = @(
      'git commit / push (never git add -A)',
      'review the human_next items in the handoff',
      'do not commit untracked files left over from before the chain'
    )
  }

  $ledger = Read-JsonSafe -Path $LedgerPath
  if ($null -ne $ledger) {
    $status = (ConvertTo-RawString $ledger.status).Trim()
    if ($status -ne '') { $state.chain_status = $status }
    $stage = 0
    if ([int]::TryParse([string]$ledger.current_stage, [ref]$stage)) { $state.current_stage = $stage }
    $max = 0
    if ([int]::TryParse([string]$ledger.max_stages, [ref]$max)) { $state.max_stages = $max }
    $state.next_session = (ConvertTo-RawString $ledger.next_session_id)
    if ($null -ne $ledger.notes) {
      $state.notes_count = @($ledger.notes | Where-Object { $null -ne $_ }).Count
    }
  }

  $inflight = Read-JsonSafe -Path $InflightPath
  if ($null -ne $inflight -and $null -ne $inflight.attempts) {
    $attempts = @($inflight.attempts | Where-Object { $null -ne $_ })
    if ($attempts.Count -gt 0) {
      $a = $attempts[$attempts.Count - 1]
      $lastBeat = ''
      if ($null -ne $a.PSObject.Properties['last_beat_at']) { $lastBeat = [string]$a.last_beat_at }
      $attemptStage = 0
      if (-not [int]::TryParse([string]$a.stage, [ref]$attemptStage)) { $attemptStage = 0 }
      $state.last_attempt = [ordered]@{
        attempt_id   = (ConvertTo-RawString $a.attempt_id)
        stage        = $attemptStage
        session_id   = (ConvertTo-RawString $a.session_id)
        model        = (ConvertTo-RawString $a.model)
        runtime      = (ConvertTo-RawString $a.runtime)
        state        = (ConvertTo-RawString $a.state)
        started_at   = (ConvertTo-RawString $a.started_at)
        ended_at     = (ConvertTo-RawString $a.ended_at)
        last_beat_at = $lastBeat
      }
    }
  }

  if (Test-Path -LiteralPath $relayDir -PathType Container) {
    $files = @(Get-ChildItem -LiteralPath $relayDir -Filter '*.md' -File -ErrorAction SilentlyContinue |
      Sort-Object LastWriteTime | Select-Object -Last 12)
    $state.artifacts = @($files | ForEach-Object { $_.Name })
  }

  return $state
}

function Write-StatusFile {
  param($State)
  $json = $State | ConvertTo-Json -Depth 6
  Write-AtomicFile -Path $OutPath -Content ($json + "`n")
}

# --- completion report -------------------------------------------------------
function Invoke-CompletionArtifacts {
  param($State, [bool]$SkipIfAlready = $false)

  $terminal = (([string]$State.chain_status -eq 'done') -or ([string]$State.chain_status -eq 'blocked'))
  if (-not $terminal) { return $false }

  $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')

  $attemptId    = '-'
  $attemptStage = '-'
  $attemptSid   = '-'
  $attemptModel = '-'
  $attemptState = '-'
  $attemptEnded = '-'
  if ($null -ne $State.last_attempt) {
    $attemptId    = [string]$State.last_attempt.attempt_id
    $attemptStage = [string]$State.last_attempt.stage
    $attemptSid   = [string]$State.last_attempt.session_id
    $attemptModel = [string]$State.last_attempt.model
    $attemptState = [string]$State.last_attempt.state
    $attemptEnded = [string]$State.last_attempt.ended_at
  }

  $lines = @()
  $lines += ('# Chain status auto-update - {0}' -f $stamp)
  $lines += ('- chain status: {0} / stage {1}/{2} / notes {3}' -f `
    [string]$State.chain_status, [string]$State.current_stage, [string]$State.max_stages, [string]$State.notes_count)
  $lines += ('- last attempt: {0} (stage {1} session {2} model {3} state {4} ended {5})' -f `
    $attemptId, $attemptStage, $attemptSid, $attemptModel, $attemptState, $attemptEnded)
  $lines += ('- artifacts: {0}' -f (@($State.artifacts) -join ', '))
  $lines += '- human next:'
  foreach ($h in @($State.human_next)) { $lines += ('- {0}' -f $h) }

  $block  = ($lines -join "`n")
  $marked = ("RELAY-STATUS-BEGIN`n" + $block + "`nRELAY-STATUS-END")

  $handoffTarget = Resolve-TargetPath -Path $HandoffPath
  $promptTarget  = Resolve-TargetPath -Path $PromptPath

  # Idempotence: a status block of the same chain status is already in the
  # target file, so the report was made before and must not be written twice.
  $already = $false
  if ($SkipIfAlready) {
    foreach ($target in @($handoffTarget, $promptTarget)) {
      if ($already) { break }
      if ($target -eq '') { continue }
      $markedStatus = Get-LastMarkedStatus -Path $target
      if ($markedStatus -ne '' -and $markedStatus -eq [string]$State.chain_status) { $already = $true }
    }
  }

  if (-not $already) {
    # 1) handoff: append only, the human text is never rewritten.
    if ($handoffTarget -ne '') {
      Append-TextFile -Path $handoffTarget -Content ("`n`n" + $marked + "`n")
      Write-Log ('handoff appended: ' + $handoffTarget)
    }

    # 2) prompt: append when it exists, create the pointer when it does not.
    if ($promptTarget -ne '') {
      if (Test-Path -LiteralPath $promptTarget -PathType Leaf) {
        Append-TextFile -Path $promptTarget -Content ("`n`n" + $marked + "`n")
      } else {
        $pointer = @(
          ('# Relay pointer (auto-updated {0})' -f $stamp),
          '',
          ('Chain status: {0} ({1}/{2})' -f [string]$State.chain_status, [string]$State.current_stage, [string]$State.max_stages),
          '',
          'Status file: docs/relay/chain-status.json',
          'Summary: docs/relay/CHAIN-RESULT.md'
        ) -join "`n"
        Write-AtomicFile -Path $promptTarget -Content ($pointer + "`n")
      }
      Write-Log ('prompt updated: ' + $promptTarget)
    }
  } else {
    Write-Log ('completion report skipped: status ' + [string]$State.chain_status + ' already reported')
  }

  # 3) machine made summary of the chain.
  Write-AtomicFile -Path $resultPath -Content ($block + "`n")
  Write-Log ('result written: ' + $resultPath)

  # 4) desktop notification, best effort.
  if (-not $already) {
    Send-DesktopNotify -Message ('Relay chain {0} - {1}/{2} stages - see docs/relay/CHAIN-RESULT.md' -f `
      [string]$State.chain_status, [string]$State.current_stage, [string]$State.max_stages)
  }

  return $true
}

# --- actions ----------------------------------------------------------------
$state = Get-ChainState
Write-StatusFile -State $state

if ($Action -eq 'status') {
  $attemptId = '-'
  $attemptState = '-'
  if ($null -ne $state.last_attempt) {
    $attemptId    = [string]$state.last_attempt.attempt_id
    $attemptState = [string]$state.last_attempt.state
  }
  Write-Output ('CHAIN_STATUS status={0} stage={1}/{2} attempt={3} state={4}' -f `
    [string]$state.chain_status, [string]$state.current_stage, [string]$state.max_stages, $attemptId, $attemptState)
  Write-Output ('CHAIN_STATUS_FILE {0}' -f $OutPath)
  Write-Log ('status: ' + [string]$state.chain_status)
  exit 0
}

if ($Action -eq 'once') {
  $handled = Invoke-CompletionArtifacts -State $state -SkipIfAlready $true
  Write-Output ('CHAIN_NOTIFY once status={0} completion_handled={1}' -f `
    [string]$state.chain_status, $(if ($handled) { 'true' } else { 'false' }))
  Write-Log ('once: handled=' + $(if ($handled) { 'true' } else { 'false' }))
  exit 0
}

# watch: every status transition is handled exactly once.
$prev = [string]$state.chain_status
$deadline = (Get-Date).AddMinutes($MaxMinutes)
$stopReason = 'timeout'
Write-Output ('NOTIFY_WATCH_STARTED interval_s={0} max_minutes={1}' -f $IntervalSec, $MaxMinutes)
Write-Log ('watch start prev=' + $prev + ' interval=' + $IntervalSec + 's max=' + $MaxMinutes + 'min')

while ($true) {
  $now = Get-Date
  if ($now -ge $deadline) { break }
  $remaining = ($deadline - $now).TotalSeconds
  $sleep = $remaining
  if ([double]$IntervalSec -lt $sleep) { $sleep = [double]$IntervalSec }
  if ($sleep -gt 0) { Start-Sleep -Milliseconds ([int]($sleep * 1000)) }

  $state = Get-ChainState
  Write-StatusFile -State $state

  if ([string]$state.chain_status -ne $prev) {
    Write-Output ('NOTIFY_WATCH_TRANSITION from={0} to={1}' -f $prev, [string]$state.chain_status)
    Write-Log ('watch transition ' + $prev + ' -> ' + [string]$state.chain_status)
    $null = Invoke-CompletionArtifacts -State $state -SkipIfAlready $false
    $prev = [string]$state.chain_status
    if ($prev -eq 'done' -or $prev -eq 'blocked') {
      $stopReason = 'terminal'
      break
    }
  }
}

Write-Output ('NOTIFY_WATCH_STOP reason={0}' -f $stopReason)
Write-Log ('watch stop reason=' + $stopReason)
exit 0
