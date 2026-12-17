$ErrorActionPreference='Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$tool=(Resolve-Path codex-cleaner.ps1).Path
$root=Join-Path $PWD ('.fixtures\win '+[guid]::NewGuid().ToString())
$env:USERPROFILE=$root;$env:CODEX_HOME="$root\.codex";$env:TEMP="$root\Temp";$env:LOCALAPPDATA="$root\local";$env:APPDATA="$root\roaming"
$cache="$env:APPDATA\Codex\web\Codex\Default\Code Cache\js"
$logs="$env:LOCALAPPDATA\Codex\Logs"
$project="$root\.codex\worktrees\project"
$chat="$root\.codex\sessions\test.jsonl"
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
function Get-Process {param($Name,$ErrorAction) if($global:busy){'Codex'}}
function Read-Host {param($Prompt)
 if($Prompt -like '*Back up every*'){return 'y'}
 if($Prompt -like '*Backup number*'){return '1'}
 $global:answer
}
$global:busy=$true
if(!(& ([scriptblock]::Create([IO.File]::ReadAllText($tool))) scan -Plain | Select-String '3 files')){throw 'Inline scan failed'}
if(!(& $tool list -NoWeb -NoLogs -Plain | Select-String 'aaaaaaaaaaaaaaaa_0')){throw 'Code filter failed'}
if(!(& $tool scan -NoCode -NoLogs -NoWeb -Plain | Select-String 'eligible    0 files')){throw 'Empty selection failed'}
try{& $tool auto -Plain | Out-Null;throw "Did not block"}catch{if($_.Exception.Message -notlike 'Close Codex*'){throw}}
$global:busy=$false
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
& $tool restore -Plain
if(!(Test-Path $c) -or !(Test-Path $web)){throw 'Cleanup restore failed'}
$cfg="$root\.codex\config.toml"
$db="$root\.codex\state_5.sqlite"
$personal="$root\.codex\skills\mine\SKILL.md"
$other="$root\Documents\Codex\my-project\app.js"
foreach($p in $cfg,$db,$personal,$other){$null=New-Item -Path $p -Force -ItemType File -Value 'saved'}
Start-Sleep -Seconds 1
$global:answer='RESET'
& $tool reset -Plain
if((Test-Path $chat) -or (Test-Path $db) -or !(Test-Path $cfg) -or !(Test-Path $personal) -or !(Test-Path $project) -or !(Test-Path $other)){throw 'Reset bounds failed'}
if([IO.File]::ReadAllText($cfg) -ne 'saved'){throw 'Config changed in reset'}
[IO.File]::WriteAllText($cfg,'new config')
[IO.File]::WriteAllText($db,'new')
[IO.File]::WriteAllText("$db-wal",'new WAL')
$global:answer='RESTORE'
& $tool restore -Plain
if([IO.File]::ReadAllText($cfg) -ne 'new config'){throw 'Config changed in restore'}
if([IO.File]::ReadAllText($db) -ne 'saved' -or !(Test-Path $chat) -or (Test-Path "$db-wal")){throw 'Reset restore failed'}
'PASS'
