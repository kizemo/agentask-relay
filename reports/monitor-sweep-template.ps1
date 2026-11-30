# Monitor sweep template (read-only). EDIT the two marked lines each round:
#   $cut = previous round NOW (cutoff for "new artifacts")
#   $dst = new round evidence file name (never reuse an old name)
# Pure ASCII, LF. Evidence: reports\monitor-*-sweep.txt
$ErrorActionPreference='Stop'
$root='F:\soft\00selfmade\filemanager\sigma-file-manager'
$b92="$root\.superpowers\sdd\b92"
$out=New-Object System.Collections.Generic.List[string]
$now=Get-Date
$out.Add("NOW=$($now.ToString('yyyy-MM-dd HH:mm:ss'))")
$j=Get-Content "$root\docs\relay.json" -Raw -Encoding UTF8|ConvertFrom-Json
$out.Add("STATUS=$($j.status) CURRENT=$($j.current_stage) NEXT=[$($j.next_session_id)] UPDATED=$($j.updated_at) NOTES=$($j.notes.Count) STAGES=$($j.stages.Count)")
foreach($s in $j.stages){ $tf=($s.PSObject.Properties|Where-Object{$_.Name -match '(_at|time|date)$'}|ForEach-Object{"$($_.Name)=$($_.Value)"}) -join ' '; $out.Add("STAGE id=$($s.id) status=$($s.status) $tf") }
if($j.notes.Count -ne 54){ $out.Add("LASTNOTE=" + ($j.notes[-1]|ConvertTo-Json -Compress -Depth 4)) }
if($j.current_stage -ne 9){ $out.Add("LASTSTAGE=" + ($j.stages[-1]|ConvertTo-Json -Compress -Depth 4)) }
$lock="$root\docs\relay\.relay.lock"
if(Test-Path $lock){ $li=Get-Item $lock; $out.Add("LOCK MTIME=$($li.LastWriteTime.ToString('HH:mm:ss')) BYTES=$($li.Length)"); $out.Add("LOCK_CONTENT=" + (Get-Content $lock -Raw -Encoding UTF8)) } else { $out.Add('LOCK=ABSENT') }
$cut=Get-Date '2026-11-30 00:29:00'  # EDIT ME: cutoff
$new=Get-ChildItem $b92 -File -Recurse | Where-Object{$_.LastWriteTime -gt $cut}|Sort-Object LastWriteTime
$out.Add("NEW_B92=$($new.Count)")
$new|ForEach-Object{ $out.Add(('{0}  {1,10}  {2}' -f $_.LastWriteTime.ToString('HH:mm:ss'),$_.Length,$_.FullName.Substring($b92.Length+1))) }
$dr=Get-ChildItem "$root\docs\relay" -File|Where-Object{$_.LastWriteTime -gt $cut}|Sort-Object LastWriteTime
$out.Add("NEW_DOCSRELAY=$($dr.Count)")
$dr|ForEach-Object{ $out.Add(('{0}  {1,10}  {2}' -f $_.LastWriteTime.ToString('HH:mm:ss'),$_.Length,$_.Name)) }
$inv="$root\docs\relay\stage-9-inventory.md"
if(Test-Path $inv){ $ii=Get-Item $inv; $out.Add("INV9 MTIME=$($ii.LastWriteTime.ToString('HH:mm:ss')) BYTES=$($ii.Length)") } else { $out.Add('INV9=ABSENT') }
$v="$b92\accept\verdict.txt"
if(Test-Path $v){ $vi=Get-Item $v; $out.Add("VERDICT MTIME=$($vi.LastWriteTime.ToString('HH:mm:ss')) BYTES=$($vi.Length)"); Get-Content $v -Encoding UTF8 | Where-Object { $_ -match 'VERDICT|PASS|FAIL|ACCEPT|OK|RESULT' } | ForEach-Object { $out.Add("VERDICT_LINE=$_") } } else { $out.Add('VERDICT=ABSENT') }
$acc="$b92\accept"
if(Test-Path $acc){ Get-ChildItem $acc -File -Recurse | Sort-Object LastWriteTime | ForEach-Object { $out.Add(('ACCEPT {0}  {1,8}  {2}' -f $_.LastWriteTime.ToString('HH:mm:ss'),$_.Length,$_.FullName.Substring($acc.Length+1))) } }
$lb="$root\release\local-builds"
if(Test-Path $lb){ Get-ChildItem $lb -File | Where-Object{$_.LastWriteTime -gt $cut} | Sort-Object LastWriteTime | ForEach-Object { $out.Add(('NEWPKG {0}  {1,12}  {2}' -f $_.LastWriteTime.ToString('HH:mm:ss'),$_.Length,$_.Name)) } ; $all=Get-ChildItem $lb -File|Sort-Object LastWriteTime|Select-Object -Last 3; $all|ForEach-Object{ $out.Add(('LB_TOP {0}  {1,12}  {2}' -f $_.LastWriteTime.ToString('MM-dd HH:mm:ss'),$_.Length,$_.Name)) } } else { $out.Add('LOCALBUILDS=ABSENT') }
$por=git -C $root status --porcelain -uall
$out.Add("PORCELAIN=$($por.Count)")
$out.Add("HEAD=$(git -C $root rev-parse --short HEAD)")
$cpu=(Get-CimInstance Win32_Processor|Measure-Object LoadPercentage -Average).Average
$out.Add("CPU_LOAD=$cpu")
Get-ChildItem "$root\src","$root\src-tauri\src" -File -Recurse | Where-Object{$_.LastWriteTime -gt $cut} | Sort-Object LastWriteTime | ForEach-Object{ $out.Add(('SRC {0}  {1,8}  {2}' -f $_.LastWriteTime.ToString('HH:mm:ss'),$_.Length,$_.FullName.Substring($root.Length+1))) }
$alive=@{}; Get-CimInstance Win32_Process | ForEach-Object { $alive[[int]$_.ProcessId]=$true }
$procs=Get-CimInstance Win32_Process | Where-Object { $_.Name -match '^(cargo|rustc|tauri|alpha-file-manager|cl|link|mspdbsrv)' }
foreach($p in $procs){ $ppid=[int]$p.ParentProcessId; $orphan=-not $alive.ContainsKey($ppid); $out.Add("PROC name=$($p.Name) pid=$($p.ProcessId) ppid=$ppid orphan=$orphan") }
$text=($out -join "`n") + "`n"
$dst='F:\soft\00selfmade\agentask-relay\reports\monitor-0100-sweep.txt'  # EDIT ME: new file name
[IO.File]::WriteAllText($dst,$text,[Text.UTF8Encoding]::new($false))
$out | Where-Object { $_ -match '^(NOW|STATUS|STAGE |LOCK|INV|NEW_|VERDICT|PORCELAIN|HEAD|CPU_|SRC |PROC |ACCEPT |NEWPKG|LB_TOP|LOCALBUILDS|LASTNOTE|LASTSTAGE)' } | ForEach-Object { $_ }
"SWEEP_FILE=$dst"
