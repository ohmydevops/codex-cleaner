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
function Get-Process {param($Name,$ErrorAction) if($global:forbidProbe){throw 'Unexpected process check'};if($global:busy){[pscustomobject]@{ProcessName='Codex'}}}
$global:backupChoice=''
function Read-Host {param($Prompt)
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
     $result -notmatch 'Space used' -or $result -notmatch 'Free without backup.*Up to' -or
     $result -notmatch '\[1\] Dry run.*\[2\] Full reset.*\[3\] Restore.*\[Q\] Quit' -or
     $result -match 'Selective cleanup|Toggle|\[4\]'){throw 'Unexpected menu flow'}
  return $result
 }finally{$global:menuKeys=$null}
}
$result=Test-Menu @('q')
if(($result.Trim() -split "\n").Count -gt 7 -or ([regex]::Matches($result,'-{66}')).Count -ne 3 -or ([regex]::Matches($result,'[#.]{16}')).Count -ne 2){throw 'Expected two storage bars'}
if($result -match 'REVIEW CHANGES|Pasted images|Local backup|auth.json|Permanent|Close Codex'){throw 'Home should only show storage'}
# Retained files must increase usage without inflating the amount that reset can free.
$kept=Join-Path $env:CODEX_HOME 'skills\example\SKILL.md'
$null=New-Item -ItemType File -Path $kept -Force
[IO.File]::WriteAllBytes($kept,[byte[]]::new(1000000))
$after=Test-Menu @('q')
if($after -notmatch 'Space used.*1 MB' -or ($after -split 'Up to ')[1] -ne ($result -split 'Up to ')[1]){throw 'Wrong space totals'}
if(!(& $tool paths -Plain | Select-String -SimpleMatch 'codex-clipboard-<UUID>.png')){throw 'Missing Temp explanation'}
$result=Test-Menu @('2','q')
if($result -notmatch 'Close Codex and its CLI' -or $result -match 'REVIEW CHANGES'){throw 'Open Codex must block real reset'}
$global:prompts=@()
$trial=Test-Menu @('1','','RESET','q')
if($trial -match 'Checking files before reset|Real reset blocked' -or $trial -notmatch 'Close Codex and its CLI before a real reset'){throw 'Unexpected live file checks during rehearsal'}
if($trial -cnotmatch 'DRY RUN' -or $trial -notmatch 'Dry run complete' -or $trial -notmatch 'Would back up and verify' -or $trial -notmatch 'Would remove' -or $trial -notmatch 'No files changed'){throw 'Incomplete dry run while open'}
if(($global:prompts -join '|') -notmatch 'Back up .+\[Y/n\].+Type RESET'){throw 'Missing simulation confirmations'}
$global:busy=$false
$global:prompts=@()
$trial=Test-Menu @('1','n','RESET','q')
if($trial -notmatch 'cannot undo' -or $trial -match 'Would back up' -or $trial -notmatch 'Dry run complete'){throw 'Wrong no-backup simulation'}
$dryPrompts=$global:prompts -join '|'
$global:prompts=@()
$review=Test-Menu @('2','n','','q')
if(($global:prompts -join '|') -ne $dryPrompts){throw 'Real and simulated prompts differ'}
if($review -notmatch 'Pasted images' -or $review -notmatch 'Little space freed' -or $review -notmatch 'Permanent' -or $review -notmatch 'Projects, settings, automations'){throw 'Missing reset details'}
if($review -notmatch 'REVIEW CHANGES(.|\n)*Cancelled' -or $review -cmatch 'DRY RUN'){throw 'Expected real review and cancellation'}
if((Test-Menu @('1','q','q')) -notmatch 'Cancelled'){throw 'Expected dry run cancellation'}
$null=Test-Menu @('3','q')

if(!(Test-Path $chat) -or (Test-Path "$root\.codex-cleaner-backups")){throw 'Menu preview changed files'}
$global:busy=$true
if(!(& ([scriptblock]::Create([IO.File]::ReadAllText($tool))) scan -Plain | Select-String '3 files')){throw 'Inline scan failed'}
if(!(& $tool list -NoWeb -NoLogs -Plain | Select-String 'aaaaaaaaaaaaaaaa_0')){throw 'Code filter failed'}
if(!(& $tool scan -NoCode -NoLogs -NoWeb -Plain | Select-String 'eligible    0 files')){throw 'Empty selection failed'}
try{& $tool auto -Plain | Out-Null;throw "Did not block"}catch{if($_.Exception.Message -notlike 'Close Codex*'){throw}}
$global:busy=$false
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
$nested=Join-Path (Split-Path $output) 'Credentials.json'
[IO.File]::WriteAllText($nested,'protected-nested')
$preview=& $tool dry-run -Plain 6>&1 | Out-String
if($preview -match 'auth\.json\.|auth\.lock|cap_sid|installation_id|credentials\.json' -or $preview -notmatch 'deletes auth\.json without backup'){throw 'Unexpected reset preview'}
$global:answer='cancel'
& $tool reset -Plain | Out-Null
if([IO.File]::ReadAllText($auth) -cne 'test-login' -or [IO.File]::GetLastWriteTimeUtc($auth) -ne $loginTime){throw 'Preview or cancel changed the login file'}
Start-Sleep -Seconds 1
$global:answer='RESET'
& $tool reset -Plain
Assert-LoginFiles
if(Test-Path -LiteralPath $auth){throw 'Reset kept the login file'}
if(!(Test-Path -LiteralPath $marker) -or (Get-Item -LiteralPath $marker).Length){throw 'Reset changed maintenance marker'}
$set=Get-ChildItem "$root\.codex-cleaner-backups" -Directory | Sort-Object CreationTimeUtc -Descending | Select-Object -First 1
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
& $tool restore -Plain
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
[IO.File]::WriteAllText((Join-Path $latest.FullName '0.bin'),'damaged')
try{& $tool restore -Plain;throw 'Accepted broken file'}catch{if($_.Exception.Message -notlike '*damaged backup*'){throw}}
if([IO.File]::ReadAllText($db) -ne 'saved'){throw 'Changed DB on failed restore'}
$before=@(Get-ChildItem "$root\.codex-cleaner-backups" -Directory).Count
$global:backupChoice='N'
$global:answer='RESET'
if(!(& $mockTool reset -Plain | Select-String 'cannot undo')){throw 'Missing no-backup warning'}
Assert-LoginFiles
if(Test-Path -LiteralPath $auth){throw 'No-backup reset kept the login file'}
if($global:queries -or (Test-Path $chat) -or !(Test-Path $project) -or @(Get-ChildItem "$root\.codex-cleaner-backups" -Directory).Count -ne $before){throw 'No-backup reset failed'}
'PASS'
