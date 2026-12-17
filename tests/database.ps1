# Windows SQLite integration tests. Restrict changes to a synthetic home in this process.
$ErrorActionPreference='Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$source=[IO.File]::ReadAllText((Resolve-Path codex-cleaner.ps1))
$root=Join-Path $PWD ('.fixtures\db # %23 '+[char]0x646+' '+[guid]::NewGuid().ToString())
$env:USERPROFILE=$root
$env:CODEX_HOME="$root\.codex"
$env:LOCALAPPDATA="$root\local"
$env:APPDATA="$root\roaming"
$env:TEMP="$root\local\Temp"
$env:CODEX_SQLITE_HOME=''
$null=New-Item -ItemType Directory -Path "$env:CODEX_HOME\sqlite",$env:TEMP,$env:APPDATA -Force
$env:PATH="$env:SystemRoot\System32;$env:SystemRoot"
if(Get-Command node.exe -ErrorAction SilentlyContinue){throw 'Expected an environment without Node.js'}
function Get-Process {param($Name,$ErrorAction)}
function Read-Host {param($Prompt)
 if($Prompt -match 'Back up .*\[Y/n\]'){return $script:backupChoice}
 if($Prompt -like '*Type COMPACT*'){return 'COMPACT'}
 if($Prompt -like '*Type RESET*'){return 'RESET'}
 if($Prompt -like '*Backup number*'){return '1'}
 if($Prompt -like '*Type RESTORE*'){return 'RESTORE'}
 throw "Unexpected prompt $Prompt"
}
# Only substitute the OS home check and the schema hash of the small fixture.
$source=$source -replace '(?s) if\(\$env:USERPROFILE -ne .*? foreach\(\$path in \$web,\$logs\)', ' foreach($path in $web,$logs)'
$production=[scriptblock]::Create($source)
$source=$source.Replace('b14713a82a9bd823d76ddc8d954a25243cf440cf729e6e02318babaaeaccec50','ec74a7c0aa52b376ebf46ab4cab28478b6c6c6755277e3f56aa0498a230b0e7c')
$tool=[scriptblock]::Create($source)
$file=Join-Path $env:CODEX_HOME 'logs_2.sqlite'
$marker=Join-Path $env:CODEX_HOME '.sqlite-maintenance.lock'
[IO.File]::WriteAllText($marker,'')
& $tool check -Plain
[IO.File]::WriteAllBytes($file,[byte[]]@())
$db=[CodexCleaner.WindowsSQLite]::new($file,$true)
try{
 if($db.Query('PRAGMA journal_mode=WAL') -ne 'wal'){throw 'Cannot prepare WAL fixture'}
 $null=$db.Query('CREATE TABLE logs(id INTEGER PRIMARY KEY, ts INTEGER)')
 $null=$db.Query("INSERT INTO logs VALUES(1,1),(2,CAST(strftime('%s','now') AS INTEGER))")
}finally{$db.Dispose()}
$original=(Get-FileHash -LiteralPath $file).Hash
function Assert-Blocked($Tool,$Mode,$Pattern){
 try{& $Tool $Mode -Plain | Out-Null;throw "Did not block $Mode"}
 catch{if($_.Exception.Message -notlike $Pattern){throw}}
 if((Get-FileHash -LiteralPath $file).Hash -ne $original){throw 'Changed original on failed verification'}
}
Assert-Blocked $production 'database' '*Unexpected SQLite schema*'
& $tool check -Plain
foreach($name in '.sqlite-maintenance.lock.bak','sqlite\.sqlite-maintenance.lock','unexpected.sqlite','logs_2.sqlite-shm','logs_2.sqlite-journal','logs_2.sqlite-wal'){
 $unknown=Join-Path $env:CODEX_HOME $name
 [IO.File]::WriteAllText($unknown,'')
 Assert-Blocked $tool 'check' '*Unknown database or SQLite sidecar*'
 if($name -eq 'logs_2.sqlite-wal'){Assert-Blocked $tool 'database' '*Unknown database or SQLite sidecar*'}
 [IO.File]::Delete($unknown)
}
[IO.File]::Delete($marker)
$null=[IO.Directory]::CreateDirectory($marker)
Assert-Blocked $tool 'check' '*Unexpected maintenance marker*'
[IO.Directory]::Delete($marker)
[IO.File]::WriteAllText($marker,'')
if((Get-ChildItem -LiteralPath $env:CODEX_HOME -Filter 'logs_2.sqlite-*' -Force)){throw 'Read-only check created sidecars'}
foreach($script:backupChoice in 'Y','N'){
 $log=& $tool database -Plain 6>&1 | Out-String
 if($log -notlike '*1 diagnostic rows*compacted and verified*'){throw $log}
 # Reopen normally to check the persisted journal mode. Immutable connections omit WAL handling.
 $db=[CodexCleaner.WindowsSQLite]::new($file,$true)
 try{
  if($db.Query('PRAGMA journal_mode') -ne 'wal'){throw 'Changed journal mode'}
  if($db.Query('SELECT group_concat(id) FROM logs') -ne '2'){throw 'Unexpected surviving log rows'}
 }finally{$db.Dispose()}
 $copies=@(Get-ChildItem -LiteralPath "$root\.codex-cleaner-backups" -Recurse -Filter '0.bin')
 if($copies.Count -ne 1 -or (Get-FileHash -LiteralPath $copies[0].FullName).Hash -ne $original){throw 'Wrong backup'}
 if($script:backupChoice -eq 'Y'){[IO.File]::Copy($copies[0].FullName,$file,$true)}
}
if(!(Test-Path -LiteralPath $marker) -or (Get-Item -LiteralPath $marker).Length){throw 'Changed maintenance marker'}
if(Get-ChildItem -LiteralPath $env:CODEX_HOME -Filter '*.tmp*' -Force){throw 'Staged copy remains'}
# Round-trip an actual SQLite file when there is no live database left to inspect.
$script:backupChoice='Y'
$before=(Get-FileHash -LiteralPath $file).Hash
Start-Sleep -Seconds 1
& $tool reset -Plain | Out-Null
if((Test-Path -LiteralPath $file) -or !(Test-Path -LiteralPath $marker)){throw 'Wrong reset scope'}
& $tool restore -Plain | Out-Null
if((Get-FileHash -LiteralPath $file).Hash -ne $before){throw 'Restored SQLite file differs'}
& $tool check -Plain
'PASS Windows SQLite schema, sidecars, WAL, compaction, reset and restore without Node.js'
