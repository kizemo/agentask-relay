# B38 patch runner for tool\templates\start-relay.ps1.
# The spec carries anchors and the NEW text only; the old text is located in the
# file at runtime, so a hand copied character can never break the patch.
# Every anchor must be unique and the region is replaced in one write. If any
# check fails the script aborts BEFORE it writes anything.
$ErrorActionPreference = 'Stop'
$root = 'F:\soft\00selfmade\agentask-relay'
$target = Join-Path $root 'tool\templates\start-relay.ps1'
$specPath = Join-Path $root 'reports\b38-patch-start-relay.spec.txt'

$text = [IO.File]::ReadAllText($target)
$spec = [IO.File]::ReadAllText($specPath)

function Get-Patch([string]$Name) {
  $pattern = '(?s)<<<PATCH:' + $Name + '>>>\r?\nstart_anchor: (.*?)\r?\nend_anchor: (.*?)\r?\n<<<NEW>>>\r?\n(.*?)\r?\n<<<END>>>'
  $m = [regex]::Match($spec, $pattern)
  if (-not $m.Success) { throw "spec section missing: $Name" }
  return @{ Start = $m.Groups[1].Value; End = $m.Groups[2].Value; New = $m.Groups[3].Value }
}

$names = @('gate', 'ledger', 'nexthint', 'hostrule')
foreach ($n in $names) {
  $p = Get-Patch $n
  $startCount = ([regex]::Matches($text, [regex]::Escape($p.Start))).Count
  if ($startCount -ne 1) { throw ("patch {0}: start anchor found {1} times" -f $n, $startCount) }
  $startIdx = $text.IndexOf($p.Start)
  $endIdx = $text.IndexOf($p.End, $startIdx)
  if ($endIdx -lt 0) { throw ("patch {0}: end anchor not found after start" -f $n) }
  $lineEnd = $text.IndexOf("`n", $endIdx)
  if ($lineEnd -lt 0) { throw ("patch {0}: end anchor line has no newline" -f $n) }
  $region = $text.Substring($startIdx, $lineEnd + 1 - $startIdx)
  $text = $text.Remove($startIdx, $region.Length).Insert($startIdx, $p.New + "`n")
  Write-Host ("PATCHED {0} old_len={1} new_len={2}" -f $n, $region.Length, ($p.New + "`n").Length)
}

# --- B38 assertions on the patched text ---------------------------------------
if ($text -notmatch "workspace_dir=' \+ \`$hostProjectValue") { throw 'nextHint does not hand out workspace_dir=' }
if ($text -match "project=' \+ \`$hostProjectValue") { throw 'nextHint still hands out project=' }
if ($text -notmatch "host_project_field = 'workspace_dir'") { throw 'ledger seed lost host_project_field' }
if ($text -notmatch 'host_project_case_differs') { throw 'case guard missing' }
if ($text -notmatch 'host_project_not_ancestor') { throw 'ancestor guard missing' }
if ($text -match 'call session_create with project=') { throw 'hostRule still asks for project=' }
$cr = ([regex]::Matches($text, "`r")).Count
if ($cr -ne 0) { throw ("CR count is {0}" -f $cr) }
$nonascii = ([regex]::Matches($text, '[^\x00-\x7F]')).Count
if ($nonascii -ne 0) { throw ("non ascii count is {0}" -f $nonascii) }

[IO.File]::WriteAllText($target, $text, (New-Object Text.UTF8Encoding($false)))
Write-Host ("WROTE {0} bytes={1} cr={2} nonascii={3}" -f $target, (Get-Item -LiteralPath $target).Length, $cr, $nonascii)
