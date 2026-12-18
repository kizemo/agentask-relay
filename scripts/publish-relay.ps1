<#
.SYNOPSIS
  One-shot release tool for the agentask-relay kit: enforce device/template identity and sync tool/ to every installed skill copy.
.DESCRIPTION
  Why this exists
    Project rule 2 says: editing tool/ only takes effect after the four parts (SKILL.md, scripts/, templates/,
    references/) are synced back to the global skill directory. Rule 3 says device/*.ps1 must be byte-identical
    to the same-named tool/templates/*.ps1. Doing both by hand is error-prone, so this script does it in one
    call and prints a per-file hash ledger as evidence.

  Source of truth
    tool/templates/   is authoritative for the device copies; publish mirrors templates -> device/.
    tool/             is authoritative for every installed skill; publish mirrors tool/ -> <skill root>/.
    The installed skills are distribution targets, never inputs. Use 'pull' only to rescue edits made directly there.
    examples/practilog/** is an evidence snapshot (rule 8): drift there is reported as SNAPSHOT_DRIFT, never fixed
    and never a failure.

  Two clients, one kit (B36, 2026-11-28)
    A real machine can hold the same skill twice: the desktop profile root (found by the probe below) and a
    Claude Code user-level skill directory beside it. Publishing only the first root left the second client on
    the pre-fix kit while every gate stayed green, because a single-root gate cannot see the copy it never
    opened. The mirror targets are therefore resolved by this script and compared with the exact same per-file
    sha16 rule: drift fails 'verify' (exit 2), 'publish' copies and reads back (exit 4 on mismatch). A mirror
    root that was named explicitly but does not exist fails as mirror_root_missing instead of being skipped.

  Idempotent
    Re-running publish with nothing changed prints SYNC (and mirror_in_sync per mirror) and changes no bytes.

  Exit codes
    0  requested direction completed; all hard invariants hold afterwards
    2  verify found a hard invariant violation (device vs templates, tool vs installed skill or mirror)
    3  no global skill root was found by -SkillRoot, RELAY_PORT_SKILL_ROOT or the probe
    4  a copy or read failed mid-way (partial publish: re-run publish to converge)
.PARAMETER Direction
  verify   report only, change nothing (default)
  publish  mirror tool/templates -> device, then tool -> global skill, then tool -> every mirror root
  pull     mirror global skill -> tool (rescue path), then templates -> device; mirror roots are never touched
.PARAMETER SkillRoot
  Absolute path of the installed global skill. Resolution order (finding F4 of
  tool\references\portability-audit-2026-11-25.md, fixed 2026-11-25): this parameter >
  $env:RELAY_PORT_SKILL_ROOT > probe. The probe walks $env:MAVIS_DATA_DIR /
  $env:MINIMAX_DATA_DIR, $HOME and %USERPROFILE% (each also with .minimax\.minimax and
  minimax\.minimax appended), then every filesystem drive at
  <drive>\Users\<user leaf>\.minimax\.minimax -- the active desktop profile is NOT
  guaranteed to sit under %USERPROFILE%'s drive. That is the drive scan for the same
  relative profile path. Prints 'skill_root=<path> via=<source>'.
  If several roots hold a copy it picks the most recently active profile, warns
  skill_root_ambiguous, and lists the candidates; pin it with this parameter or the
  environment variable when the heuristic would pick the wrong one.
.PARAMETER MirrorRoot
  One or more absolute paths of additional installed skill copies (second client).
  Resolution order: this parameter > $env:RELAY_PORT_MIRROR_ROOTS (semicolon separated) >
  probe. The probe looks for agentask-relay under the skills directory of the Claude Code
  config root ($env:CLAUDE_CONFIG_DIR when set) and under .claude\skills of $HOME /
  %USERPROFILE%. Prints 'mirror_root=<path> via=<source>' and 'mirror_count=N'. A root
  that names the primary root is skipped, a relative root or a missing one is a failure
  (mirror_root_not_absolute / mirror_root_missing). When the primary root is pinned by
  parameter or environment the mirror probe is skipped on purpose
  (mirror_probe_skipped reason=primary_pinned) so an isolated run cannot write a real
  client directory; pass -MirrorRoot explicitly to sync one anyway.
.PARAMETER NoMirror
  Skip mirror resolution entirely ('mirror_skipped reason=no_mirror_switch'). Use it when
  only the primary root should be checked.
.PARAMETER Strict
  With verify, also fail on SNAPSHOT_DRIFT. Off by default: the examples snapshot is allowed to lag.
.EXAMPLE
  pwsh -NoProfile -File scripts\publish-relay.ps1
.EXAMPLE
  pwsh -NoProfile -File scripts\publish-relay.ps1 -Direction publish
.EXAMPLE
  pwsh -NoProfile -File scripts\publish-relay.ps1 -Direction publish -MirrorRoot <path> -NoMirror
.NOTES
  Pure ASCII, no BOM, LF. Run scripts\refresh-manifest.ps1 after publishing.
#>
[CmdletBinding()]
param(
  [ValidateSet('verify', 'publish', 'pull')]
  [string]$Direction = 'verify',
  [string]$SkillRoot = '',
  [string[]]$MirrorRoot = @(),
  [switch]$NoMirror,
  [switch]$Strict
)

$ErrorActionPreference = 'Stop'

function Stamp([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return 'MISSING' }
  $h = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
  return ($h.Substring(0, 16) + ':' + (Get-Item -LiteralPath $Path).Length)
}

function Say([string]$Level, [string]$Text) { Write-Output ('[' + $Level + '] ' + $Text) }

$repoRoot = (Get-Item -LiteralPath (Split-Path -Parent $PSCommandPath)).Parent.FullName
$toolDir = Join-Path $repoRoot 'tool'
$deviceDir = Join-Path $repoRoot 'device'
$templateDir = Join-Path $toolDir 'templates'
$scriptDir = Join-Path $toolDir 'scripts'
$refDir = Join-Path $toolDir 'references'
$exampleRelayDir = Join-Path $repoRoot 'examples\practilog\docs\relay'

if (-not (Test-Path -LiteralPath $toolDir -PathType Container)) {
  Say 'FAIL' ('tool_dir_missing ' + $toolDir)
  exit 4
}

# --- resolve the global skill root ---------------------------------------------
# Finding F4 of tool\references\portability-audit-2026-11-25.md, fixed on 2026-11-25
# by human ruling. The desktop runtime data dir is NOT guaranteed to sit under
# %USERPROFILE%: a redirected profile keeps it on another volume (this very machine
# has %USERPROFILE% on C: and the active profile on E:). The old probe walked only
# $HOME / %USERPROFILE%, so it printed skill_root_not_found and exit 3 even though
# the skill was installed -- a false alarm that pushed every caller to pass
# -SkillRoot by hand. The probe now names every data root it can derive, adds a
# drive scan for the same relative profile path, and when several roots hold a
# copy it prefers the profile the desktop is actively writing to (new session dirs
# land in <profile>\v2\sessions, so that directory's timestamp tracks activity).
# Explicit -SkillRoot or RELAY_PORT_SKILL_ROOT still wins, so the behaviour stays
# overridable on a machine where the heuristic would pick the wrong copy.
function Get-RelaySkillCandidate {
  $found = New-Object System.Collections.Generic.List[object]
  $seen = @{}
  $roots = New-Object System.Collections.Generic.List[string]
  foreach ($v in @($env:MAVIS_DATA_DIR, $env:MINIMAX_DATA_DIR)) {
    if (-not [string]::IsNullOrWhiteSpace($v)) { $roots.Add($v) }
  }
  foreach ($v in @($HOME, $env:USERPROFILE)) {
    if ([string]::IsNullOrWhiteSpace($v)) { continue }
    $roots.Add($v)
    $roots.Add((Join-Path $v '.minimax\.minimax'))
    $roots.Add((Join-Path $v 'minimax\.minimax'))
  }
  $leaf = ''
  if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) { $leaf = Split-Path -Leaf $env:USERPROFILE }
  elseif (-not [string]::IsNullOrWhiteSpace($HOME)) { $leaf = Split-Path -Leaf $HOME }
  if (-not [string]::IsNullOrWhiteSpace($leaf)) {
    foreach ($d in @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
      $rt = [string]$d.Root
      if ($rt -notmatch '^[A-Za-z]:\\$') { continue }
      foreach ($sub in @('.minimax\.minimax', 'minimax\.minimax')) {
        $roots.Add((Join-Path $rt ('Users\' + $leaf + '\' + $sub)))
      }
    }
  }
  foreach ($root in $roots) {
    if ([string]::IsNullOrWhiteSpace($root)) { continue }
    $key = $root.ToLowerInvariant()
    if ($seen.ContainsKey($key)) { continue }
    $seen[$key] = $true
    $cand = Join-Path $root 'skills\agentask-relay'
    if (-not (Test-Path -LiteralPath $cand -PathType Container)) { continue }
    $activity = (Get-Item -LiteralPath $cand).LastWriteTime
    $live = Join-Path $root 'v2\sessions'
    if (Test-Path -LiteralPath $live -PathType Container) { $activity = (Get-Item -LiteralPath $live).LastWriteTime }
    $found.Add([pscustomobject]@{ Root = $cand; Profile = $root; Activity = $activity })
  }
  return $found
}

$resolvedRoot = ''
$rootSource = ''
if (-not [string]::IsNullOrWhiteSpace($SkillRoot)) { $resolvedRoot = $SkillRoot; $rootSource = 'parameter' }
elseif (-not [string]::IsNullOrWhiteSpace($env:RELAY_PORT_SKILL_ROOT)) { $resolvedRoot = $env:RELAY_PORT_SKILL_ROOT; $rootSource = 'env' }
else {
  $cands = @(Get-RelaySkillCandidate)
  if ($cands.Count -eq 1) {
    $resolvedRoot = $cands[0].Root; $rootSource = 'probe'
  } elseif ($cands.Count -gt 1) {
    $rank = @($cands | Sort-Object -Property Activity -Descending)
    $resolvedRoot = $rank[0].Root; $rootSource = 'probe-multi'
    Say 'INFO' ('skill_root_candidates=' + $cands.Count + ' chosen_by=profile_activity order=' + (($rank | ForEach-Object { $_.Profile }) -join '|'))
    Say 'WARN' 'skill_root_ambiguous pass -SkillRoot or set RELAY_PORT_SKILL_ROOT to pin it'
  }
}
if ([string]::IsNullOrWhiteSpace($resolvedRoot)) {
  Say 'FAIL' 'skill_root_not_found hint=pass_-SkillRoot_or_set_RELAY_PORT_SKILL_ROOT_or_MAVIS_DATA_DIR(probe_walked_userprofile_home_and_every_drive)'
  exit 3
}
Say 'INFO' ('skill_root=' + $resolvedRoot + ' via=' + $rootSource)

$fail = 0
$warn = 0

# --- resolve the mirror skill roots (second client) ----------------------------
# B36 (2026-11-28): the kit ships to more than one client on a real machine. The
# desktop root above is one target; a Claude Code install keeps its user-level
# skills under the config root's skills directory. Publishing only the first root
# left that second client on the pre-fix kit while every gate stayed green -- a
# gate that never opens a copy cannot report on it. Mirrors are resolved here and
# then judged by the same per-file rule as the primary root.
function Get-RelayMirrorCandidate {
  $found = New-Object System.Collections.Generic.List[string]
  $seen = @{}
  $dirs = New-Object System.Collections.Generic.List[string]
  if (-not [string]::IsNullOrWhiteSpace($env:CLAUDE_CONFIG_DIR)) {
    $dirs.Add((Join-Path $env:CLAUDE_CONFIG_DIR 'skills'))
  }
  foreach ($v in @($HOME, $env:USERPROFILE)) {
    if ([string]::IsNullOrWhiteSpace($v)) { continue }
    $dirs.Add((Join-Path $v '.claude\skills'))
  }
  foreach ($d in $dirs) {
    $cand = Join-Path $d 'agentask-relay'
    $key = $cand.ToLowerInvariant()
    if ($seen.ContainsKey($key)) { continue }
    $seen[$key] = $true
    if (Test-Path -LiteralPath $cand -PathType Container) { $found.Add((Get-Item -LiteralPath $cand).FullName) }
  }
  return $found
}

$mirrorRoots = New-Object System.Collections.Generic.List[string]
$mirrorSeen = @{}
if ($NoMirror) {
  Say 'INFO' 'mirror_skipped reason=no_mirror_switch'
  Say 'INFO' 'mirror_count=0'
} elseif ($Direction -eq 'pull') {
  Say 'INFO' 'mirror_skipped reason=pull_is_a_rescue_path'
  Say 'INFO' 'mirror_count=0'
} else {
  # A rescue pull must have exactly one source, and an isolated run (selftest pins the
  # primary root on purpose) must never write a real client directory by probing.
  $candMirrors = New-Object System.Collections.Generic.List[string]
  $mirrorSource = ''
  if (@($MirrorRoot).Count -gt 0) {
    $mirrorSource = 'parameter'
    foreach ($m in @($MirrorRoot)) { $candMirrors.Add($m) }
  } elseif (-not [string]::IsNullOrWhiteSpace($env:RELAY_PORT_MIRROR_ROOTS)) {
    $mirrorSource = 'env'
    foreach ($m in @($env:RELAY_PORT_MIRROR_ROOTS -split ';')) { $candMirrors.Add($m) }
  } elseif (($rootSource -eq 'parameter') -or ($rootSource -eq 'env')) {
    Say 'INFO' 'mirror_probe_skipped reason=primary_pinned'
  } else {
    $mirrorSource = 'probe'
    foreach ($m in @(Get-RelayMirrorCandidate)) { $candMirrors.Add($m) }
  }
  $primaryKey = ([IO.Path]::GetFullPath($resolvedRoot)).TrimEnd('\').ToLowerInvariant()
  foreach ($m in $candMirrors) {
    if ([string]::IsNullOrWhiteSpace($m)) { continue }
    if (-not [IO.Path]::IsPathRooted($m)) {
      Say 'FAIL' ('mirror_root_not_absolute path=' + $m + ' hint=pass_an_absolute_path')
      $fail++
      continue
    }
    $full = ''
    try { $full = [IO.Path]::GetFullPath($m) } catch { Say 'FAIL' ('mirror_root_invalid path=' + $m); $fail++; continue }
    $key = $full.TrimEnd('\').ToLowerInvariant()
    if ($key -eq $primaryKey) {
      Say 'INFO' ('mirror_skip_same_as_primary path=' + $full)
      continue
    }
    if ($mirrorSeen.ContainsKey($key)) { continue }
    $mirrorSeen[$key] = $true
    if (-not (Test-Path -LiteralPath $full -PathType Container)) {
      Say 'FAIL' ('mirror_root_missing path=' + $full + ' hint=create_it_or_drop_the_mirror_parameter')
      $fail++
      continue
    }
    $mirrorRoots.Add($full)
    Say 'INFO' ('mirror_root=' + $full + ' via=' + $mirrorSource)
  }
  Say 'INFO' ('mirror_count=' + $mirrorRoots.Count)
}

# --- hard invariant 1: generated copies == templates ----------------------------
# 1a: the four device scripts must be byte-identical to their templates (AGENTS.md rule 3).
# 1b: protocol\AGENT-RELAY.md is the human-readable mirror of the protocol that the installer
#     actually ships (tool\templates\AGENT-RELAY.md). B3 (2026-11-25) caught the two drifting
#     silently -- one clause lived only in the template -- and the fix was a manual re-sync
#     with nothing to stop a repeat. The mirror is gated like the device copies from now on.
Say 'INFO' 'invariant=templates_vs_copies kind=hard'
$copyPairs = @(
  [pscustomobject]@{ Name = 'start-relay.ps1';  Tpl = (Join-Path $templateDir 'start-relay.ps1');  Dst = (Join-Path $deviceDir 'start-relay.ps1') },
  [pscustomobject]@{ Name = 'relay-lock.ps1';   Tpl = (Join-Path $templateDir 'relay-lock.ps1');   Dst = (Join-Path $deviceDir 'relay-lock.ps1') },
  [pscustomobject]@{ Name = 'relay-ledger.ps1'; Tpl = (Join-Path $templateDir 'relay-ledger.ps1'); Dst = (Join-Path $deviceDir 'relay-ledger.ps1') },
  [pscustomobject]@{ Name = 'relay-spawn.ps1';  Tpl = (Join-Path $templateDir 'relay-spawn.ps1');  Dst = (Join-Path $deviceDir 'relay-spawn.ps1') },
  [pscustomobject]@{ Name = 'relay-watch.ps1';  Tpl = (Join-Path $templateDir 'relay-watch.ps1');  Dst = (Join-Path $deviceDir 'relay-watch.ps1') },
  [pscustomobject]@{ Name = 'relay-notify.ps1'; Tpl = (Join-Path $templateDir 'relay-notify.ps1'); Dst = (Join-Path $deviceDir 'relay-notify.ps1') },
  [pscustomobject]@{ Name = 'AGENT-RELAY.md';   Tpl = (Join-Path $templateDir 'AGENT-RELAY.md');   Dst = (Join-Path $repoRoot 'protocol\AGENT-RELAY.md') }
)
foreach ($cp in $copyPairs) {
  $name = $cp.Name
  $tpl = $cp.Tpl
  $dev = $cp.Dst
  if (-not (Test-Path -LiteralPath $tpl -PathType Leaf)) { Say 'FAIL' ("template_missing file=$name"); $fail++; continue }
  $a = Stamp $tpl
  $b = Stamp $dev
  if ($a -eq $b) { Say 'OK' ("copy_matches_template file=$name stamp=$a") ; continue }
  if ($Direction -eq 'publish' -or $Direction -eq 'pull') {
    Copy-Item -LiteralPath $tpl -Destination $dev -Force
    $c = Stamp $dev
    if ($c -ne $a) { Say 'FAIL' ("copy_sync_failed file=$name before=$b after=$c want=$a"); $fail++ }
    else { Say 'FIX' ("copy_synced_from_template file=$name before=$b after=$c") }
  }
  elseif ($Direction -eq 'verify') {
    Say 'FAIL' ("copy_template_drift file=$name template=$a copy=$b fix=publish-relay.ps1_-Direction_publish")
    $fail++
  }
}

# --- the four parts that must reach every installed skill ----------------------
function Get-FileSet([string]$base) {
  if (-not (Test-Path -LiteralPath $base -PathType Container)) { return @() }
  return @(Get-ChildItem -LiteralPath $base -Recurse -File | ForEach-Object { $_.FullName.Substring($base.Length + 1) })
}

$pairs = New-Object System.Collections.Generic.List[object]
$skillFile = Join-Path $toolDir 'SKILL.md'
if (Test-Path -LiteralPath $skillFile -PathType Leaf) {
  $pairs.Add([pscustomobject]@{ Rel = 'SKILL.md'; Tool = $skillFile; Global = (Join-Path $resolvedRoot 'SKILL.md') })
}
foreach ($sub in @('scripts', 'templates', 'references')) {
  $dir = Join-Path $toolDir $sub
  foreach ($rel in (Get-FileSet $dir)) {
    $pairs.Add([pscustomobject]@{
        Rel    = (Join-Path $sub $rel)
        Tool   = (Join-Path $dir $rel)
        Global = (Join-Path $resolvedRoot (Join-Path $sub $rel))
      })
  }
}
Say 'INFO' ('tracked_files=' + $pairs.Count)
$script:toolPairs = $pairs
$script:toolRel = @($pairs | ForEach-Object { $_.Rel })

# --- hard invariant 2: tool/ == every installed skill copy ---------------------
# One function, called once per root: the primary desktop skill and each mirror are
# judged by the same rule, so a second client cannot lag behind a green primary gate.
function Invoke-SkillSync([string]$Root, [bool]$IsPrimary) {
  $same = 0
  $role = 'mirror'
  if ($IsPrimary) { $role = 'skill' }
  foreach ($p in $script:toolPairs) {
    $dst = Join-Path $Root $p.Rel
    $a = Stamp $p.Tool
    $b = Stamp $dst
    if ($a -eq $b) {
      if ($IsPrimary) { Say 'SYNC' ($p.Rel + ' ' + $a) } else { $same++ }
      continue
    }
    if ($Direction -eq 'verify') {
      $line = $p.Rel + ' tool=' + $a + ' ' + $role + '=' + $b
      if (-not $IsPrimary) { $line = $line + ' root=' + $Root }
      Say 'DRIFT' $line
      $script:fail++
      continue
    }
    if ($Direction -eq 'pull') {
      Copy-Item -LiteralPath $dst -Destination $p.Tool -Force
      $c = Stamp $p.Tool
      if ($c -ne $b) { Say 'FAIL' ('pull_failed file=' + $p.Rel + ' from=' + $Root); $script:fail++ }
      else { Say 'PULL' ($p.Rel + ' ' + $b) }
      continue
    }
    $dstDir = Split-Path -Parent $dst
    if (-not (Test-Path -LiteralPath $dstDir -PathType Container)) { New-Item -ItemType Directory -Path $dstDir -Force | Out-Null }
    Copy-Item -LiteralPath $p.Tool -Destination $dst -Force
    $c = Stamp $dst
    if ($c -ne $a) {
      Say 'FAIL' ('publish_verify_failed file=' + $p.Rel + ' want=' + $a + ' got=' + $c + ' root=' + $Root)
      $script:fail++
    } elseif ($IsPrimary) {
      Say 'PUBLISH' ($p.Rel + ' ' + $a)
    } else {
      Say 'PUBLISH' ($p.Rel + ' ' + $a + ' root=' + $Root)
    }
  }
  if (-not $IsPrimary -and $same -gt 0) { Say 'OK' ('mirror_in_sync root=' + $Root + ' files=' + $same) }
  # files that exist only in the installed skill (leftovers from a deleted tool file)
  foreach ($rel in (Get-FileSet $Root)) {
    if ($rel -eq 'MANIFEST.txt') { continue }
    if ($script:toolRel -notcontains $rel) {
      $msg = 'skill_only_file ' + $rel + ' (not in tool/; remove by hand)'
      if (-not $IsPrimary) { $msg = $msg + ' root=' + $Root }
      Say 'WARN' $msg
      $script:warn++
    }
  }
}

Say 'INFO' 'invariant=tool_vs_skill kind=hard'
Invoke-SkillSync $resolvedRoot $true
foreach ($mr in $mirrorRoots) {
  Say 'INFO' ('invariant=tool_vs_mirror kind=hard root=' + $mr)
  Invoke-SkillSync $mr $false
}

# --- soft: the examples snapshot is allowed to lag ------------------------------
Say 'INFO' 'invariant=examples_snapshot kind=soft'
foreach ($name in @('start-relay.ps1', 'relay-lock.ps1', 'relay-ledger.ps1')) {
  $snap = Join-Path $exampleRelayDir $name
  if (-not (Test-Path -LiteralPath $snap -PathType Leaf)) { Say 'INFO' ("snapshot_absent file=$name"); continue }
  $t = Stamp (Join-Path $templateDir $name)
  $s = Stamp $snap
  if ($t -eq $s) { Say 'OK' ("snapshot_matches_template file=$name stamp=$s") }
  else {
    Say 'WARN' ("SNAPSHOT_DRIFT file=$name template=$t snapshot=$s note=history_snapshot_keep_as_is")
    $warn++
    if ($Strict) { $fail++ }
  }
}

# --- verdict -------------------------------------------------------------------
if ($fail -gt 0) {
  Say 'RESULT' ('DIRECTION=' + $Direction + ' STATUS=FAIL fail=' + $fail + ' warn=' + $warn)
  if ($Direction -eq 'verify') { exit 2 }
  exit 4
}
Say 'RESULT' ('DIRECTION=' + $Direction + ' STATUS=OK fail=0 warn=' + $warn)
if ($Direction -ne 'verify') { Say 'INFO' 'reminder=run_scripts_refresh-manifest.ps1_after_publishing' }
exit 0