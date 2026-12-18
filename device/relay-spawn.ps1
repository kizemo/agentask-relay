<#
.SYNOPSIS
  Start the next relay link for a CLI-based agent runtime (Claude Code / Codex CLI).

.DESCRIPTION
  The MCode runtime starts the next link with its built-in session_create tool, which no
  other runtime has. A CLI runtime starts the next link with a headless process instead:

    claude-code : claude -p "<prompt>" --output-format json --session-id <uuid> ...
    codex       : codex exec "<prompt>" --json ...

  This script builds that command, prints it, and only runs it when -Execute is given.
  The prompt is read from a file (the launcher writes docs\relay\next-relay-prompt.txt),
  so a long prompt never has to survive a shell quoting round trip.

  The session id is extracted from the runtime output; for claude-code the id is also
  requested up front with --session-id, so the id is known even when the runtime prints
  nothing parseable.

  The runtime is started with the chain workspace as its working directory: a headless
  CLI takes its working directory from the process, and --add-dir only widens the
  permission scope. The permission mode never asks (bypassPermissions by default) and
  the interactive question box is switched off, because a headless link has nobody to
  answer either of them. Those rules travel in a settings FILE
  (docs\relay\relay-settings.json) that is handed over with --settings, and the
  prompt is the LAST argument of the command line: the argument parser of the CLI
  build measured in B10 stops at the first positional argument, so every flag
  placed after the prompt is dropped. The raw runtime output is kept under
  docs\relay\relay-spawn-output\ so that a link which did nothing can be told
  apart from a link which worked.

  With -AdoptLock the relay lock is handed over to the new link by calling the sibling
  relay-lock.ps1 -Action adopt, which is the only supported way to transfer it. On
  claude-code the hand-over happens BEFORE the child process starts, so the new link
  owns the lock from its very first second and renew always names the real owner. If
  the child then fails, the lock is released again, so a broken link never leaves the
  chain behind a dead holder.

  Exit codes
    0  the command was built (dry run) or the link started and the session id was found
    2  invalid parameters, unknown runtime, missing prompt file, prompt too large
    3  the runtime CLI is missing, or the run failed, or the lock hand-over failed
    4  the run finished but no session id could be extracted

.EXAMPLE
  pwsh -NoProfile -ExecutionPolicy Bypass -File relay-spawn.ps1 -Runtime claude-code -PromptFile C:\repo\docs\relay\next-relay-prompt.txt
.EXAMPLE
  pwsh -NoProfile -ExecutionPolicy Bypass -File relay-spawn.ps1 -Runtime claude-code -PromptFile C:\repo\docs\relay\next-relay-prompt.txt -Execute -AdoptLock
#>
param(
  [Parameter(Mandatory = $true)]
  [string]$Runtime,

  [Parameter(Mandatory = $true)]
  [string]$PromptFile,

  [string]$WorkspaceDir = '',
  [string]$Model = '',
  # A headless link cannot answer a permission prompt, so the default must be a
  # mode that never asks. acceptEdits only auto-accepts file edits: every Bash
  # call would still wait for a human that is not there, which is how a chain
  # dies on its first command.
  [string]$PermissionMode = 'bypassPermissions',
  [string]$Sandbox = 'workspace-write',
  [string]$Approval = 'never',
  # Tools the headless runtime may use. A headless run cannot answer a
  # permission prompt, so anything not listed here is simply denied.
  [string]$AllowedTools = 'Bash,Read,Write,Edit,Glob,Grep',
  # Cost cap for one link. 0 means no cap.
  [double]$MaxBudgetUsd = 0,
  # Session id to use for the new link. Must be a UUID on claude-code.
  [string]$SessionId = '',
  [int]$MaxTurns = 0,
  # The stage this spawn creates (B43). It is the idempotency key: while an
  # attempt of this stage is alive, a second spawn of it is refused by the
  # driver, before any process is started.
  [int]$Stage = 0,
  [switch]$Execute,
  [switch]$AdoptLock,
  # Ephemeral workspace (B22): the workspace is a throwaway fixture, not a real
  # project. Claude Code keys every session by its working directory and writes
  # the entry into <user profile>\.claude\projects\<mangled cwd>, and the desktop
  # client renders exactly that directory as its project list: a test run leaves
  # a project behind that the user never asked for. With this switch the driver
  # moves the entry its own child created out of the registry and keeps the
  # transcript as evidence next to the run output.
  [switch]$EphemeralWorkspace,
  # The heartbeat keeps the evidence file growing while the child runs (R2).
  # A runtime that buffers its output until the very end leaves the file
  # untouched, and a file that does not grow cannot tell a live link from a
  # stuck one. A value of 0 or less turns the heartbeat off.
  [int]$HeartbeatSec = 15,
  # The provider the chain has to run on (R7). Two providers with the same
  # name and the same base url but a different key sit in DIFFERENT quota
  # pools, and the sidecar picks one of them by activeId alone. The chain
  # therefore has to be told which provider the main session uses.
  [string]$ExpectedProviderId = '',
  [string]$ExpectedProviderName = '',
  # How often a five hour quota block is waited out (R6). A daily or a weekly
  # quota is never waited out: it needs a human.
  [int]$MaxQuotaRetries = 2,
  # The diagnostic entry point of the quota classifier: it reads one text file,
  # prints the class of the provider limit it names and exits. It starts no
  # process, takes no lock and writes no ledger.
  [string]$QuotaProbe = '',
  # The retry index the diagnostic entry point uses to compute the wait time.
  [int]$QuotaRetryIndex = 0
)

$ErrorActionPreference = 'Stop'

function Say([string]$Text) { Write-Host $Text }

# Claude Code stores every session under a directory that is named after the
# working directory of the session, and the desktop client renders exactly that
# directory as its project list. The name is the path with every character that
# is not a letter or a digit replaced by a dash.
function Get-ClaudeProjectKey([string]$Path) {
  return ($Path -replace '[^A-Za-z0-9]', '-')
}
# The registry itself is looked up in every place a Claude build may keep it: a
# build that honours CLAUDE_CONFIG_DIR writes there, a build that ignores it
# writes under the profile of the current user. Both are checked, so the cleanup
# works on either build.
function Get-ProjectRegistryCandidates {
  $list = New-Object System.Collections.Generic.List[string]
  $cfg = $env:CLAUDE_CONFIG_DIR
  if (-not [string]::IsNullOrWhiteSpace($cfg)) { $list.Add((Join-Path $cfg 'projects')) }
  foreach ($profile in @(Get-ProfileDirectories)) {
    $list.Add((Join-Path $profile '.claude\projects'))
  }
  return @($list | Select-Object -Unique)
}

# The profile directory is derived at run time and never written down: the kit
# is installed into other machines and other users, so a home path of its own
# would be wrong everywhere else. Three sources, all of them optional:
# the shell home variable, the drive plus path pair Windows keeps for the
# profile, and the application data folder whose two parents are the profile.
function Get-ProfileDirectories {
  $list = New-Object System.Collections.Generic.List[string]
  if (-not [string]::IsNullOrWhiteSpace($env:HOME)) { $list.Add($env:HOME) }
  $drive = $env:HOMEDRIVE
  $tail = $env:HOMEPATH
  if (-not [string]::IsNullOrWhiteSpace($drive) -and -not [string]::IsNullOrWhiteSpace($tail)) {
    if ($tail -notmatch '^[\\/]') { $tail = '\' + $tail }
    $list.Add($drive + $tail)
  }
  $appData = [Environment]::GetFolderPath('ApplicationData')
  if (-not [string]::IsNullOrWhiteSpace($appData)) {
    $profile = Split-Path -Parent (Split-Path -Parent $appData)
    if (-not [string]::IsNullOrWhiteSpace($profile)) { $list.Add($profile) }
  }
  return @($list | Select-Object -Unique)
}

# --- helpers: the provider of the chain (R7) and the quota of the provider (R6) --
# The provider configuration of the cc-haha desktop client. The sidecar picks
# the provider by activeId alone, so the chain has to know which provider it
# really runs on: two providers with the same name and the same base url but a
# different key sit in different quota pools.
function Get-ProviderConfigCandidates {
  $list = New-Object System.Collections.Generic.List[string]
  $cfg = $env:CLAUDE_CONFIG_DIR
  if (-not [string]::IsNullOrWhiteSpace($cfg)) { $list.Add((Join-Path $cfg 'cc-haha\providers.json')) }
  foreach ($profile in @(Get-ProfileDirectories)) {
    $list.Add((Join-Path $profile '.claude\cc-haha\providers.json'))
  }
  return @($list | Select-Object -Unique)
}

# The active provider of the configuration. The api key is read but never
# returned and never printed: the log of a run is evidence and must not carry
# a secret.
function Get-ActiveProvider {
  $path = ''
  foreach ($cand in @(Get-ProviderConfigCandidates)) {
    if (Test-Path -LiteralPath $cand -PathType Leaf) { $path = $cand; break }
  }
  if ($path -eq '') { return $null }
  $obj = $null
  try { $obj = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
  if ($null -eq $obj) { return $null }
  $activeId = [string]$obj.activeId
  if ([string]::IsNullOrWhiteSpace($activeId)) { return $null }
  $hit = $null
  foreach ($cand in @($obj.providers)) {
    if ($null -eq $cand) { continue }
    if ([string]$cand.id -eq $activeId) { $hit = $cand; break }
  }
  if ($null -eq $hit) { return $null }
  return [pscustomobject]@{
    ActiveId = $activeId
    Name = [string]$hit.name
    BaseUrl = [string]$hit.baseUrl
    Source = $path
  }
}

# The wait between two attempts of a five hour quota block. The base and the
# cap come from the environment so a test can press the wait down to a second.
function Get-QuotaBaseSeconds {
  $v = 0
  if (-not [string]::IsNullOrWhiteSpace($env:RELAY_QUOTA_BASE_SEC)) {
    if ([int]::TryParse([string]$env:RELAY_QUOTA_BASE_SEC, [ref]$v) -and $v -gt 0) { return $v }
  }
  return 60
}
function Get-QuotaCapSeconds {
  $v = 0
  if (-not [string]::IsNullOrWhiteSpace($env:RELAY_QUOTA_CAP_SEC)) {
    if ([int]::TryParse([string]$env:RELAY_QUOTA_CAP_SEC, [ref]$v) -and $v -gt 0) { return $v }
  }
  return 1800
}
function Get-QuotaWaitSeconds([int]$Index) {
  $base = Get-QuotaBaseSeconds
  $cap = Get-QuotaCapSeconds
  $wait = $base
  if ($Index -gt 0) {
    for ($i = 0; $i -lt $Index; $i++) {
      $wait = $wait * 2
      if ($wait -ge $cap) { return $cap }
    }
  }
  if ($wait -gt $cap) { return $cap }
  return $wait
}

# A provider answers with a 429 when the quota of its key is used up. The
# number alone is not enough: it shows up in addresses and in ids as well. It
# counts as a rate limit when the same paragraph names a limit.
function Test-QuotaParagraph49([string]$Text) {
  if ([string]::IsNullOrWhiteSpace($Text)) { return $false }
  if ($Text -notmatch '(?i)\b429\b') { return $false }
  if ($Text -match '(?i)rate limit|quota|usage limit|too many requests') { return $true }
  return $false
}

# The class of the quota: none, block_5h, period or unknown. A five hour
# block resets by itself and is worth waiting out, a daily or a weekly quota
# needs a human, and a 429 that names neither cannot be told apart from a
# block by text alone.
function Get-QuotaClass49([string]$Text) {
  $hit = $false
  foreach ($para in @([regex]::Split([string]$Text, '(?m)^\s*$'))) {
    if (Test-QuotaParagraph49 $para) { $hit = $true; break }
  }
  if (-not $hit) {
    # The paragraphs are the rule, and the whole text is the safety net: a
    # provider that prints the status code and the reason in two blocks is
    # still a rate limit.
    if (Test-QuotaParagraph49 ([string]$Text)) { $hit = $true }
  }
  if (-not $hit) { return 'none' }
  if ($Text -match '(?i)daily|weekly|monthly|per day|per week|per month|day quota|week quota|month quota') { return 'period' }
  if ($Text -match '(?i)5 ?hour|five hour|hourly|reset(s)? in|block') { return 'block_5h' }
  return 'unknown'
}

# --- 1. parameters --------------------------------------------------------------
$cliRuntimes = @('claude-code', 'codex', 'cc-haha')
# cc-haha (the Claude Code Haha desktop client) speaks the same CLI protocol as
# Claude Code: the same flags, the same --output-format json result and the
# same session id in the output. Only the executable and the provider are
# different, so both runtimes share every branch of the command builder.
$isClaudeCli = ($Runtime -eq 'claude-code' -or $Runtime -eq 'cc-haha')
if ($cliRuntimes -notcontains $Runtime) {
  Say ("FAIL reason=runtime_not_cli runtime=" + $Runtime + " cli_runtimes=" + ($cliRuntimes -join ','))
  exit 2
}
if (-not (Test-Path -LiteralPath $PromptFile -PathType Leaf)) {
  Say ("FAIL reason=prompt_file_missing path=" + $PromptFile)
  exit 2
}
$promptPath = (Resolve-Path -LiteralPath $PromptFile).Path
$promptText = [IO.File]::ReadAllText($promptPath)
if ($promptText.Length -gt 60000) {
  Say ("FAIL reason=prompt_too_large chars=" + $promptText.Length + " limit=60000")
  exit 2
}
# The quota probe is a diagnostic entry point: it reads one text file, prints
# the class of the provider limit it names and exits. It starts no process,
# takes no lock, writes no ledger and does not look at the provider.
if (-not [string]::IsNullOrWhiteSpace($QuotaProbe)) {
  $probeText = ''
  if (Test-Path -LiteralPath $QuotaProbe -PathType Leaf) {
    try { $probeText = [IO.File]::ReadAllText($QuotaProbe, [Text.UTF8Encoding]::new($false)) } catch { $probeText = '' }
  }
  $probeClass = Get-QuotaClass49 $probeText
  $probeIs429 = 'false'
  if ($probeClass -ne 'none') { $probeIs429 = 'true' }
  Say ("QUOTA_CLASS class=" + $probeClass + " is_429=" + $probeIs429 + " wait_s=" + (Get-QuotaWaitSeconds $QuotaRetryIndex))
  exit 0
}
if ([string]::IsNullOrWhiteSpace($WorkspaceDir)) { $WorkspaceDir = (Get-Location).Path }
if (-not (Test-Path -LiteralPath $WorkspaceDir -PathType Container)) {
  Say ("FAIL reason=workspace_missing path=" + $WorkspaceDir)
  exit 2
}
$WorkspaceDir = (Resolve-Path -LiteralPath $WorkspaceDir).Path
if ($MaxTurns -lt 0) { $MaxTurns = 0 }

# --- 1b. the cc-haha launcher --------------------------------------------------
# The Claude Code Haha desktop client installs its own CLI launcher:
#   %USERPROFILE%\.local\bin\claude-haha.cmd
# and that launcher declares the three things the sidecar needs:
#   set "SIDECAR=..."            the bundled Claude Code binary
#   set "APP_ROOT=..."           the app root the sidecar is started with
#   set "CLAUDE_CONFIG_DIR=..."  the config dir that carries the cc-haha provider
# The launcher is read instead of guessed, and the sidecar is started directly: a
# .cmd would put the prompt through cmd.exe quoting, and a prompt of a few
# kilobytes with quotes and newlines does not survive that.
function Resolve-ClaudeHahaCli {
  $result = [pscustomobject]@{ Exe = ''; Prefix = @(); ConfigDir = ''; Source = 'none' }
  $candidates = New-Object System.Collections.Generic.List[string]
  if (-not [string]::IsNullOrWhiteSpace($env:CC_HAHA_CLI)) { $candidates.Add([string]$env:CC_HAHA_CLI) }
  foreach ($profile in @(Get-ProfileDirectories)) {
    $candidates.Add((Join-Path $profile '.local\bin\claude-haha.cmd'))
  }
  $launcher = ''
  foreach ($c in @($candidates)) {
    if ((-not [string]::IsNullOrWhiteSpace($c)) -and (Test-Path -LiteralPath $c -PathType Leaf)) { $launcher = $c; break }
  }
  $sidecar = ''
  $appRoot = ''
  $configDir = ''
  if ($launcher -ne '') {
    $launcherText = ''
    try { $launcherText = [IO.File]::ReadAllText($launcher) } catch { $launcherText = '' }
    if ($launcherText -match '(?im)^\s*set\s+"SIDECAR=(.+?)"\s*$') { $sidecar = $Matches[1].Trim() }
    if ($launcherText -match '(?im)^\s*set\s+"APP_ROOT=(.+?)"\s*$') { $appRoot = $Matches[1].Trim() }
    if ($launcherText -match '(?im)^\s*set\s+"CLAUDE_CONFIG_DIR=(.+?)"\s*$') { $configDir = $Matches[1].Trim() }
    if ($sidecar -ne '' -and (Test-Path -LiteralPath $sidecar -PathType Leaf)) {
      $result.Exe = $sidecar
      $result.Prefix = @('cli', '--app-root', $appRoot)
      $result.ConfigDir = $configDir
      $result.Source = 'claude-haha.cmd'
      return $result
    }
  }
  # The launcher is gone but the desktop client is still installed: the sidecar
  # is looked up in the standard install roots.
  $roots = New-Object System.Collections.Generic.List[string]
  foreach ($pf in @([Environment]::GetFolderPath('ProgramFiles'), [Environment]::GetFolderPath('ProgramFilesX86'), $env:LOCALAPPDATA)) {
    if ([string]::IsNullOrWhiteSpace([string]$pf)) { continue }
    $roots.Add((Join-Path $pf 'Claude Code Haha\resources\app.asar.unpacked\src-tauri\binaries'))
  }
  foreach ($r in @($roots)) {
    if (-not (Test-Path -LiteralPath $r -PathType Container)) { continue }
    $hit = @(Get-ChildItem -LiteralPath $r -Filter 'claude-sidecar*.exe' -File -ErrorAction SilentlyContinue | Select-Object -First 1)
    if ($hit.Count -gt 0) {
      $result.Exe = $hit[0].FullName
      $result.Prefix = @('cli', '--app-root', $r)
      $result.ConfigDir = $configDir
      $result.Source = 'install_root'
      return $result
    }
  }
  if ((-not [string]::IsNullOrWhiteSpace($env:CC_HAHA_CLI)) -and (Test-Path -LiteralPath $env:CC_HAHA_CLI -PathType Leaf)) {
    $result.Exe = [string]$env:CC_HAHA_CLI
    $result.Source = 'env'
  }
  return $result
}

# --- 2. build the command ------------------------------------------------------
# Session id resolution. On claude-code the id is known BEFORE the run, and that
# is what makes an unattended chain work: the lock can be handed over to the new
# link before it starts, and the previous link can already record
# next_session_id in the ledger before spawning. Precedence: explicit
# -SessionId, then the ledger's next_session_id (the previous link wrote it),
# then a fresh UUID.
$requestedSessionId = ''
$sessionIdSource = 'none'
if ($isClaudeCli) {
  if (-not [string]::IsNullOrWhiteSpace($SessionId)) {
    $parsedId = [guid]::Empty
    if ([guid]::TryParse($SessionId, [ref]$parsedId)) {
      $requestedSessionId = $parsedId.ToString()
      $sessionIdSource = 'parameter'
    } else {
      Say ("FAIL reason=session_id_not_uuid value=" + $SessionId)
      exit 2
    }
  }
  if ($requestedSessionId -eq '') {
    # The ledger lives in the chain workspace, not next to this script: the driver
    # is a template that also runs from tool\templates, so the workspace is the
    # only trustworthy anchor.
    $ledgerNext = ''
    $ledgerFile = Join-Path $WorkspaceDir 'docs\relay.json'
    if (Test-Path -LiteralPath $ledgerFile -PathType Leaf) {
      try {
        $ledgerObj = Get-Content -LiteralPath $ledgerFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -ne $ledgerObj -and -not [string]::IsNullOrWhiteSpace([string]$ledgerObj.next_session_id)) {
          $ledgerNext = [string]$ledgerObj.next_session_id
        }
      } catch {
        $ledgerNext = ''
      }
    }
    $parsedLedger = [guid]::Empty
    if ($ledgerNext -ne '' -and [guid]::TryParse($ledgerNext, [ref]$parsedLedger)) {
      $requestedSessionId = $parsedLedger.ToString()
      $sessionIdSource = 'ledger'
    } else {
      $requestedSessionId = [guid]::NewGuid().ToString()
      $sessionIdSource = 'generated'
    }
  }
}

# --- 2a. chain gate: only a running chain may be spawned -----------------------
# A blocked or finished chain that is still spawned runs work no human approved:
# the driver used to read next_session_id out of the ledger without ever looking
# at status, so a chain a human had stopped could still take another turn. The
# ledger is the only place that knows, so it is read here even when the caller
# passed -SessionId. A workspace without a ledger is allowed on purpose: the
# driver is also used before a chain exists.
$spawnLedgerFile = Join-Path $WorkspaceDir 'docs\relay.json'
$spawnLedgerStatus = 'absent'
if (Test-Path -LiteralPath $spawnLedgerFile -PathType Leaf) {
  try {
    $spawnLedgerObj = Get-Content -LiteralPath $spawnLedgerFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($null -eq $spawnLedgerObj) {
      $spawnLedgerStatus = 'unreadable'
    } else {
      $spawnLedgerStatus = ([string]$spawnLedgerObj.status).Trim().ToLowerInvariant()
    }
  } catch {
    $spawnLedgerStatus = 'unreadable'
  }
}
Say ("SPAWN_LEDGER status=" + $spawnLedgerStatus + " path=" + $spawnLedgerFile)
if ($spawnLedgerStatus -ne 'absent' -and $spawnLedgerStatus -ne 'running') {
  $chainWhy = "status=" + $spawnLedgerStatus + " hint=a_blocked_done_pending_or_unreadable_chain_needs_a_human_decision_first"
  if ($Execute) {
    Say ("FAIL reason=chain_not_running " + $chainWhy)
    Say 'HINT=relay-ledger.ps1 -Action status shows the chain state; only a human moves a chain out of blocked.'
    exit 3
  }
  Say ("WARN reason=chain_not_running " + $chainWhy + " (dry_run_would_not_execute)")
}

# --- 2a-0. the provider of the chain (R7) ---------------------------------------
# Two providers with the same name and the same base url but a different key
# sit in DIFFERENT quota pools, and the sidecar picks one of them by activeId
# alone. A chain that runs on the wrong one is killed by the quota of a key
# the main session does not use. The check therefore runs before the in-flight
# gate: nothing is claimed and no process is started when it fails.
$providerActiveId = ''
$providerActiveName = ''
$providerObj = Get-ActiveProvider
if ($null -eq $providerObj) {
  Say 'WARN reason=provider_config_not_found hint=the_chain_cannot_prove_which_provider_it_uses'
} else {
  $providerActiveId = $providerObj.ActiveId
  $providerActiveName = $providerObj.Name
  Say ("SPAWN_PROVIDER active_id=" + $providerActiveId + " name=" + $providerActiveName + " base_url=" + $providerObj.BaseUrl + " source=" + $providerObj.Source)
  if ((-not [string]::IsNullOrWhiteSpace($ExpectedProviderId)) -and ($ExpectedProviderId -ne $providerActiveId)) {
    Say ("FAIL reason=provider_mismatch active_id=" + $providerActiveId + " expected_id=" + $ExpectedProviderId + " hint=the_active_provider_is_not_the_one_the_main_session_uses; switch_it_or_start_the_chain_with_the_same_provider")
    exit 2
  }
  if ((-not [string]::IsNullOrWhiteSpace($ExpectedProviderName)) -and ($ExpectedProviderName -ne $providerActiveName)) {
    Say ("FAIL reason=provider_mismatch active_id=" + $providerActiveId + " name=" + $providerActiveName + " expected_name=" + $ExpectedProviderName + " hint=the_active_provider_is_not_the_one_the_main_session_uses; switch_it_or_start_the_chain_with_the_same_provider")
    exit 2
  }
  if ([string]::IsNullOrWhiteSpace($ExpectedProviderId) -and [string]::IsNullOrWhiteSpace($ExpectedProviderName)) {
    Say ("WARN reason=provider_unverified active_id=" + $providerActiveId + " name=" + $providerActiveName + " hint=the_chain_cannot_prove_it_uses_the_same_quota_pool_as_the_main_session")
  }
}
# The model may name its provider: providerId/modelId. The sidecar can only
# use the active provider, so a model of another provider is refused here
# instead of dying later with a provider error.
if (($providerActiveId -ne '') -and ($Model -match '^([^/]+)/(.+)$')) {
  $modelProviderId = $matches[1]
  $modelId = $matches[2]
  if ($modelProviderId -ne $providerActiveId) {
    Say ("FAIL reason=provider_not_active provider_id=" + $modelProviderId + " active_id=" + $providerActiveId + " hint=the_sidecar_can_only_use_the_active_provider; switch_the_active_provider_first")
    exit 2
  }
  $Model = $modelId
  Say ("SPAWN_MODEL provider_id=" + $modelProviderId + " model=" + $modelId)
}

# --- 2a-bis. the in-flight gate: one stage, one live attempt --------------------
# The four gates of the kit stop two sessions from writing the same project at
# the same time. They do NOT stop the same stage of the same chain from being
# started twice: a permit only guarantees ONE consumption, and a second spawn
# takes a FRESH permit. The in-flight ledger is the record that closes that
# hole. Every attempt of a stage is written there BEFORE the child process
# starts, and a second attempt of the same stage is refused while the first one
# is still alive.
#
# Two keys are checked: the stage number and the session id. The session id is
# always known (the ledger writes it before the spawn), and it is exactly the id
# the old driver handed to a second CLI when a stage was retried: two processes
# with one session id write one transcript.
$lockScript = Join-Path $PSScriptRoot 'relay-lock.ps1'
if (-not (Test-Path -LiteralPath $lockScript -PathType Leaf)) {
  Say ("FAIL reason=lock_script_missing path=" + $lockScript)
  exit 2
}
# The stage the new link runs is read from the prompt header (RELAY_STAGE=N).
# The spawn command is the same text in every stage of the chain, so the number
# cannot be baked into it: a driver that was started by hand, or a chain that
# was resumed in the middle, still names the stage it is really starting.
$resolvedStage = $Stage
$stageSource = 'parameter'
if ($resolvedStage -le 0) {
  $stageMatch = [regex]::Match($promptText, '(?m)^RELAY_STAGE=(\d+)\s*$')
  if ($stageMatch.Success) {
    $resolvedStage = [int]$stageMatch.Groups[1].Value
    $stageSource = 'prompt'
  }
}
if ($resolvedStage -le 0) {
  # The ledger names the running stage too. It is the last resort, used only
  # when the prompt carries no header at all.
  try {
    if (Test-Path -LiteralPath $spawnLedgerFile -PathType Leaf) {
      $stageLedger = Get-Content -LiteralPath $spawnLedgerFile -Raw -Encoding UTF8 | ConvertFrom-Json
      $stageNum = 0
      if ([int]::TryParse([string]$stageLedger.current_stage, [ref]$stageNum)) {
        $resolvedStage = $stageNum
        $stageSource = 'ledger'
      }
    }
  } catch {
  }
}
Say ("SPAWN_STAGE stage=" + $resolvedStage + " source=" + $stageSource)
# The session key of the gate is the id of the link that is about to start. On
# claude-code it is the id the driver hands to the CLI. Codex has no
# --session-id, but the ledger still names the link that was meant to start, and
# that name is the second key of the gate.
$inflightSessionId = $requestedSessionId
if ([string]::IsNullOrWhiteSpace($inflightSessionId)) {
  try {
    if (Test-Path -LiteralPath $spawnLedgerFile -PathType Leaf) {
      $sidLedger = Get-Content -LiteralPath $spawnLedgerFile -Raw -Encoding UTF8 | ConvertFrom-Json
      if (-not [string]::IsNullOrWhiteSpace([string]$sidLedger.next_session_id)) {
        $inflightSessionId = [string]$sidLedger.next_session_id
      }
    }
  } catch {
  }
}
$outDir = Join-Path $WorkspaceDir 'docs\relay\relay-spawn-output'
$outFileStem = $inflightSessionId
if ([string]::IsNullOrWhiteSpace($outFileStem)) { $outFileStem = 'stage-' + [string]$resolvedStage }
$inflightOutputFile = Join-Path $outDir ($outFileStem + '.txt')
$inflightAttemptId = ''
$claimArgs = @('-Action', 'inflight-claim', '-Stage', [string]$resolvedStage, '-SessionId', $inflightSessionId, '-OutputFile', $inflightOutputFile, '-Runtime', $Runtime, '-Model', $Model)
if (-not $Execute) {
  # A dry run reports the state of the gate but claims nothing: nothing runs.
  $claimArgs[1] = 'inflight-check'
}
$claimOut = @(& (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $lockScript @claimArgs 2>&1 | ForEach-Object { [string]$_ })
$claimExit = $LASTEXITCODE
foreach ($claimLine in $claimOut) {
  Say ("SPAWN_GATE " + $claimLine)
  if ($claimLine -match 'SPAWN_INFLIGHT_CLAIMED attempt=(\S+)') { $inflightAttemptId = $matches[1] }
}
if ($claimExit -ne 0) {
  $gateStale = (($claimOut -join "`n") -match 'SPAWN_INFLIGHT stale')
  $gateWhy = if ($gateStale) { 'stage_already_spawned_stale' } else { 'stage_already_spawned' }
  if (-not $Execute) {
    Say ("WARN reason=" + $gateWhy + " stage=" + $resolvedStage + " sid=" + $inflightSessionId + " (dry_run_would_not_execute)")
  } else {
    Say ("FAIL reason=" + $gateWhy + " stage=" + $resolvedStage + " sid=" + $inflightSessionId)
    Say 'HINT=an attempt of this stage is registered and was not closed; do not start a second writer. Inspect it with relay-lock.ps1 -Action inflight-check -Stage <n>, and clear it with -Action inflight-clear only after the previous run is provably dead.'
    exit 3
  }
}

# Closing the attempt is what makes a retry legal: a finished or failed attempt
# is history, and only a live one blocks the next attempt of the stage.
function Close-Attempt([string]$AttemptState) {
  if ($inflightAttemptId -eq '') { return }
  if (-not (Test-Path -LiteralPath $lockScript -PathType Leaf)) { return }
  & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $lockScript -Action inflight-record -AttemptId $inflightAttemptId -State $AttemptState -SessionId $inflightSessionId | Out-Null
  if ($LASTEXITCODE -eq 0) {
    Say ("SPAWN_INFLIGHT_CLOSED attempt=" + $inflightAttemptId + " state=" + $AttemptState)
  }
}

# The pids of the attempt go into the ledger as soon as the child exists (B49).
# If the driver dies in the next minute, the gate sees two processes that are
# both gone and can take the stage over; without the pids the attempt would
# only look quiet, and a quiet attempt is never cleared by the gate.
function Record-AttemptChildPid([int]$ChildPid) {
  if ($ChildPid -le 0) { return }
  if ($inflightAttemptId -eq '') { return }
  if (-not (Test-Path -LiteralPath $lockScript -PathType Leaf)) { return }
  & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $lockScript `
      -Action inflight-record -AttemptId $inflightAttemptId -ProcId $ChildPid -DriverPid $PID `
      -SessionId $inflightSessionId | Out-Null
  if ($LASTEXITCODE -eq 0) {
    Say ("SPAWN_INFLIGHT_PIDS attempt=" + $inflightAttemptId + " pid=" + $ChildPid + " driver_pid=" + $PID)
  }
}

# One command line for the child (B49). The list of arguments becomes the one
# string that CreateProcess takes, with the quoting rules of CommandLineToArgvW:
# an argument with a space or a quote goes into double quotes, a quote inside it
# is escaped with a backslash, and the backslashes in front of that quote are
# doubled.
function Format-CommandLine49([string[]]$Arguments) {
  $parts = @()
  foreach ($a in $Arguments) {
    if ($null -eq $a) { $parts += '""'; continue }
    $s = [string]$a
    if ($s -eq '') { $parts += '""'; continue }
    if ($s -notmatch '[\s"]') { $parts += $s; continue }
    $sb = [Text.StringBuilder]::new()
    [void]$sb.Append('"')
    $slashes = 0
    foreach ($ch in $s.ToCharArray()) {
      if ($ch -eq [char]'\') { $slashes++; continue }
      if ($ch -eq [char]'"') {
        [void]$sb.Append('\' * ($slashes * 2 + 1))
        [void]$sb.Append('"')
        $slashes = 0
        continue
      }
      if ($slashes -gt 0) { [void]$sb.Append('\' * $slashes); $slashes = 0 }
      [void]$sb.Append($ch)
    }
    if ($slashes -gt 0) { [void]$sb.Append('\' * ($slashes * 2)) }
    [void]$sb.Append('"')
    $parts += $sb.ToString()
  }
  return ($parts -join ' ')
}

# The bytes the child wrote so far are copied into the evidence file (B49).
# The copy is a raw byte copy on purpose: the file has to stay exactly what the
# child wrote. Reading the child through a console code page (936 on this
# machine) and writing it back as UTF-8 turns every CJK character into
# rubbish, and that rubbish is then read as evidence.
function Copy-AppendedBytes49([string]$Source, [long]$Offset, [System.IO.FileStream]$Dest) {
  if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) { return $Offset }
  try {
    $fs = [System.IO.File]::Open($Source, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
    try {
      $len = $fs.Length
      if ($len -le $Offset) { return $Offset }
      [void]$fs.Seek($Offset, [System.IO.SeekOrigin]::Begin)
      $buf = New-Object byte[] 65536
      while ($fs.Position -lt $len) {
        $want = [int][Math]::Min([double]$buf.Length, [double]($len - $fs.Position))
        $read = $fs.Read($buf, 0, $want)
        if ($read -le 0) { break }
        $Dest.Write($buf, 0, $read)
      }
      $Dest.Flush()
      return $fs.Position
    } finally {
      $fs.Dispose()
    }
  } catch {
    return $Offset
  }
}

# The runtime tells the driver that its turn is over (B49). The signal is a
# line that the runtime itself prints when the turn is done: the result object
# of the claude CLI, or the end of a turn of the codex CLI. A runtime that
# prints no such line leaves the driver with the old rule: the run ends when
# the child process ends.
function Find-TurnSignal49([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
  $text = ''
  try {
    $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
    try {
      $take = [int][Math]::Min([double]65536, [double]$fs.Length)
      if ($take -le 0) { return '' }
      [void]$fs.Seek(-$take, [System.IO.SeekOrigin]::End)
      $buf = New-Object byte[] $take
      $read = $fs.Read($buf, 0, $take)
      if ($read -le 0) { return '' }
      $text = [Text.Encoding]::UTF8.GetString($buf, 0, $read)
    } finally {
      $fs.Dispose()
    }
  } catch {
    return ''
  }
  if ($text -match '"type"\s*:\s*"result"') { return 'runtime_result_object' }
  if ($text -match '"type"\s*:\s*"turn_complete"') { return 'runtime_turn_complete' }
  return ''
}

# A headless link cannot answer a question, and a question nobody answers turns
# into a multi-minute stall in the middle of a stage.
#
# The permission rules travel in a settings FILE, not in CLI flags. Measured on
# claude 999.0.0-local (2026-11-25) two things decide whether they are honoured:
# the key has to sit inside "permissions" (a top level "defaultMode" is read and
# ignored, which is why the machine wide ~/.claude/settings.json never actually
# put the machine into bypass mode), and the settings file is only read at all
# when the prompt is the LAST argument of the command line, because the argument
# parser of that build stops at the first positional argument. The file doubles
# as evidence of what the link was allowed to do.
$headlessSettings = '{"autoQuestion":{"enabled":false},"defaultMode":"bypassPermissions","permissions":{"defaultMode":"bypassPermissions","allow":["Bash","Bash(pwsh:*)","Bash(powershell:*)","Read","Write","Edit","Glob","Grep"]}}'
$budgetArg = ''
if ($MaxBudgetUsd -gt 0) {
  $budgetArg = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.####}', $MaxBudgetUsd)
}

$settingsFile = Join-Path $WorkspaceDir 'docs\relay\relay-settings.json'

$cmdArgs = @()
$exe = ''
# The cc-haha launcher is a prefix of its own: the sidecar takes the cli
# subcommand and the app root before the Claude Code flags.
$cliPrefix = @()

if ($isClaudeCli) {
  if ($Runtime -eq 'cc-haha') {
    # The cc-haha CLI is not a stock "claude" on the PATH: the desktop client
    # installs its own launcher (claude-haha.cmd) that runs the bundled sidecar
    # with the cc-haha config dir and the cc-haha provider. A stock Claude Code
    # CLI would answer with a different provider, so the launcher is resolved
    # by name and its own declaration is read, never guessed.
    $resolved37 = Resolve-ClaudeHahaCli
    if ($resolved37.Exe -ne '') {
      $exe = $resolved37.Exe
      $cliPrefix = @($resolved37.Prefix)
      if ($resolved37.ConfigDir -ne '') { $env:CLAUDE_CONFIG_DIR = $resolved37.ConfigDir }
      Say ("SPAWN_CC_HAHA_CLI exe=" + $exe + " prefix=" + ($cliPrefix -join ' ') + " config_dir=" + $resolved37.ConfigDir + " source=" + $resolved37.Source)
    } else {
      $exe = 'claude'
      Say 'WARN reason=cc_haha_cli_not_found action=fallback_to_path_lookup hint=install_the_cc_haha_cli_or_set_CC_HAHA_CLI'
    }
  } else {
    $exe = 'claude'
  }
  # The prompt goes LAST, after every option. On the CLI build measured in B10 the
  # argument parser stops at the first positional argument, so a flag that follows
  # the prompt is dropped: with the prompt first, --settings, --permission-mode,
  # --add-dir, --session-id, --output-format and --max-budget-usd were all
  # ignored, the link ran in default mode and every pwsh call came back as
  # "This command requires approval". With the prompt last the same command
  # honours every flag.
  $cmdArgs = @()
  if ($cliPrefix.Count -gt 0) { $cmdArgs += $cliPrefix }
  $cmdArgs += @('--output-format', 'json', '--session-id', $requestedSessionId, '--add-dir', $WorkspaceDir)
  if (-not [string]::IsNullOrWhiteSpace($Model)) { $cmdArgs += @('--model', $Model) }
  if (-not [string]::IsNullOrWhiteSpace($PermissionMode)) { $cmdArgs += @('--permission-mode', $PermissionMode) }
  if (-not [string]::IsNullOrWhiteSpace($AllowedTools)) { $cmdArgs += @('--allowedTools', $AllowedTools) }
  $cmdArgs += @('--settings', $settingsFile)
  if ($budgetArg -ne '') { $cmdArgs += @('--max-budget-usd', $budgetArg) }
  if ($MaxTurns -gt 0) {
    # A turn cap is only useful when the build knows the flag. The build that
    # was measured on this machine does not know it, and an unknown flag makes
    # the whole link fail before it does anything at all. The help of the build
    # is asked once and the cap is dropped with a warning when the flag is
    # unknown, so the link still runs and the budget cap still applies.
    $turnsFlagKnown = $false
    $exeProbe = Get-Command $exe -ErrorAction SilentlyContinue
    if ($null -ne $exeProbe) {
      try {
        $probeArgs = @()
        if ($cliPrefix.Count -gt 0) { $probeArgs += $cliPrefix }
        $probeArgs += '--help'
        foreach ($h in @(& $exeProbe.Source @probeArgs 2>&1 | ForEach-Object { [string]$_ })) {
          if ($h -match '--max-turns') { $turnsFlagKnown = $true; break }
        }
      } catch {
        $turnsFlagKnown = $false
      }
    }
    if ($turnsFlagKnown) {
      $cmdArgs += @('--max-turns', [string]$MaxTurns)
    } else {
      Say ("WARN reason=max_turns_flag_unsupported flag=--max-turns requested=" + $MaxTurns + " action=dropped hint=the_budget_cap_still_applies")
    }
  }
  $cmdArgs += @('-p', $promptText)
} else {
  $exe = 'codex'
  $cmdArgs = @('exec', '--json', '--sandbox', $Sandbox, '-a', $Approval)
  if (-not [string]::IsNullOrWhiteSpace($Model)) { $cmdArgs += @('--model', $Model) }
  $cmdArgs += $promptText
}

# The printed command MIRRORS the executed one: the real argument list is copied
# and only the prompt itself is replaced by a file reference, because a prompt can
# be tens of kilobytes and a log line that long is unreadable and unquotable.
# The order comes from the real list on purpose: a printed command that does not
# match the command that runs is worse than no log at all, and in B10 the wrong
# order in this very line is what hid the bug for hours.
$display = @()
if ($cmdArgs.Count -gt 1) { $display = $cmdArgs[0..($cmdArgs.Count - 2)] }
$display += '<prompt from file>'

Say ("SPAWN_RUNTIME runtime=" + $Runtime)
Say ("SPAWN_COMMAND " + $exe + ' ' + ($display -join ' '))
Say ("SPAWN_PROMPT_FILE file=" + $promptPath + " chars=" + $promptText.Length)
Say ("SPAWN_WORKSPACE dir=" + $WorkspaceDir)
Say ("SPAWN_SESSION_ID id=" + $requestedSessionId + " source=" + $sessionIdSource)
if ($isClaudeCli) {
  # The rules are printed as well as written: the log of a run says exactly which
  # permissions the link had, and a dry run shows them without touching the disk.
  Say ("SPAWN_SETTINGS_JSON " + $headlessSettings)
}
if ($EphemeralWorkspace) {
  Say ("SPAWN_EPHEMERAL_WORKSPACE=true key=" + (Get-ClaudeProjectKey $WorkspaceDir))
}

if (-not $Execute) {
  Say 'SPAWN_EXECUTE=false (add -Execute to run the command above)'
  exit 0
}

# --- 2b. permission settings file ----------------------------------------------
# The file has to exist before the runtime starts: a --settings path that is not
# there is a hard error in the CLI, and a chain that starts with a missing
# permission layer dies on its very first command.
if ($isClaudeCli) {
  try {
    $settingsDir = Split-Path -Parent $settingsFile
    if (-not (Test-Path -LiteralPath $settingsDir -PathType Container)) {
      New-Item -ItemType Directory -Path $settingsDir -Force | Out-Null
    }
    [IO.File]::WriteAllText($settingsFile, $headlessSettings, [Text.UTF8Encoding]::new($false))
    Say ("SPAWN_SETTINGS_FILE path=" + $settingsFile + " bytes=" + (Get-Item -LiteralPath $settingsFile).Length)
  } catch {
    Close-Attempt 'failed'
    Say ("FAIL reason=settings_write_failed path=" + $settingsFile + " error=" + $_.Exception.Message)
    exit 3
  }
}

# --- 3. hand the lock over BEFORE the child starts -----------------------------
# Only claude-code can do this: its session id is known up front, so the lock can
# name the new owner before the new owner exists. A lock that still names the
# previous link while the new link is already running makes renew meaningless and
# lets a second chain slip in.
$preAdopted = $false
if ($AdoptLock) {
  $lockScript = Join-Path $PSScriptRoot 'relay-lock.ps1'
  if (-not (Test-Path -LiteralPath $lockScript -PathType Leaf)) {
    Close-Attempt 'failed'
    Say ("FAIL reason=lock_script_missing path=" + $lockScript)
    exit 2
  }
  # The hand-over is a one-time permit, the same one the mcode flow uses: the
  # driver takes a permit as the current holder and hands it over together with
  # its nonce, so a second driver cannot take the lock away from the chain.
  $permitNonce = ''
  $permitOut = @(& (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $lockScript -Action prespawn -Stage 0 | ForEach-Object { [string]$_ })
  $permitExit = $LASTEXITCODE
  foreach ($permitLine in $permitOut) {
    if ($permitLine -match 'SPAWN_PERMIT ok nonce=(\w+)') { $permitNonce = $matches[1] }
  }
  if ($permitExit -ne 0) {
    Close-Attempt 'failed'
    Say ("FAIL reason=lock_prespawn_failed exit=" + $permitExit)
    foreach ($permitLine in $permitOut) { Say ("SPAWN_OUTPUT " + $permitLine) }
    exit 3
  }
  if ($permitNonce -eq '') {
    Close-Attempt 'failed'
    Say 'FAIL reason=permit_nonce_missing'
    foreach ($permitLine in $permitOut) { Say ("SPAWN_OUTPUT " + $permitLine) }
    exit 3
  }
  if ($isClaudeCli -and $requestedSessionId -ne '') {
    & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $lockScript -Action adopt -SessionId $requestedSessionId -Nonce $permitNonce
    $lockExit = $LASTEXITCODE
    if ($lockExit -ne 0) {
      Close-Attempt 'failed'
      Say ("FAIL reason=lock_adopt_failed exit=" + $lockExit + " session_id=" + $requestedSessionId)
      exit 3
    }
    Say ("SPAWN_LOCK_PRE_ADOPTED session_id=" + $requestedSessionId + " nonce=" + $permitNonce)
    $preAdopted = $true
  }
}

function Release-PreAdoptedLock {
  if (-not $preAdopted) { return }
  $lockScript = Join-Path $PSScriptRoot 'relay-lock.ps1'
  if (-not (Test-Path -LiteralPath $lockScript -PathType Leaf)) { return }
  & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $lockScript -Action release -SessionId $requestedSessionId | Out-Null
  if ($LASTEXITCODE -eq 0) {
    Say ("SPAWN_LOCK_RELEASED session_id=" + $requestedSessionId + " reason=link_failed")
  }
}

# --- 3b. ephemeral workspace: keep the project registry clean --------------------
# A link that runs in a throwaway fixture leaves a project behind in the
# registry of the client, and a whole test batch leaves a dozen of them. The
# driver can undo that for its own child: it remembers the registry before the
# child starts and moves away exactly the entry the child created. The entry is
# moved, not deleted: the transcript stays on disk as evidence, next to the
# registry but outside it, so the client does not show it as a project.
$ephemeralRegistries = @()
$ephemeralSnapshot = @{}
if ($EphemeralWorkspace) {
  $ephemeralRegistries = @(Get-ProjectRegistryCandidates)
  $ephemeralKey = Get-ClaudeProjectKey $WorkspaceDir
  foreach ($reg in $ephemeralRegistries) {
    if (-not (Test-Path -LiteralPath $reg -PathType Container)) { continue }
    $names = @(Get-ChildItem -LiteralPath $reg -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    $ephemeralSnapshot[$reg] = $names
    Say ("SPAWN_EPHEMERAL_SNAPSHOT registry=" + $reg + " entries=" + $names.Count + " key=" + $ephemeralKey)
  }
}
function Clear-EphemeralProject {
  if (-not $EphemeralWorkspace) { return }
  $key = Get-ClaudeProjectKey $WorkspaceDir
  foreach ($reg in $ephemeralRegistries) {
    if (-not (Test-Path -LiteralPath $reg -PathType Container)) { continue }
    $target = Join-Path $reg $key
    if (-not (Test-Path -LiteralPath $target -PathType Container)) { continue }
    $before = @()
    if ($ephemeralSnapshot.ContainsKey($reg)) { $before = @($ephemeralSnapshot[$reg]) }
    if ($before -contains $key) {
      Say ("SPAWN_EPHEMERAL_PROJECT_KEPT registry=" + $reg + " key=" + $key + " reason=pre_existing")
      continue
    }
    try {
      # The stash sits next to the registry, not in the workspace: the registry
      # and the workspace are often on different volumes, and a move across
      # volumes is not a move.
      $stashDir = Join-Path (Split-Path -Parent $reg) '_relay-ephemeral'
      $stash = Join-Path $stashDir ($key + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
      if (-not (Test-Path -LiteralPath $stashDir -PathType Container)) { New-Item -ItemType Directory -Path $stashDir -Force | Out-Null }
      Move-Item -LiteralPath $target -Destination $stash -Force
      Say ("SPAWN_EPHEMERAL_PROJECT_CLEANED registry=" + $reg + " key=" + $key + " moved_to=" + $stash)
    } catch {
      Say ("WARN reason=ephemeral_project_not_cleaned registry=" + $reg + " key=" + $key + " error=" + $_.Exception.Message)
    }
  }
}

# A line into the evidence file, appended as UTF-8 without BOM and with LF.
# The number of bytes written is returned: the size of the file is the offset
# the quota of the next attempt is read from.
function Append-EvidenceLine49([string]$Line) {
  try {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($Line + "`n")
    $stream = [System.IO.File]::Open($inflightOutputFile, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
    try { $stream.Write($bytes, 0, $bytes.Length); $stream.Flush() } finally { $stream.Dispose() }
    return $bytes.Length
  } catch {
    Say ("WARN reason=evidence_append_failed error=" + $_.Exception.Message)
    return 0
  }
}

# The text of the evidence file from a byte offset on. The quota of one
# attempt is judged on its own bytes: the text of an earlier attempt stays
# on disk, and a run that recovered must not be judged by the quota of the
# attempt before it.
function Get-EvidenceTextFrom49([long]$Offset) {
  try {
    if (-not (Test-Path -LiteralPath $inflightOutputFile -PathType Leaf)) { return '' }
    $bytes = [IO.File]::ReadAllBytes($inflightOutputFile)
    if ($Offset -le 0) { return [Text.UTF8Encoding]::new($false).GetString($bytes) }
    if ($Offset -ge $bytes.Length) { return '' }
    return [Text.UTF8Encoding]::new($false).GetString($bytes, [int]$Offset, ($bytes.Length - [int]$Offset))
  } catch {
    return ''
  }
}

# --- 4. run ---------------------------------------------------------------------
$exeCmd = Get-Command $exe -ErrorAction SilentlyContinue
if (-not $exeCmd) {
  Release-PreAdoptedLock
  Close-Attempt 'failed'
  Say ("FAIL reason=runtime_cli_missing exe=" + $exe)
  exit 3
}
$outLines = @()
# The runtime must run INSIDE the chain workspace: a headless CLI takes its
# working directory from the process, and --add-dir only widens the permission
# scope. A link that starts in the wrong directory reads the wrong repo, writes
# the wrong files and still reports a clean run.
$prevCwd = (Get-Location).Path
# The evidence file exists BEFORE the child starts and is written while the child
# runs (B43). A link that hangs leaves a file with a header and no end marker,
# which is the only way to tell "never started" from "still running".
$outWriter = $null
try {
  if (-not (Test-Path -LiteralPath $outDir -PathType Container)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
  }
  $outWriter = [System.IO.StreamWriter]::new($inflightOutputFile, $false, [Text.UTF8Encoding]::new($false))
  $outWriter.AutoFlush = $true
  $outWriter.WriteLine('SPAWN_INFLIGHT attempt=' + $inflightAttemptId + ' stage=' + $resolvedStage + ' sid=' + $requestedSessionId + ' runtime=' + $Runtime + ' started_at=' + (Get-Date).ToString('o'))
  $outWriter.WriteLine('SPAWN_COMMAND ' + $exe + ' ' + ($display -join ' '))
  # The writer is closed here: from now on the evidence file is written with a
  # raw byte copy of what the child wrote, and two writers on one file would
  # overwrite each other.
  $outWriter.Flush()
  $outWriter.Close()
  $outWriter = $null
} catch {
  $outWriter = $null
  Say ("WARN reason=output_stream_not_opened error=" + $_.Exception.Message)
}
# --- the run: the child owns the end of the run (B49) ----------------------------
# The old driver read the child through a pipe and took the end of the pipe as
# the end of the work. A runtime that forks a worker and keeps the pipe open
# (the cc-haha sidecar does) never ends that way: the driver waits for an EOF
# that never comes. The driver owns the child process now, so the run ends when
# the child ends, and the bytes the child already wrote are collected after it.
#
# The run is a LOOP and not a straight line: a five hour quota block is worth
# waiting out (R6), and a retry is a second execution of the SAME child
# command. There is one run block, not two copies of it.
$tmpOut49 = $inflightOutputFile + '.stdout.tmp'
$tmpErr49 = $inflightOutputFile + '.stderr.tmp'
$startArgs49 = Format-CommandLine49 $cmdArgs
$quotaAttemptNo = 0
$quotaRetryIndex = 0
$quotaClass49 = 'none'
$runExit = -1
$endReason49 = 'process_exit'
$turnSignal49 = ''
$childExited49 = $false
$outText = ''
# The number of bytes the evidence file holds. It is the size the heartbeat
# reports, and the offset the quota of an attempt is read from.
$bytesInFile49 = 0
try {
  if (Test-Path -LiteralPath $inflightOutputFile -PathType Leaf) {
    $bytesInFile49 = (Get-Item -LiteralPath $inflightOutputFile).Length
  }
} catch {
  $bytesInFile49 = 0
}
while ($true) {
  $quotaAttemptNo++
  $childProc = $null
  $runExit = -1
  $endReason49 = 'process_exit'
  $turnSignal49 = ''
  $childExited49 = $false
  $lastData49 = Get-Date
  $outOffset49 = 0L
  $errOffset49 = 0L
  $runStarted49 = Get-Date
  $lastHeartbeat49 = $runStarted49
  # Every attempt starts from empty temporary files: the second attempt of a
  # five hour block must not read the bytes of the first one.
  foreach ($tmpFile49 in @($tmpOut49, $tmpErr49)) {
    try { if (Test-Path -LiteralPath $tmpFile49) { Remove-Item -LiteralPath $tmpFile49 -Force } } catch { }
  }
  $attemptStart49 = $bytesInFile49
  try {
    Set-Location -LiteralPath $WorkspaceDir
    $childProc = Start-Process -FilePath $exeCmd.Source -ArgumentList @($startArgs49) -NoNewWindow -PassThru `
        -RedirectStandardOutput $tmpOut49 -RedirectStandardError $tmpErr49 -WorkingDirectory $WorkspaceDir
    Say ("SPAWN_CHILD_STARTED pid=" + $childProc.Id + " exe=" + $exeCmd.Source + " args=" + $startArgs49)
    # The pids go into the attempt RIGHT NOW (B49): the gate needs them to tell a
    # dead attempt from a quiet one.
    Record-AttemptChildPid ([int]$childProc.Id)
    $dest49 = $null
    try {
      $dest49 = [System.IO.File]::Open($inflightOutputFile, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
      while ($true) {
        $newOut49 = Copy-AppendedBytes49 $tmpOut49 $outOffset49 $dest49
        $newErr49 = Copy-AppendedBytes49 $tmpErr49 $errOffset49 $dest49
        $deltaOut49 = $newOut49 - $outOffset49
        $deltaErr49 = $newErr49 - $errOffset49
        if ($deltaOut49 -ne 0 -or $deltaErr49 -ne 0) {
          $outOffset49 = $newOut49
          $errOffset49 = $newErr49
          $bytesInFile49 += $deltaOut49 + $deltaErr49
          $lastData49 = Get-Date
        }
        # The heartbeat (R2). A runtime that holds its output back until the
        # end leaves the evidence file untouched, and a file that does not
        # grow cannot tell a live link from a stuck one. The line goes into
        # the same file as the output of the child and is flushed at once.
        if ($HeartbeatSec -gt 0) {
          $nowHb49 = Get-Date
          if (($nowHb49 - $lastHeartbeat49).TotalSeconds -ge $HeartbeatSec) {
            $hbLine49 = 'SPAWN_HEARTBEAT attempt=' + $inflightAttemptId + ' stage=' + $resolvedStage + ' sid=' + $requestedSessionId + ' elapsed_s=' + [int](($nowHb49 - $runStarted49).TotalSeconds) + ' bytes=' + $bytesInFile49
            $hbBytes49 = [Text.UTF8Encoding]::new($false).GetBytes($hbLine49 + "`n")
            try {
              $dest49.Write($hbBytes49, 0, $hbBytes49.Length)
              $dest49.Flush()
              $bytesInFile49 += $hbBytes49.Length
            } catch { }
            Say $hbLine49
            $lastHeartbeat49 = $nowHb49
          }
        }
        if (-not $childExited49) {
          try { $childExited49 = $childProc.HasExited } catch { $childExited49 = $false }
        }
        # The runtime may finish its turn and stay alive: the cc-haha sidecar
        # waits for the next link to be started. The runtime says when its turn
        # is over (B49), and that is the signal the driver waits for.
        if ($turnSignal49 -eq '') {
          $sigOut49 = Find-TurnSignal49 $tmpOut49
          if ($sigOut49 -eq '') { $sigOut49 = Find-TurnSignal49 $tmpErr49 }
          if ($sigOut49 -ne '') { $turnSignal49 = $sigOut49 }
        }
        if ($turnSignal49 -ne '') { $endReason49 = 'runtime_turn_signal'; break }
        if ($childExited49) {
          # The child is gone and the bytes it wrote are already in the file. A
          # short quiet grace collects the last of them without waiting for an
          # EOF that a grandchild may still hold.
          $idle49 = ((Get-Date) - $lastData49).TotalSeconds
          if ($idle49 -ge 3) { break }
        }
        Start-Sleep -Milliseconds 100
      }
    } finally {
      if ($null -ne $dest49) { try { $dest49.Dispose() } catch { } }
    }
    # The child may still be alive after its turn is over. It gets a moment to
    # leave on its own; then the chain goes on without it, because the turn is
    # done and the runtime is only lingering.
    if (-not $childExited49) {
      try { [void]$childProc.WaitForExit(3000) } catch { }
      try { $childExited49 = $childProc.HasExited } catch { $childExited49 = $false }
    }
    if ($childExited49) {
      try { $runExit = $childProc.ExitCode } catch { $runExit = -1 }
    } else {
      $runExit = 0
      Say ("WARN reason=runtime_still_alive_after_the_turn pid=" + $childProc.Id + " action=the_turn_is_done_the_chain_goes_on")
    }
  } catch {
    if ($null -ne $outWriter) { try { $outWriter.WriteLine('SPAWN_ERROR ' + $_.Exception.Message) } catch { } }
    Release-PreAdoptedLock
    Close-Attempt 'failed'
    Clear-EphemeralProject
    Say ("FAIL reason=runtime_run_threw exe=" + $exe + " error=" + $_.Exception.Message)
    exit 3
  } finally {
    Set-Location -LiteralPath $prevCwd
  }
  # The end marker goes into the evidence file as well: it is what tells the gate
  # that the attempt is over.
  try {
    $endLine49 = 'SPAWN_EXIT code=' + $runExit + ' ended_at=' + (Get-Date).ToString('o') + ' reason=' + $endReason49 + ' turn_signal=' + $turnSignal49
    $endBytes49 = [Text.UTF8Encoding]::new($false).GetBytes($endLine49 + "`n")
    $endStream49 = [System.IO.File]::Open($inflightOutputFile, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
    try { $endStream49.Write($endBytes49, 0, $endBytes49.Length); $endStream49.Flush() } finally { $endStream49.Dispose() }
    $bytesInFile49 += $endBytes49.Length
  } catch {
    Say ("WARN reason=end_marker_not_written error=" + $_.Exception.Message)
  }
  Say ("SPAWN_RUN_ENDED exit=" + $runExit + " reason=" + $endReason49 + " turn_signal=" + $turnSignal49)
  $outText = ''
  try {
    if (Test-Path -LiteralPath $inflightOutputFile -PathType Leaf) {
      $outText = [IO.File]::ReadAllText($inflightOutputFile, [Text.UTF8Encoding]::new($false))
    }
  } catch {
    $outText = ''
  }
  $outLines = @($outText -split "`r?`n")
  # The quota of the provider (R6). A five hour block is waited out, a daily
  # or a weekly quota is not: it needs a human.
  $quotaClass49 = Get-QuotaClass49 (Get-EvidenceTextFrom49 $attemptStart49)
  if (($quotaClass49 -eq 'block_5h') -and ($quotaRetryIndex -lt $MaxQuotaRetries)) {
    $waitSec49 = Get-QuotaWaitSeconds $quotaRetryIndex
    $quotaRetryIndex++
    $quotaLine49 = 'SPAWN_QUOTA class=block_5h action=backoff attempt=' + $quotaAttemptNo + ' wait_s=' + $waitSec49
    Say $quotaLine49
    $bytesInFile49 += (Append-EvidenceLine49 $quotaLine49)
    Start-Sleep -Seconds $waitSec49
    continue
  }
  break
}
Clear-EphemeralProject

# The raw runtime output is on disk already: it was streamed into the evidence
# file while the child ran. Without it a link that did nothing is
# indistinguishable from a link that worked, because the driver only reports
# the exit code of the runtime.
$outFile = $inflightOutputFile
try {
  if (Test-Path -LiteralPath $outFile -PathType Leaf) {
    Say ("SPAWN_OUTPUT_FILE path=" + $outFile + " bytes=" + (Get-Item -LiteralPath $outFile).Length)
  } else {
    Say ("WARN reason=output_not_written path=" + $outFile)
  }
} catch {
  Say ("WARN reason=output_not_written error=" + $_.Exception.Message)
}

# The quota of the provider (R6). A daily or a weekly quota is never waited
# out: it needs a human, and a chain that keeps trying burns the key. A five
# hour block was already waited out by the retries of the run.
if ($quotaClass49 -eq 'period' -or $quotaClass49 -eq 'unknown') {
  $quotaNote49 = 'SPAWN_QUOTA class=' + $quotaClass49 + ' action=human_required attempt=' + $quotaAttemptNo
  Say $quotaNote49
  Append-EvidenceLine49 $quotaNote49
  Release-PreAdoptedLock
  Close-Attempt 'failed'
  Say ("FAIL reason=quota_exhausted class=" + $quotaClass49 + " hint=a_daily_or_weekly_quota_needs_a_human_decision")
  exit 3
}
if ($quotaClass49 -eq 'block_5h') {
  Release-PreAdoptedLock
  Close-Attempt 'failed'
  Say ("FAIL reason=quota_exhausted class=block_5h retries=" + $quotaRetryIndex)
  exit 3
}

if ($runExit -ne 0) {
  Release-PreAdoptedLock
  Close-Attempt 'failed'
  Say ("FAIL reason=runtime_run_failed exe=" + $exe + " exit=" + $runExit)
  foreach ($l in ($outLines | Select-Object -Last 20)) { Say ("SPAWN_OUTPUT " + $l) }
  exit 3
}

# --- 5. extract the session id --------------------------------------------------
$sessionId = ''
if ($isClaudeCli) {
  $m = [regex]::Match($outText, '"session_id"\s*:\s*"([^"]+)"')
  if ($m.Success) { $sessionId = $m.Groups[1].Value }
  if ($sessionId -eq '') { $sessionId = $requestedSessionId }
} else {
  $m = [regex]::Match($outText, '"thread_id"\s*:\s*"([^"]+)"')
  if ($m.Success) { $sessionId = $m.Groups[1].Value }
}
if ($sessionId -eq '') {
  Close-Attempt 'failed'
  Say ("FAIL reason=session_id_not_found runtime=" + $Runtime)
  foreach ($l in ($outLines | Select-Object -Last 20)) { Say ("SPAWN_OUTPUT " + $l) }
  exit 4
}

# --- 6. hand the lock over (only when it was not done up front) -----------------
if ($AdoptLock -and -not $preAdopted) {
  $lockScript = Join-Path $PSScriptRoot 'relay-lock.ps1'
  if (-not (Test-Path -LiteralPath $lockScript -PathType Leaf)) {
    Close-Attempt 'failed'
    Say ("FAIL reason=lock_script_missing path=" + $lockScript)
    exit 2
  }
  & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $lockScript -Action adopt -SessionId $sessionId -Nonce $permitNonce
  $lockExit = $LASTEXITCODE
  if ($lockExit -ne 0) {
    Close-Attempt 'failed'
    Say ("FAIL reason=lock_adopt_failed exit=" + $lockExit + " session_id=" + $sessionId)
    exit 3
  }
  Say ("SPAWN_LOCK_ADOPTED session_id=" + $sessionId)
} elseif ($preAdopted) {
  Say ("SPAWN_LOCK_ADOPTED session_id=" + $sessionId + " mode=pre")
}

Close-Attempt 'finished'
Say ("RELAY_SPAWN_OK runtime=" + $Runtime + " session_id=" + $sessionId)
exit 0
