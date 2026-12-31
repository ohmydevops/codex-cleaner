$ErrorActionPreference='Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$tool=(Resolve-Path codex-cleaner.ps1).Path
$root=Join-Path $PWD ('.fixtures\win '+[guid]::NewGuid().ToString())
$env:USERPROFILE=$root;$env:CODEX_HOME="$root\.codex";$env:TEMP="$root\local\Temp";$env:LOCALAPPDATA="$root\local";$env:APPDATA="$root\roaming"
$cache="$env:APPDATA\Codex\web\Codex\Default\Code Cache\js"
$logs="$env:LOCALAPPDATA\Codex\Logs"
$project="$root\.codex\worktrees\project"
$chat="$root\.codex\sessions\2026\01\02\rollout-2026-01-02T00-00-00-11111111-2222-3333-4444-555555555555.jsonl"
$a="$cache\aaaaaaaaaaaaaaaa_0"; $b="$logs\codex-desktop-abc.log"
$c="$env:TEMP\codex-clipboard-11111111-2222-3333-4444-555555555555.png"
$fresh="$cache\bbbbbbbbbbbbbbbb_0"
$linked="$env:TEMP\codex-clipboard-55555555-2222-3333-4444-555555555555.png"
$pair="$cache\bbbbbbbbbbbbbbbb_1"
$web="$env:APPDATA\Codex\web\Codex\Default\Cache\Cache_Data\cccccccccccccccc_0"
foreach($p in $a,$b,$c,$chat,$project,$fresh,$linked,$pair,$web){
 $null=New-Item -ItemType File -Path $p -Force -Value 'content'
 if($p -ne $fresh){$file=Get-Item -LiteralPath $p;$file.CreationTimeUtc=[datetime]::UtcNow.AddDays(-50);$file.LastWriteTimeUtc=$file.CreationTimeUtc}
}
Set-Content -LiteralPath $chat -Value $linked -Encoding UTF8
function Get-Process {param($Name,$ErrorAction,$Id)
 if($global:forbidProbe){throw 'Unexpected process check'}
 if($Id -eq 101){return [pscustomobject]@{ProcessName='ChatGPT'}}
 if($global:busy){
  [pscustomobject]@{ProcessName='codex';Id=11;Path='C:\private\.vscode\extensions\openai.chatgpt-1\bin\codex.exe'}
  [pscustomobject]@{ProcessName='codex';Id=12;Path='C:\private\OpenAI\Codex\bin\codex.exe'}
  [pscustomobject]@{ProcessName='codex';Id=13;Path='C:\private\node_modules\@openai\codex\bin\codex.exe'}
  [pscustomobject]@{ProcessName='other';Id=14}
  if($global:closeAfterProbe){$global:busy=$false}
 }
}
function Get-CimInstance {param($ClassName,$Property,$Filter,$ErrorAction)
 if($global:denyMetadata){throw 'Unavailable'}
 [pscustomobject]@{ProcessId=12;ParentProcessId=101}
}
$global:backupChoice=''
function Read-Host {param($Prompt)
 if($global:checkTaskDisplay -and $Prompt -like '*Automations*'){
  if(!$global:taskDisplayOpen){throw 'Font restored before the automation choice'}
  $global:taskPrompts++
 }
 if($null -ne $global:menuKeys){$global:prompts+=@($Prompt);return $global:menuKeys.Dequeue()}
 if($Prompt -match 'Back up .*\[Y/n\]'){return $global:backupChoice}
 if($Prompt -like '*Backup number*'){return '1'}
 if($Prompt -like '*destination paths*'){return 'V'}
 $global:answer
}
$global:forbidProbe=$true
if(!(& $tool dry-run -Plain | Select-String 'Preview complete. No files changed')){throw 'Dry run failed'}
$env:CODEX_SQLITE_HOME="$root\other"
if(!(& $tool dry-run -Plain | Select-String 'Partial estimate')){throw 'Custom dry run failed'}
$env:CODEX_SQLITE_HOME=''
$global:forbidProbe=$false
foreach($mode in 'auto','check','database','clean','reset'){
 try{& $tool $mode -Plain | Out-Null;throw "Did not block $mode"}catch{if($_.Exception.Message -notlike '*Storage paths differ*'){throw}}
}
if(!(Test-Path $a) -or !(Test-Path $chat) -or (Test-Path "$root\.codex-cleaner-backups")){throw 'Unexpected change'}
$source=[IO.File]::ReadAllText($tool)
# Exercise the real check with only the OS profile identity and Temp layout adapted.
$marker=Join-Path $env:CODEX_HOME '.sqlite-maintenance.lock'
[IO.File]::WriteAllText($marker,'')
$fixtureCheck=[scriptblock]::Create(($source -replace '(?s) if\(\$env:USERPROFILE -ne .*? foreach\(\$path in \$web,\$logs\)', ' foreach($path in $web,$logs)'))
if(!(& $fixtureCheck check -Plain | Select-String 'Storage verified')){throw 'Idle lock blocked startup'}
$held=[IO.File]::Open($marker,'Open','Read','ReadWrite')
try{
 try{& $fixtureCheck check -Plain | Out-Null;throw 'Accepted active maintenance lock'}
 catch{if($_.Exception.Message -notlike '*maintenance lock is busy*'){throw}}
}finally{$held.Dispose()}
[IO.File]::WriteAllText($marker,'unexpected')
try{& $fixtureCheck check -Plain | Out-Null;throw 'Accepted nonempty maintenance marker'}
catch{if($_.Exception.Message -notlike '*Unexpected maintenance marker*'){throw}}
[IO.File]::WriteAllText($marker,'')
# Exercise file operations in a synthetic profile.
$tool="$root\fixture.ps1"
[IO.File]::WriteAllText($tool,($source -replace '(?s)function Assert-Profile.*?function Show-Step','function Assert-Profile {}\nfunction Show-Step'.Replace('\n', [Environment]::NewLine)))
$global:busy=$true
# Exercise the real menu loop with scripted input in a redirected CI console.
$menuSource=[IO.File]::ReadAllText($tool) -replace '(?m)^if .*IsInputRedirected.*$',''
$menu=[scriptblock]::Create($menuSource.Replace('Clear-Host','Out-Null').Replace('$consoleState=Suspend-QuickEdit','$consoleState=$null'))
function Get-AppxPackage {param($Name,$ErrorAction)
 if($Name -ne 'OpenAI.Codex'){throw 'Unexpected package'}
 [pscustomobject]@{Version='26.1000.20.0'}
}
function Test-Menu([string[]]$Keys){
 $global:menuKeys=[Collections.Queue]::new($Keys)
 try{
  $result=(& $menu menu -Plain | Out-String)
  if($global:menuKeys.Count -or $result -notmatch 'Codex Desktop 26\.1000\.20\.0' -or
     $result -notmatch 'Space used' -or $result -notmatch 'Space you can free.*Up to' -or
     $result -notmatch '\[1\] Dry run.*\[2\] Full reset.*\[3\] Restore.*\[4\] My chats.*\[Q\] Quit' -or
     $result -match 'Selective cleanup|Toggle'){throw 'Unexpected menu flow'}
  return $result
 }finally{$global:menuKeys=$null}
}
# Reading CLI metadata must never run a PATH launcher, even in a preview.
$manifestPath=Join-Path $root 'node_modules\@openai\codex\package.json'
$null=New-Item -ItemType File -Path $manifestPath -Force
[IO.File]::WriteAllText($manifestPath,'{"name":"@openai/codex","version":"0.123.4"}')
[IO.File]::WriteAllText("$root\codex.ps1",'throw "Do not execute the CLI"')
$oldPath=$env:PATH
try{
 $env:PATH="$root;$oldPath"
 $result=Test-Menu @('q')
 if($result -notmatch 'Codex Desktop .*CLI 0\.123\.4'){throw 'Missing CLI version'}
}finally{$env:PATH=$oldPath}
if(($result.Trim() -split "\n").Count -gt 14 -or ([regex]::Matches($result,'-{66}')).Count -ne 4 -or ([regex]::Matches($result,'[#.]{16}')).Count -lt 3){throw 'Missing storage breakdown'}
foreach($label in 'sessions, archived_sessions','Pasted images (Temp)','Cache and logs'){
 if(!$result.Contains($label)){throw "Missing $label on home screen"}
}
if($result -match 'Review local data|backup|auth.json|Permanent|Close Codex'){throw 'Home should only show storage'}
$tour=Test-Menu @('i','','p','','','q')
foreach($part in 'How does Codex store your data?','Windows','receipt.png','https://example.com/menu','Two coffees',"$env:TEMP\codex-clipboard-*.png",'So where did it all go?',$env:CODEX_HOME,'No matching chat databases','outputs/comparison.txt'){
 if(!($tour -replace "\s*[\r\n]+\s*","").Contains($part)){throw "Missing tour section $part"}
}
# Retained files must increase usage without inflating the amount that reset can free.
$kept=Join-Path $env:CODEX_HOME 'skills\example\SKILL.md'
$null=New-Item -ItemType File -Path $kept -Force
[IO.File]::WriteAllBytes($kept,[byte[]]::new(1000000))
$old=Join-Path $root '.codex-cleaner-backups\old.bin'
$null=New-Item -ItemType File -Path $old -Force
[IO.File]::WriteAllBytes($old,[byte[]]::new(2000000))
$after=Test-Menu @('q')
if($after -notmatch 'Space used.*1 MB' -or ($after -split 'Up to ')[1] -ne ($result -split 'Up to ')[1]){throw 'Wrong space totals'}
Remove-Item -LiteralPath $old
Remove-Item -LiteralPath (Split-Path $old)
if(!(& $tool paths -Plain | Select-String -SimpleMatch 'codex-clipboard-<UUID>.png')){throw 'Missing Temp explanation'}
# Names only. Include a duplicate rename, a compressed archive and enough rows for paging.
$index=Join-Path $env:CODEX_HOME 'session_index.jsonl'
$rows=foreach($i in 1..13){
 $id='11111111-2222-3333-4444-'+$i.ToString('D12')
 ConvertTo-Json -Compress -InputObject @{id=$id;thread_name="Example $i";updated_at='2026-01-03T03:04:05Z'}
}
$rows+=$rows[0].Replace('Example 1','Renamed chat')
$persian=-join [char[]](0x686,0x62a)
$rows[4]=$rows[4].Replace('Example 5',$persian)
# Only the classic console gets visual-order text. Test shaping without changing the runner font.
if(Test-Path (Join-Path ([Environment]::SystemDirectory) 'icu.dll')){
 & {
  $start=$source.IndexOf('function Initialize-CatalogDisplay')
  . ([scriptblock]::Create($source.Substring($start,$source.IndexOf('function Show-NamesWindow')-$start)))
  Initialize-CatalogDisplay
  $on=@{Enabled=$true}
  $visual=-join [char[]](0xfe96,0xfb7c)
  $text="2026-01-03  [Pinned] $persian  [abcdef12]"
  if((Format-CatalogText $text $on) -cne "2026-01-03  [Pinned] $visual  [abcdef12]"){throw 'Persian shaping or date/ID changed'}
  if((Format-CatalogText "$persian CLI 123" $on) -cne "CLI 123 $visual"){throw 'Mixed Persian and Latin title failed'}
  if((Format-CatalogText "$persian [ACTIVE / hourly]" $on) -cne "$visual [ACTIVE / hourly]"){throw 'Automation status moved'}
  if((Format-CatalogText $text $null) -cne $text){throw 'Changed native Unicode output'}
 }
}
[IO.File]::WriteAllLines($index,[string[]]$rows)
$archive=Join-Path $env:CODEX_HOME 'archived_sessions\rollout-2026-01-02T00-00-00-11111111-2222-3333-4444-000000000002.jsonl.zst'
$task=Join-Path $env:CODEX_HOME 'automations\test\automation.toml'
$secondRollout=$archive.Replace('.jsonl.zst','_33333333-4444-5555-6666-777777777777.jsonl')
$null=New-Item -ItemType File -Path $archive,$secondRollout,$task -Force
[IO.File]::WriteAllLines($task,@('name = "Check access"','prompt = "secret-example"','status = "ACTIVE"','rrule = "FREQ=HOURLY"'))
$hash=(Get-FileHash $index).Hash
function Out-GridView {param([string]$Title,[switch]$Wait) $global:windowRows=@($input)}
$list=Test-Menu @('4','v','n','p','s','renamed','2','3','4','5','','q')
foreach($label in 'Page 2 of 2','Chats (13)','Renamed chat','Archived (1)','Example 2','Check access','hourly','Projects (0)','Agent tasks (0)'){
 if(!$list.Contains($label)){throw "Catalog missing $label"}
}
if($persian -notin $global:windowRows.Name -or ($global:windowRows.Name -join ' ') -match 'secret-example'){throw 'Window lost Unicode or exposed private data'}
if($list -match 'secret-example|Type RESET|Example 1\r?\n' -or ($list -split 'CODEX CLEANER').Length -ne 3 -or (Get-FileHash $index).Hash -ne $hash){throw 'Catalog exposed content, changed files or failed to return'}
if((Test-Menu @('4','q')) -notmatch 'MY CHATS'){throw 'Cannot quit catalog'}
# Simulate a console font change without touching the actual test runner's font.
& {
 $savedTask=[IO.File]::ReadAllBytes($task)
 $global:checkTaskDisplay=$true
 $global:taskDisplayOpen=$false
 $global:taskPrompts=0
 try{
  [IO.File]::WriteAllLines($task,@(('name = "'+$persian+' CLI"'),'target_thread_id = "11111111-2222-3333-4444-000000000005"','prompt = "secret-example"'))
  $fakeDisplay=@'
function New-CatalogDisplay($Names){
 if($persian -notin $Names){throw 'Missing Persian title'}
 $global:taskDisplayOpen=$true
 $display=[pscustomobject]@{Enabled=$false}
 $display | Add-Member -MemberType ScriptMethod -Name Dispose -Value {$global:taskDisplayOpen=$false}
 return $display
}
'@
  $menu=[scriptblock]::Create(($menu.ToString() -replace '(?s)function New-CatalogDisplay.*?(?=function Format-CatalogText)',($fakeDisplay+[Environment]::NewLine)))
  $review=Test-Menu @('1','','v','q','q')
  if($global:taskDisplayOpen -or $global:taskPrompts -ne 2){throw 'Incorrect display lifetime'}
  if(!$review.Contains("Chat: $persian") -or $review -notmatch 'Cancelled' -or $review -match 'secret-example'){throw 'Incorrect automation review'}
  if($global:windowRows.Count -ne 1 -or $global:windowRows[0].Automation -cne "$persian CLI" -or $global:windowRows[0].Chat -cne $persian){throw 'Wrong task window text'}
 }finally{
  $global:checkTaskDisplay=$false
  [IO.File]::WriteAllBytes($task,$savedTask)
 }
}
$extraTasks=foreach($n in 2..5){
 $path=Join-Path $env:CODEX_HOME "automations\sample$n\automation.toml"
 $null=New-Item -ItemType File -Path $path -Force
 [IO.File]::WriteAllLines($path,@(('name = "Sample '+$n+'"'),'status = "PAUSED"','prompt = "secret-example"'))
 $path
}
$examples=Test-Menu @('1','','q','q')
$sample=@([regex]::Matches($examples,'    - (Check access|Sample \d)') | ForEach-Object {$_.Value})
if($examples -notmatch 'Local automations: 5' -or $examples -match 'secret-example' -or $sample.Count -ne 3 -or @($sample | Sort-Object -Unique).Count -ne 3){throw 'Expected three distinct task names'}
Remove-Item -LiteralPath $extraTasks
Remove-Item -LiteralPath $archive,$secondRollout,$index,$task
$null=New-Item -ItemType Directory -Path "$env:CODEX_HOME\worktrees\return-stats" -Force

$global:prompts=@()
$result=Test-Menu @('2','r','','3','q')
if($result -match 'Review local data|private|PID: 14' -or
   ([regex]::Matches($result,'VS Code extension \(PID: 11\)')).Count -ne 3 -or
   !$result.Contains('ChatGPT desktop (PID: 12)') -or !$result.Contains('Codex CLI (PID: 13)') -or
   ($global:prompts -join '|') -notmatch 'Choose.*Retry.*Retry.*Choose.*Retry'){throw 'Missing blockers or incorrect retry navigation'}
$global:denyMetadata=$true
try{
 $result=Test-Menu @('2','q')
 if(!$result.Contains('codex.exe (PID: 12)') -or $result -match 'Review local data'){throw 'Missing metadata must not bypass lock'}
}finally{$global:denyMetadata=$false}
$global:closeAfterProbe=$true
try{
 $result=Test-Menu @('2','R','','q','q')
 if($result -notmatch 'Review local data' -or $result -notmatch 'Cancelled'){throw 'Retry should resume reset with confirmation'}
 $global:busy=$true
 $global:prompts=@()
 $result=Test-Menu @('3','r','q')
 if($result -match 'Review local data' -or ($global:prompts -join '|') -notmatch 'Retry.*Back   \[Q\] Quit$'){throw 'Retry should resume restore'}
}finally{$global:busy=$true;$global:closeAfterProbe=$false}
$global:prompts=@()
$trial=Test-Menu @('1','','','','','RESET','q')
if($trial -match 'scheduled task'){throw 'Unexpected automation warning'}
if($trial -match 'Checking files before reset|Real reset blocked' -or $trial -notmatch 'Close Codex and its CLI before a real reset'){throw 'Unexpected live file checks during rehearsal'}
if($trial -match 'Backup saved in|delete this folder|Little space freed|required with reserve|Would remove'){throw 'Unexpected backup details in rehearsal'}
if($trial -notmatch 'Potential savings after backup removal.*Up to'){throw 'Missing estimate after backup removal'}
if($trial -cnotmatch 'DRY RUN' -or $trial -notmatch 'Dry run complete' -or $trial -notmatch 'DRY RUN [|] Backup' -or $trial -notmatch 'DRY RUN [|] Remove' -or $trial -notmatch 'No files changed'){throw 'Incomplete dry run while open'}
if(($global:prompts -join '|') -notmatch 'Back up .+\[Y/n\].+Type RESET'){throw 'Missing simulation confirmations'}
$global:busy=$false
$global:prompts=@()
$trial=Test-Menu @('1','','','','n','RESET','q')
if($trial -notmatch 'Potential savings without a backup.*Up to' -or $trial -notmatch 'cannot undo' -or $trial -match 'DRY RUN [|] Backup' -or $trial -notmatch 'Dry run complete'){throw 'Wrong no-backup simulation'}
$dryPrompts=$global:prompts -join '|'
$global:prompts=@()
$review=Test-Menu @('2','','','','n','','q')
if(($global:prompts -join '|') -ne $dryPrompts){throw 'Real and simulated prompts differ'}
foreach($screen in $trial,$review){
 $details=($screen -split 'Review local data')[-1]
 if($details -notmatch 'MCP settings' -or $details -notmatch 'Pasted images' -or $details -notmatch 'Space you can free.*Up to' -or $details -notmatch 'Clears local history. Keeps project names, settings and tables'){throw 'Missing reset details'}
 if(!$details.Contains('Move projects out of Documents\Codex') -or !$details.Contains('Files in work and outputs may be deleted.')){throw 'Check the project warning before reset'}
 if($details -notmatch 'Keeping return-stats - No Git worktree found' -or $details -notmatch 'No removable worktrees' -or $details -match 'Default removes clean'){throw 'Empty worktree screen must be compact'}
 if($details -match '\[-\] Clear|\[\+\] Keep|Little space freed|Backup saved in|delete this folder'){throw 'Unexpected reset message'}
}
if($review -notmatch 'Review local data(.|\n)*Cancelled' -or $review -cmatch 'DRY RUN'){throw 'Expected real review and cancellation'}
if((Test-Menu @('1','q','q')) -notmatch 'Cancelled'){throw 'Expected dry run cancellation'}
# Review multiple pages without changing the reset selection.
foreach($n in 1..7){$null=New-Item -ItemType Directory -Path "$env:CODEX_HOME\worktrees\example$n" -Force}
$pages=Test-Menu @('1','','','v','n','p','','q','q')
if($pages -notmatch 'Page 2 of 2' -or $pages -notmatch '8 entries' -or $pages -notmatch 'example7' -or $pages -notmatch 'Cancelled'){throw 'Worktree pagination failed'}
$null=Test-Menu @('3','q')

if(!(Test-Path $chat) -or (Test-Path "$root\.codex-cleaner-backups")){throw 'Menu preview changed files'}
$global:busy=$true
if(!(& ([scriptblock]::Create([IO.File]::ReadAllText($tool))) scan -Plain | Select-String '3 files')){throw 'Inline scan failed'}
if(!(& $tool list -NoWeb -NoLogs -Plain | Select-String 'aaaaaaaaaaaaaaaa_0')){throw 'Code filter failed'}
if(!(& $tool scan -NoCode -NoLogs -NoWeb -Plain | Select-String 'eligible    0 files')){throw 'Empty selection failed'}
try{& $tool auto -Plain | Out-Null;throw "Did not block"}catch{if($_.Exception.Message -notlike 'Close Codex*'){throw}}
$global:busy=$false
# Extra files in optional folders stay outside both the reset and its backup.
$keptExtras=@('memories\MEMORY.md','memories\memory_summary.md','memories\.git\HEAD','memories\.git\objects\aa\sample',
 'cache\extra.json','log\older.log','dictation-history\extra.txt','sessions\notes\item.txt','archived_sessions\extra.jsonl',
 'sessions\2026\01\02\rollout-2026-01-02T00-00-00-11111111-2222-3333-4444-555555555555_bad.jsonl')
foreach($rel in $keptExtras){
 $null=New-Item -ItemType File -Path (Join-Path $env:CODEX_HOME $rel) -Force -Value 'protected-extra'
}
foreach($interactive in $true,$false){
 $report=& $tool dry-run -Interactive:$interactive -Plain | Out-String
 if($report -match 'Incomplete scan|protected-extra'){throw 'Extra files blocked preview'}
 foreach($rel in $keptExtras){if($report.Contains($rel)){throw "Unexpected reset target: $rel"}}
}
$nestedDb=Join-Path $env:CODEX_HOME 'sessions\unknown.db-wal'
try{
 [IO.File]::WriteAllText($nestedDb,'private-fixture-content')
 $report=& $tool dry-run -Plain | Out-String
 if(!$report.Contains($nestedDb) -or $report -notmatch 'Unrecognized database file' -or $report -notmatch 'Reset blocked'){throw 'Nested database sidecar ignored'}
}finally{[IO.File]::Delete($nestedDb)}
$gitMarker=Join-Path $env:CODEX_HOME 'sessions\notes\.git'
try{
 [IO.File]::WriteAllText($gitMarker,'gitdir: fixture')
 $report=& $tool dry-run -Plain | Out-String
 if($report -notmatch 'Reset blocked' -or !$report.Contains('notes\item.txt')){throw 'Unsafe parent ignored'}
}finally{[IO.File]::Delete($gitMarker)}
# Blockers must identify the offending path without exposing file contents.
$unknown=Join-Path $env:CODEX_HOME 'state_999.sqlite'
$compressed="$chat.zst"
try{
 [IO.File]::WriteAllText($unknown,'private-fixture-content')
 foreach($interactive in $true,$false){
  $report=& $tool dry-run -Interactive:$interactive -Plain | Out-String
  if(!$report.Contains($unknown) -or $report -notmatch 'Unrecognized database file' -or $report -match 'private-fixture-content'){throw 'Missing database diagnostic'}
 }
 try{& $tool reset -Plain | Out-Null;throw 'Unknown database accepted'}catch{
  if(!$_.Exception.Message.Contains($unknown) -or $_.Exception.Message -notmatch 'Incomplete scan. No changes allowed'){throw}
 }
 if(!(Test-Path $chat) -or !(Test-Path $unknown) -or (Test-Path "$root\.codex-cleaner-backups")){throw 'Blocked reset changed files'}
 $extra=@(1..3 | ForEach-Object {Join-Path $env:CODEX_HOME "unknown_$_.sqlite"})
 try{
  foreach($path in $extra){[IO.File]::WriteAllText($path,'private-fixture-content')}
  $report=& $tool dry-run -Plain | Out-String
  if(([regex]::Matches($report,'Unrecognized database file')).Count -ne 3 -or $report -notmatch '1 more scan issue'){throw 'Expected bounded scan diagnostics'}
 }finally{foreach($path in $extra){[IO.File]::Delete($path)}}
 [IO.File]::WriteAllText($compressed,'private-fixture-content')
 $report=& $tool scan -Clipboard -Plain | Out-String
 if(!$report.Contains($compressed) -or $report -notmatch 'compressed chat' -or $report -match 'private-fixture-content'){throw 'Missing reference diagnostic'}
}finally{
 [IO.File]::Delete($unknown)
 [IO.File]::Delete($compressed)
}
$mockTool="$root\space.ps1"
$mock=[IO.File]::ReadAllText($tool).Replace('function Get-AvailableBytes($Location) {','function Get-AvailableBytes($Location) { $global:queries++; return $global:freeBytes;')
[IO.File]::WriteAllText($mockTool,$mock)
$global:answer='RESET'
$global:queries=0
foreach($global:freeBytes in 0L,$null){
 try{& $mockTool reset -Plain | Out-Null;throw 'Accepted unavailable space'}catch{
  if($_.Exception.Message -notmatch 'Insufficient space|Free space unavailable'){throw}
 }
 if(!(Test-Path $chat) -or (Test-Path "$root\.codex-cleaner-backups")){throw 'Changed files before space check'}
}
if($global:queries -ne 2){throw 'Expected one free space check per backup'}
$global:freeBytes=63GB+64KB
$spaceFunctions=$mock.Substring($mock.IndexOf('function Get-AvailableBytes'),$mock.IndexOf('function Save-Snapshot')-$mock.IndexOf('function Get-AvailableBytes'))
$format=$mock.Substring($mock.IndexOf('function Format-Size'),$mock.IndexOf('function Test-Physical')-$mock.IndexOf('function Format-Size'))
& ([scriptblock]::Create($format+$spaceFunctions+'Assert-Space 60GB 1 "Large backup"')) 6>$null
$global:freeBytes=0L
$global:backupChoice='N'
$global:queries=0
$global:answer='cancel'
& $mockTool reset -Plain | Out-Null
if(!(Test-Path $chat) -or $global:queries){throw 'Skipping backup bypassed confirmation or queried storage'}
$global:backupChoice=''
$global:answer='cancel'
& $tool clean -Clipboard -Plain -Top | Select-Object -Last 4
if(!(Test-Path $a) -or !(Test-Path $b) -or !(Test-Path $c)){throw 'cancel failed'}
& $tool auto -NoWeb -Plain | Select-Object -Last 1
if(!(Test-Path $web)){throw 'Web cache deselection failed'}
if((Test-Path $a) -or (Test-Path $b) -or !(Test-Path $c)){throw 'auto failed'}
$global:answer='DELETE'
& $tool clean -Plain -Clipboard | Select-Object -Last 1
if(!(Test-Path $linked) -or !(Test-Path $pair) -or (Test-Path $web)){throw 'Dependency check failed'}
if((Test-Path $c) -or !(Test-Path $fresh) -or !(Test-Path $chat) -or !(Test-Path $project)){throw 'selection failed'}
$global:answer='RESTORE'
$preview=& $tool restore -Plain 6>&1 | Out-String
if($preview -notmatch '\[Create\]'){throw 'Restore path preview missing'}
if(!(Test-Path $c) -or !(Test-Path $web)){throw 'Cleanup restore failed'}
$cfg="$root\.codex\config.toml"
$auth="$root\.codex\auth.json"
[IO.File]::WriteAllText($auth,'test-login')
$loginTime=[IO.File]::GetLastWriteTimeUtc($auth)
$protected=@('auth.json.lock','auth.lock','cap_sid','installation_id','auth.json.bak')
foreach($name in $protected){[IO.File]::WriteAllText("$root\.codex\$name","protected-$name")}
function Assert-LoginFiles {
 foreach($name in $protected){
  if([IO.File]::ReadAllText("$root\.codex\$name") -cne "protected-$name"){throw "Changed $name"}
 }
 if([IO.File]::ReadAllText($nested) -cne 'protected-nested'){throw 'Changed nested login file'}
}
$db="$root\.codex\session_index.jsonl"
$personal="$root\.codex\skills\mine\SKILL.md"
$work="$root\Documents\Codex\2025-08-14\new-chat\work\images\a.png"
$output="$root\Documents\Codex\2025-08-14\new-chat\outputs\final.pdf"
$repo="$root\Documents\Codex\2025-08-14\new-chat\work\repo"
$other="$root\Documents\Codex\my-project\app.js"
foreach($p in $cfg,$db,$personal,$other,$work,$output,"$repo\.git\HEAD","$repo\file"){$null=New-Item -Path $p -Force -ItemType File -Value 'saved'}
$modules="$root\Documents\Codex\2025-08-14\new-chat\work\node_modules\sample"
$cleanModules=Join-Path (Split-Path $output) 'node_modules'
$null=[IO.Directory]::CreateDirectory("$cleanModules\pkg\lib")
[IO.File]::WriteAllText("$cleanModules\pkg\lib\one.js",'first')
[IO.File]::WriteAllText("$cleanModules\pkg\two.js",'second')
$null=[IO.Directory]::CreateDirectory($modules)
foreach($i in 1..120){[IO.File]::WriteAllText("$modules\$i.js","module $i")}
[IO.File]::WriteAllText("$modules\auth.json",'protected-nested')
$nested=Join-Path (Split-Path $output) 'Credentials.json'
$keptExtras+='memories_1.sqlite'
[IO.File]::WriteAllText("$env:CODEX_HOME\memories_1.sqlite",'protected-extra')
$dual=@($chat.Replace('.jsonl','_22222222-3333-4444-5555-666666666666.jsonl.zst'),
 $secondRollout)
foreach($path in $dual){[IO.File]::WriteAllText($path,'opaque-rollout')}
[IO.File]::WriteAllText($nested,'protected-nested')
$preview=& $tool dry-run -Plain 6>&1 | Out-String
foreach($path in $dual){if(!$preview.Contains($path)){throw "Missing rollout in preview: $path"}}
if($preview -match 'auth\.json\.|auth\.lock|cap_sid|installation_id|credentials\.json' -or $preview -notmatch 'sign-in file \(auth\.json\) is deleted without a backup'){throw 'Unexpected reset preview'}
$global:answer='cancel'
& $tool reset -Plain | Out-Null
if([IO.File]::ReadAllText($auth) -cne 'test-login' -or [IO.File]::GetLastWriteTimeUtc($auth) -ne $loginTime){throw 'Preview or cancel changed the login file'}
Start-Sleep -Seconds 1
$global:answer='RESET'
$completed=& $tool reset -Plain 6>&1 | Out-String
foreach($path in $dual){if(Test-Path -LiteralPath $path){throw 'Dual-ID rollout not reset'}}
if((Test-Path $cleanModules) -or !(Test-Path (Split-Path $output))){throw 'Incorrect folder cleanup'}
if([IO.Directory]::GetFiles($modules,'*.js').Length -or [IO.File]::ReadAllText("$modules\auth.json") -ne 'protected-nested'){throw 'Incorrect dependency cleanup'}
if(([regex]::Matches($completed,'\[Removed \d+/')).Count -gt 5){throw 'Excessive progress output'}
function Assert-KeptExtras {
 foreach($rel in $keptExtras){
  if([IO.File]::ReadAllText((Join-Path $env:CODEX_HOME $rel)) -cne 'protected-extra'){throw "Reset changed $rel"}
 }
}
Assert-KeptExtras
Assert-LoginFiles
if(Test-Path -LiteralPath $auth){throw 'Reset kept the login file'}
if(!(Test-Path -LiteralPath $marker) -or (Get-Item -LiteralPath $marker).Length){throw 'Reset changed maintenance marker'}
$set=Get-ChildItem "$root\.codex-cleaner-backups" -Directory | Sort-Object CreationTimeUtc -Descending | Select-Object -First 1
$end=($completed -split 'Skipped 0\.')[-1]
if(!$completed.Contains('Skipped 0.') -or !$end.Contains($set.FullName) -or $end -notmatch 'Open Codex' -or $end -notmatch 'no longer need this backup' -or $end -notmatch 'delete this folder'){throw 'Missing final backup folder or guidance'}
$manifest=Join-Path $set.FullName 'manifest.json'
if([IO.File]::ReadAllText($manifest) -match 'auth\.json|auth\.lock|cap_sid|installation_id|credentials\.json'){throw 'Login path in backup'}
foreach($copy in (Get-ChildItem $set.FullName -Filter '*.bin')){
 if([IO.File]::ReadAllText($copy.FullName) -match '^(test-login|protected-)'){throw 'Login contents in backup'}
}
if((Test-Path $work) -or (Test-Path $output) -or !(Test-Path "$repo\file")){throw 'Wrong chat cleanup scope'}
if((Test-Path $chat) -or (Test-Path $db) -or !(Test-Path $cfg) -or !(Test-Path $personal) -or !(Test-Path $project) -or !(Test-Path $other)){throw 'Reset bounds failed'}
if([IO.File]::ReadAllText($cfg) -ne 'saved'){throw 'Config changed in reset'}
[IO.File]::WriteAllText($cfg,'new config')
[IO.File]::WriteAllText($db,'new')
# Legacy login records must be skipped without changing the slots of other files.
$legacy=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($manifest))
if((Test-Path (Join-Path $set.FullName manifest.sha256)) -or $legacy.Version -ne 3 -or $legacy.Files[0].File -ne '0.bin' -or $legacy.Files[0].Hash){throw 'Wrong backup format'}
$newCopy=Join-Path $set.FullName '0.bin'
$originalCopy=[IO.File]::ReadAllBytes($newCopy)
[IO.File]::WriteAllBytes($newCopy,[byte[]]::new($originalCopy.Length+1))
try{& $tool restore -Plain;throw 'Accepted truncated backup'}catch{if($_.Exception.Message -notlike '*damaged backup*'){throw}}
[IO.File]::WriteAllBytes($newCopy,$originalCopy)
$legacy.Version=2
foreach($entry in $legacy.Files){
 $hash=[BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([IO.File]::ReadAllBytes((Join-Path $set.FullName $entry.File))))
 $entry | Add-Member -NotePropertyName Hash -NotePropertyValue $hash
}
$skipped=@(foreach($name in (@('auth.json')+$protected)){[pscustomobject]@{Path="$root\.codex\$name";Hash='omitted'}})
$legacy.Files=$skipped+@($legacy.Files)
for($index=$legacy.Files.Count-1;$index -ge $skipped.Count;$index--){
 [IO.File]::Move((Join-Path $set.FullName "$($index-$skipped.Count).bin"),(Join-Path $set.FullName "$index.bin"))
}
[IO.File]::WriteAllText($manifest,(ConvertTo-Json -InputObject $legacy -Depth 5))
$digest=[BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([IO.File]::ReadAllBytes($manifest)))
[IO.File]::WriteAllText((Join-Path $set.FullName 'manifest.sha256'),$digest)
[IO.File]::WriteAllText($auth,'new-login')

$global:answer='RESTORE'
$restore=& $tool restore -Plain 6>&1 | Out-String
foreach($path in $dual){if([IO.File]::ReadAllText($path) -cne 'opaque-rollout'){throw 'Dual-ID rollout not restored'}}
if([IO.File]::ReadAllText("$cleanModules\pkg\lib\one.js") -ne 'first' -or [IO.File]::ReadAllText("$cleanModules\pkg\two.js") -ne 'second'){throw 'Missing restored folder'}
foreach($i in 1..120){if([IO.File]::ReadAllText("$modules\$i.js") -ne "module $i"){throw 'Dependency restore failed'}}
if($restore -notmatch 'will overwrite .* without a backup' -or $restore -match 'Back up every file'){throw 'Missing overwrite warning'}
Assert-LoginFiles
if([IO.File]::ReadAllText($auth) -ne 'new-login'){throw 'Restore replaced the login file'}
if(!(Test-Path $work) -or !(Test-Path $output)){throw 'Missing restored chat files'}
if([IO.File]::ReadAllText($cfg) -ne 'new config'){throw 'Config changed in restore'}
if([IO.File]::ReadAllText($db) -ne 'saved' -or !(Test-Path $chat) -or (Test-Path "$db-wal")){throw 'Reset restore failed'}
$latest=Get-ChildItem "$root\.codex-cleaner-backups" -Directory | Sort-Object CreationTimeUtc -Descending | Select-Object -First 1
$manifest=Join-Path $latest.FullName 'manifest.json'
$original=[IO.File]::ReadAllText($manifest)
[IO.File]::WriteAllText($manifest,'{}')
try{& $tool restore -Plain;throw 'Accepted broken manifest'}catch{if($_.Exception.Message -notlike '*incompatible backup*'){throw}}
[IO.File]::WriteAllText($manifest,$original)
[IO.File]::WriteAllText((Join-Path $latest.FullName "$($skipped.Count).bin"),'damaged')
try{& $tool restore -Plain;throw 'Accepted broken file'}catch{if($_.Exception.Message -notlike '*damaged backup*'){throw}}
if([IO.File]::ReadAllText($db) -ne 'saved'){throw 'Changed DB on failed restore'}
$before=@(Get-ChildItem "$root\.codex-cleaner-backups" -Directory).Count
$global:backupChoice='N'
$global:answer='RESET'
$unbacked=& $mockTool reset -Plain 6>&1 | Out-String
Assert-KeptExtras
if($unbacked -match 'Backup saved in|delete this folder'){throw 'Stale backup shown'}
if($unbacked -notmatch 'cannot undo'){throw 'Missing no-backup warning'}
Assert-LoginFiles
if(Test-Path -LiteralPath $auth){throw 'No-backup reset kept the login file'}
if($global:queries -or (Test-Path $chat) -or !(Test-Path $project) -or @(Get-ChildItem "$root\.codex-cleaner-backups" -Directory).Count -ne $before){throw 'No-backup reset failed'}
'PASS'
