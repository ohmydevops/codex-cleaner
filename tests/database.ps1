# Windows SQLite integration tests. Restrict changes to a synthetic home in this process.
$ErrorActionPreference='Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$source=[IO.File]::ReadAllText((Resolve-Path codex-cleaner.ps1))
$root=Join-Path $PWD ('.fixtures\db # %23 '+[char]0x646+' '+[guid]::NewGuid().ToString('N').Substring(0,16))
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
$script:taskChoice='K'
function Read-Host {param($Prompt)
 if($Prompt -match 'Automations \[K/d\]'){return $script:taskChoice}
 if($Prompt -match 'Back up .*\[Y/n\]'){return $script:backupChoice}
 if($Prompt -like '*Type COMPACT*'){return 'COMPACT'}
 if($Prompt -like '*Type RESET*'){if($script:cancel){return 'cancel'};return 'RESET'}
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
$db=[CodexCleaner.WindowsSQLiteV3]::new($file,$true)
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
foreach($name in '.sqlite-maintenance.lock.bak','sqlite\.sqlite-maintenance.lock','unexpected.sqlite','logs_2.sqlite-journal'){
 $unknown=Join-Path $env:CODEX_HOME $name
 [IO.File]::WriteAllText($unknown,'')
 Assert-Blocked $tool 'check' '*Unknown database or SQLite sidecar*'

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
 $db=[CodexCleaner.WindowsSQLiteV3]::new($file,$true)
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
# Round-trip a SQLite backup after clearing its rows.
$script:backupChoice='Y'
$before=(Get-FileHash -LiteralPath $file).Hash
Start-Sleep -Seconds 1
& $tool reset -Plain | Out-Null
if(!(Test-Path -LiteralPath $file) -or !(Test-Path -LiteralPath $marker)){throw 'Wrong reset scope'}
$db=[CodexCleaner.WindowsSQLiteV3]::new($file,$false)
try{if($db.Query('SELECT count(*) FROM logs') -ne '0'){throw 'Log data survived reset'}}finally{$db.Dispose()}
$script:backupChoice='N'
& $tool restore -Plain | Out-Null
if((Get-FileHash -LiteralPath $file).Hash -ne $before){throw 'Restored SQLite file differs'}
& $tool check -Plain
'PASS Windows SQLite schema, sidecars, WAL, compaction, reset and restore without Node.js'
# Reproduce an exit leaving a committed row only in WAL, with an expendable SHM index.
$script:backupChoice='Y'
$live=Join-Path $root 'live.sqlite'
[IO.File]::Copy($file,$live)
$db=[CodexCleaner.WindowsSQLiteV3]::new($live,$true)
try{
 $null=$db.Query('PRAGMA wal_autocheckpoint=0')
 $null=$db.Query('INSERT INTO logs VALUES(3,123)')
 foreach($suffix in '','-wal','-shm'){[IO.File]::Copy($live+$suffix,$file+$suffix,$true)}
}finally{$db.Dispose()}
$original=(Get-FileHash -LiteralPath $file).Hash
$walBefore=(Get-FileHash -LiteralPath "$file-wal").Hash
$orphan=Join-Path $env:CODEX_HOME 'goals_1.sqlite-shm'
[IO.File]::WriteAllBytes($orphan,[byte[]]::new(32768))
Assert-Blocked $tool check '*Orphan SQLite*'
[IO.File]::Delete($orphan)
$valid=[IO.File]::ReadAllBytes("$file-wal")
$damaged=$valid.Clone()
$damaged[32+16]=$damaged[32+16] -bxor 1
[IO.File]::WriteAllBytes("$file-wal",$damaged)
Assert-Blocked $tool check '*No valid WAL frames*'
[IO.File]::WriteAllBytes("$file-wal",$valid)
$held=[IO.File]::Open("$file-shm",'Open','Read','ReadWrite')
try{Assert-Blocked $tool check '*Database busy*'}finally{$held.Dispose()}
& $tool check -Plain
# Even the exact reset confirmation must never checkpoint WAL or create a backup during rehearsal.
$auth=Join-Path $env:CODEX_HOME 'auth.json'
[IO.File]::WriteAllText($auth,'test-login')
$beforeTrial=@(Get-ChildItem $root -Force -File -Recurse | Sort-Object FullName | ForEach-Object {"$($_.FullName) $((Get-FileHash -LiteralPath $_.FullName).Hash) $($_.LastWriteTimeUtc.Ticks)"})
$trial=& $tool simulate -Plain 6>&1 | Out-String
if($trial -notmatch 'Dry run complete' -or $trial -notmatch 'sign-in file \(auth\.json\) is deleted without a backup' -or $trial -notmatch 'DRY RUN [|] Clear history' -or $trial -notmatch 'DRY RUN [|] Backup 1/1'){throw 'Missing simulation steps'}
$afterTrial=@(Get-ChildItem $root -Force -File -Recurse | Sort-Object FullName | ForEach-Object {"$($_.FullName) $((Get-FileHash -LiteralPath $_.FullName).Hash) $($_.LastWriteTimeUtc.Ticks)"})
if(Compare-Object $beforeTrial $afterTrial){throw 'Simulation changed fixture files'}
$script:cancel=$true
try{& $tool reset -Plain | Out-Null}finally{$script:cancel=$false}
if((Get-FileHash -LiteralPath $file).Hash -ne $original -or (Get-FileHash -LiteralPath "$file-wal").Hash -ne $walBefore){throw 'Cancelled reset modified database or WAL'}
Start-Sleep -Seconds 1
& $tool reset -Plain | Out-Null
if(!(Test-Path -LiteralPath $file) -or (Test-Path -LiteralPath "$file-wal") -or (Test-Path -LiteralPath "$file-shm")){throw 'Wrong post-reset WAL state'}
$db=[CodexCleaner.WindowsSQLiteV3]::new($file,$false)
try{if($db.Query('SELECT count(*) FROM logs') -ne '0'){throw 'Did not clear WAL-backed logs'}}finally{$db.Dispose()}
$script:backupChoice='N'
& $tool restore -Plain | Out-Null
$db=[CodexCleaner.WindowsSQLiteV3]::new($file,$false)
try{if($db.Query('SELECT count(*) FROM logs WHERE id=3 AND ts=123') -ne '1'){throw 'Committed WAL data lost'}}finally{$db.Dispose()}
# Valid leftover shared memory with a zero-byte WAL must also pass.
[IO.File]::WriteAllBytes("$file-shm",[byte[]]::new(32768))
[IO.File]::WriteAllBytes("$file-wal",[byte[]]::new(0))
& $tool check -Plain
& $tool reset -Plain | Out-Null
if(!(Test-Path -LiteralPath $file) -or (Test-Path -LiteralPath "$file-wal") -or (Test-Path -LiteralPath "$file-shm")){throw 'Empty WAL reset failed'}
'PASS busy locks, cancel, empty WAL, committed WAL data, backup and recovery'
# Known settings and project rows share stores with chat data. Use a small, pinned test schema.
$desktop=Join-Path $env:CODEX_HOME 'sqlite\codex.db'
$thread='11111111-2222-3333-4444-555555555555'
$stale='aaaaaaaa-2222-3333-4444-555555555555'
$fileOnly='cccccccc-2222-3333-4444-555555555555'
$remote='bbbbbbbb-2222-3333-4444-555555555555'
$maps=@('heartbeat-thread-permissions-by-id','electron-owner-value:thread-projectless-output-directories:fixture','electron-owner-value:thread-workspace-root-hints:fixture')
$migration='electron-owner-value:app-server-projects-migration-by-host:fixture'
$homeKey='local:'+$env:CODEX_HOME
function Assert-ThreadSettings($Db,[bool]$Keep){
 foreach($key in $maps){
  $obj=ConvertFrom-Json -InputObject ($Db.Query("SELECT value FROM settings WHERE key='$key'"))
  if($obj.$stale -or $obj.$fileOnly -or [bool]$obj.$thread -ne $Keep -or $obj.$remote.ok -ne $true -or $obj.theme -ne 'dark'){throw "Incorrect map $key"}
 }
 $obj=ConvertFrom-Json -InputObject ($Db.Query("SELECT value FROM settings WHERE key='$migration'"))
 $expected=if($Keep){"$thread,$remote"}else{$remote}
 if(($obj.$homeKey.pendingThreadAssignmentIds -join ',') -ne $expected -or
    $obj.$homeKey.projectsMigrated -ne $true -or $obj.$homeKey.unknown[0] -ne $stale -or
    $obj.('remote:'+$env:CODEX_HOME).pendingThreadAssignmentIds[0] -ne $stale -or
    $obj.($homeKey+'-other').pendingThreadAssignmentIds[0] -ne $stale){throw 'Incorrect desktop migration assignments'}
 if(($obj.local.ids -join ',') -ne $expected -or $obj.remote.ids[0] -ne $stale -or $obj.local.refs.$stale -or $obj.local.refs.$remote -ne 'ok'){throw 'Incorrect migration metadata'}
 if($Db.Query("SELECT count(*) FROM settings WHERE key GLOB 'search-mcp-context:*'") -ne (1+[int]$Keep) -or
    $Db.Query("SELECT count(*) FROM settings WHERE key GLOB 'search-mcp-context:*remote*'") -ne 1 -or
    $Db.Query("SELECT count(*) FROM settings WHERE key='unrelated' AND value='$stale'") -ne 1 -or
    $Db.Query("SELECT count(*) FROM settings WHERE key='electron-owner-value:thread-workspace-root-hints:unknown' AND value='bad'") -ne 1){throw 'Unexpected search or unrelated settings'}
}
$task=Join-Path $env:CODEX_HOME 'automations\a\automation.toml'
$rollout=Join-Path $env:CODEX_HOME "sessions\2026\01\02\rollout-2026-01-02T00-00-00-$thread.jsonl"
$branch=$rollout.Replace('.jsonl','_22222222-3333-4444-5555-666666666666.jsonl.zst')
$null=New-Item -ItemType File -Path $task,$rollout,$branch -Force
[IO.File]::WriteAllLines($task,@('kind = "heartbeat"','status = "ACTIVE"','rrule = "FREQ=HOURLY;INTERVAL=1"',('target_thread_id = "'+$thread+'"'),'prompt = "private-example"'))
$archiveOnly=Join-Path $env:CODEX_HOME "archived_sessions\rollout-2026-01-02T00-00-00-$fileOnly.jsonl.zst"
$null=New-Item -ItemType File -Path $archiveOnly -Force
$taskHash=(Get-FileHash -LiteralPath $task).Hash
$prefs=Join-Path $env:CODEX_HOME '.codex-global-state.json'
$json='{"local-projects":{"p":{"name":"Design","rootPaths":["C:\\Projects"]}},"project-order":["p"],"project-appearances":{"p":"pink"},"thread-project-assignments":{"t":"p"},"electron-persisted-atom-state":{"prompt-history":["secret"],"theme":"dark"}}'
foreach($p in $prefs,"$prefs.bak"){[IO.File]::WriteAllText($p,$json)}
[IO.File]::WriteAllBytes($desktop,[byte[]]::new(0))
$db=[CodexCleaner.WindowsSQLiteV3]::new($desktop,$true)
try{
 foreach($sql in @(
  'PRAGMA user_version=34','PRAGMA journal_mode=WAL',
  'CREATE TABLE projects(id TEXT PRIMARY KEY, name TEXT, position INTEGER)',
  'CREATE TABLE project_roots(project_id TEXT REFERENCES projects(id) ON DELETE CASCADE,path TEXT)',
  'CREATE TABLE settings(key TEXT PRIMARY KEY,value TEXT)',
  'CREATE TABLE thread_items(thread_id TEXT, item TEXT)',
  "INSERT INTO thread_items VALUES('$thread','keep'),('other','drop')",
  'CREATE TABLE automations(id TEXT PRIMARY KEY, name TEXT, project_id TEXT, status TEXT, rrule TEXT, target_thread_id TEXT)',
  'CREATE TABLE automation_runs(id INTEGER PRIMARY KEY AUTOINCREMENT, automation_id TEXT REFERENCES automations(id))',
  'CREATE TABLE codex_schema_migrations(version INTEGER)','CREATE TABLE threads(id TEXT PRIMARY KEY, name TEXT, cwd TEXT)',
  'CREATE INDEX by_position ON projects(position)',
  "INSERT INTO projects VALUES('p','Design',2)","INSERT INTO project_roots VALUES('p','C:\Projects')",
  "INSERT INTO settings VALUES('prompt-history','secret'),('thread-project-assignments','secret'),('theme','dark'),('project-order','p')",
  "INSERT INTO automations VALUES('a','Hourly check','p','ACTIVE','FREQ=HOURLY;INTERVAL=1','$thread')","INSERT INTO automation_runs(automation_id) VALUES('a')",
  'INSERT INTO codex_schema_migrations VALUES(34)',"INSERT INTO threads VALUES('$thread','My chat',''),('other','Unrelated','')"
 )){$null=$db.Query($sql)}
 foreach($key in $maps){
  $map='{"'+$fileOnly+'":"file","'+$thread+'":"keep","'+$stale+'":"drop","'+$remote+'":{"ok":true},"theme":"dark"}'
  $null=$db.Query("INSERT INTO settings VALUES('$key','$map')")
 }
 $value='{"remote":{"ids":["'+$stale+'"]},"local":{"ids":["'+$stale+'","'+$thread+'","'+$stale+'","'+$remote+'"],"refs":{"'+$stale+'":"drop","'+$remote+'":"ok"}}}'
 $hosts=ConvertFrom-Json $value
 $hosts | Add-Member NoteProperty $homeKey @{
  version=1;projectsMigrated=$true;threadAssignmentsMigrated=$false
  pendingThreadAssignmentIds=@($stale,$thread,$fileOnly,$stale,$remote);unknown=@($stale)
 }
 foreach($key in ('remote:'+$env:CODEX_HOME),($homeKey+'-other')){
  $hosts | Add-Member NoteProperty $key @{pendingThreadAssignmentIds=@($stale)}
 }
 $null=$db.Scalar("INSERT INTO settings VALUES('$migration',?1),('unrelated','$stale'),('electron-owner-value:thread-workspace-root-hints:unknown','bad')",0,($hosts | ConvertTo-Json -Depth 6 -Compress))
 foreach($pair in @("local,$thread","local,$stale","remote,$remote")){
  $key='search-mcp-context:'+ (ConvertTo-Json -InputObject ($pair.Split(',')) -Compress)
  $null=$db.Query("INSERT INTO settings VALUES('$key','{}')")
 }
 $metadata=$db.Query("SELECT json_group_array(json_object('type',type,'name',name,'tbl_name',tbl_name,'sql',sql)) FROM (SELECT * FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name)")
 $sha=[Security.Cryptography.SHA256]::Create()
 try{$fingerprint=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($metadata))).Replace('-','')}finally{$sha.Dispose()}
}finally{$db.Dispose()}
$fixture=[scriptblock]::Create($source.Replace('9fbd0885fce7017cf84d3c2fad3034105a2fefab1263dd8cf1be8590e2997270',$fingerprint))
[IO.File]::WriteAllBytes("$desktop-shm",[byte[]]::new(32768))
$script:backupChoice='N'
$original=(Get-FileHash -LiteralPath $file).Hash
[IO.File]::WriteAllText("$prefs.bak",'bad')
Assert-Blocked $fixture reset '*0 of *state files updated*'
if([IO.File]::ReadAllText($prefs) -ne $json){throw 'Partial JSON update'}
[IO.File]::WriteAllText("$prefs.bak",$json)
$index=Join-Path $env:CODEX_HOME 'session_index.jsonl'
[IO.File]::WriteAllLines($index,@(('{"id":"'+$thread+'","thread_name":"My chat"}'),'{"id":"other","thread_name":"Other"}'))
$trial=& $fixture simulate -Plain | Out-String
if(!(Test-Path -LiteralPath $rollout)){throw 'Simulation deleted a scheduled chat'}
$script:taskChoice='q'
if((& $fixture reset -Plain | Out-String) -notmatch 'Cancelled' -or !(Test-Path $rollout)){throw 'Task cancel failed'}
$script:taskChoice='K'
$real=& $fixture reset -Plain | Out-String
foreach($screen in $trial,$real){
 if($screen -notmatch 'Local automations: 1' -or $screen -notmatch 'Hourly check' -or $screen -notmatch 'Chat: My chat' -or $screen -match 'private-example'){throw 'Missing or unsafe scheduled task warning'}
}
if(!(Test-Path -LiteralPath $branch)){throw 'Lost a dual-ID rollout linked to a retained automation'}
if(Test-Path -LiteralPath $archiveOnly){throw 'Unlinked archive retained'}
if((Get-FileHash -LiteralPath $task).Hash -ne $taskHash -or !(Test-Path -LiteralPath $rollout) -or [IO.File]::ReadAllText($index) -match 'Other'){throw 'Wrong task or chat retention'}
& $fixture check -Plain
foreach($p in $prefs,"$prefs.bak"){
 $raw=[IO.File]::ReadAllText($p)
 $obj=ConvertFrom-Json -InputObject $raw
 if($raw -match 'secret|thread-project-assignments' -or $obj.'electron-persisted-atom-state'.theme -ne 'dark' -or
  $obj.'local-projects'.p.name -ne 'Design' -or $obj.'project-order'[0] -ne 'p' -or $obj.'project-appearances'.p -ne 'pink'){throw 'Preferences reset incorrectly'}
}
$db=[CodexCleaner.WindowsSQLiteV3]::new($desktop,$false)
try{
 Assert-ThreadSettings $db $true
 if($db.Query("SELECT count(*) FROM projects p JOIN project_roots r ON r.project_id=p.id JOIN automations a ON a.project_id=p.id WHERE p.name='Design' AND p.position=2 AND r.path='C:\Projects'") -ne '1' -or
    $db.Query("SELECT count(*) FROM automations WHERE status='ACTIVE' AND rrule='FREQ=HOURLY;INTERVAL=1' AND target_thread_id='$thread'") -ne '1' -or
    $db.Query('SELECT version FROM codex_schema_migrations') -ne '34' -or
    $db.Query("SELECT count(*) FROM settings WHERE value IN ('dark','p')") -ne '2' -or
    $db.Query("SELECT count(*) FROM settings WHERE value='secret'") -ne '0' -or
    $db.Query('SELECT item FROM thread_items') -ne 'keep' -or
    $db.Query('SELECT count(*) FROM threads') -ne '1' -or $db.Query("SELECT id FROM threads") -ne $thread -or $db.Query('SELECT count(*) FROM automation_runs') -ne '0'){throw 'Reset violated retention policy'}
}finally{$db.Dispose()}
'PASS retained project structure, settings, automations, migrations and cleared chat data'
$script:taskChoice='D'
$script:backupChoice='Y'
$extra=Join-Path $env:CODEX_HOME 'automations\b\automation.toml'
$note=Join-Path (Split-Path $extra) 'notes.txt'
$null=New-Item -ItemType File -Path $extra,$note -Force
[IO.File]::WriteAllText($extra,'status = "PAUSED"')
[IO.File]::WriteAllText($note,'preserve')
$deleted=& $fixture reset -Plain | Out-String
if((Test-Path (Split-Path $task)) -or (Test-Path $extra) -or [IO.File]::ReadAllText($note) -ne 'preserve'){throw 'Incorrect automation directory cleanup'}
if($deleted -notmatch 'Delete all automations' -or (Test-Path $task) -or (Test-Path $rollout) -or (Test-Path $index)){throw 'Delete choice failed'}
$db=[CodexCleaner.WindowsSQLiteV3]::new($desktop,$false)
try{
 Assert-ThreadSettings $db $false
 if($db.Query('SELECT count(*) FROM automations') -ne '0' -or $db.Query('SELECT count(*) FROM threads') -ne '0' -or $db.Query('SELECT count(*) FROM projects') -ne '1'){throw 'Database task deletion failed'}
}finally{$db.Dispose()}
& $fixture restore -Plain | Out-Null
$db=[CodexCleaner.WindowsSQLiteV3]::new($desktop,$false)
try{Assert-ThreadSettings $db $true}finally{$db.Dispose()}
'PASS local thread metadata, remote settings and empty automation directory cleanup'
if((Get-FileHash $task).Hash -ne $taskHash -or !(Test-Path $rollout)){throw 'Restore task failed'}
'PASS delete tasks, keep projects, restore definitions'
# Read a live WAL, prefer explicit names and never expose the first user message.
$state=Join-Path $env:CODEX_HOME 'state_5.sqlite'
[IO.File]::WriteAllBytes($state,[byte[]]::new(0))
$db=[CodexCleaner.WindowsSQLiteV3]::new($state,$true)
try{
 $null=$db.Query('PRAGMA journal_mode=WAL')
 $null=$db.Query('CREATE TABLE threads(id TEXT, name TEXT, title TEXT, updated_at INTEGER, archived INTEGER, source TEXT, is_pinned INTEGER)')
 $null=$db.Query("INSERT INTO threads VALUES('t','Local name','private-message',123,0,'vscode',1),('s',NULL,'private-message',123,0,'subagent',0)")
 $null=$db.Query('CREATE TABLE projects(id TEXT, name TEXT)')
 $null=$db.Query("INSERT INTO projects VALUES('p','Design'),('other','Design')")
 [IO.File]::WriteAllText($prefs,'{"local-projects":{"old":{"name":"Old design"}},"app-server-project-id-by-legacy-project-id-by-host":{"local":{"old":"p"}}}')
 $null=$db.Query("INSERT INTO threads VALUES('a1','Guardian review','private-message',1800000000,0,'subagent',0),('a2','Guardian review','private-message',1800000100,0,'subagent',0)")
 function Get-LiveWalHash {
  $stream=[IO.File]::Open("$state-wal",'Open','Read','ReadWrite')
  try{(Get-FileHash -InputStream $stream).Hash}finally{$stream.Dispose()}
 }
 $hash=Get-LiveWalHash
 $tour=& $fixture inside -Plain | Out-String
 if($tour -notmatch 'threads +1 chat' -or $tour -match 'private-message|thread_history_1.sqlite'){throw "Unexpected schema tour $tour"}
 $list=& $fixture chats -Plain | Out-String
 if($list -notmatch '\[Pinned\] Local name' -or $list -notmatch 'Agent tasks \(3\)' -or $list -notmatch 'Projects \(2\)' -or $list -notmatch 'Design  \[other\]' -or $list -match 'Old design' -or $list -match 'private-message|private-example'){throw 'Incorrect local names'}
 if($list -notmatch '2027-\d\d-\d\d  Guardian review  \[a1\]' -or $list -notmatch 'Guardian review  \[a2\]'){throw 'Ambiguous task names or missing dates'}
 if((Get-LiveWalHash) -ne $hash){throw 'Catalog modified WAL'}
}finally{$db.Dispose()}
'PASS live read-only catalog, projects and title privacy'
