# Codex Cleaner | Windows PowerShell 5.1+ | no modules required
[CmdletBinding()]
param(
 [ValidateSet('scan','list','clean','auto','help','menu','panel','reset','restore','paths','check','database','dry-run')][string]$Mode='menu',
 [ValidateRange(1,3650)][int]$Days=30,
 [switch]$Interactive, [switch]$NoWeb, [switch]$NoCode, [switch]$NoLogs,
 [switch]$Clipboard, [switch]$Top, [switch]$Plain
)
$ErrorActionPreference='Stop'
if ($Mode -eq 'help') {
@'
  CODEX CLEANER  /  Windows
  .\codex-cleaner.ps1 [scan|list|clean|auto] [-Days 30] [-Clipboard] [-Top] [-Plain]

  menu    Interactive dashboard (default in a terminal)
  scan    Storage report only
  list    Preview all eligible paths
  clean   Preview, then type DELETE to remove those files permanently
  auto    Unattended cache + desktop logs only, minimum age 30 days
  paths   Show detected storage locations
  dry-run Simulate a full reset without writing files
  check   Verify local storage and SQLite compatibility
  database  Compact diagnostic logs with an optional backup
  reset   Reset local Codex data after a separate confirmation
  restore Verify a backup and restore its original paths
  -NoWeb      Skip browser cache
  -NoCode     Skip compiled browser code cache
  -NoLogs     Skip desktop logs
  -Clipboard  Check old pasted PNGs for local references before manual review.
  -Top        Show the five largest local session files
  -Plain      No colors. Sizes are logical, in decimal units.
'@
 return
}
if ($Mode -eq 'menu' -and ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected)){$Mode='scan'}
if ($Mode -eq 'auto' -and ($Clipboard -or $Days -lt 30)) {throw 'Auto requires 30+ days and excludes clipboard files.'}
if (!$env:LOCALAPPDATA -or !$env:APPDATA -or !$env:USERPROFILE) {throw 'Use the Bash edition on macOS and Linux.'}
$color = !$Plain -and !$env:NO_COLOR -and ![Console]::IsOutputRedirected
function Show-Line([string]$Message,[string]$Tint='Gray'){
 if($color -and $Message -match '^  (.{23})  ([#.]{16})  (.+)$'){
  Write-Host ('  '+$Matches[1]+'  ') -NoNewline -ForegroundColor White
  Write-Host ($Matches[2].Replace('#',[char]9642).Replace('.',[char]183)) -NoNewline -ForegroundColor Cyan
  Write-Host ('  '+$Matches[3]) -ForegroundColor $Tint
 }elseif($color){Write-Host $Message -ForegroundColor $Tint}else{Write-Output $Message}
}
function Format-Size([double]$Value){
 $u=0
 while($Value -ge 1000 -and $u -lt 4){$u++; $Value/=1000}
 '{0:0.##} {1}' -f $Value,@('B','KB','MB','GB','TB')[$u]
}
function Test-Physical([string]$Path){
 try{
  $p=[IO.Path]::GetFullPath($Path)
  while($p){
   if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){return $false}
   $p=[IO.Path]::GetDirectoryName($p)
  }
  return $true
 }catch{return $false}
}
function Test-Open {return [bool](Get-Process -ErrorAction Stop | Where-Object {$_.ProcessName -in 'Codex','codex-desktop','codex-app','codex-app-server'})}
$base=if($env:CODEX_HOME){$env:CODEX_HOME}else{Join-Path $env:USERPROFILE '.codex'}
$web=Join-Path $env:APPDATA 'Codex\web\Codex'
$logs=Join-Path $env:LOCALAPPDATA 'Codex\Logs'
$vault=Join-Path $env:USERPROFILE '.codex-cleaner-backups'
$defaultHome=Join-Path $env:USERPROFILE '.codex'
$custom=($base -ne $defaultHome -or !!$env:CODEX_SQLITE_HOME)
$config=Join-Path $base 'config.toml'
if((Test-Path -LiteralPath $config) -and (!(Test-Physical $config) -or (Select-String -LiteralPath $config -Pattern '^\s*(sqlite_home|log_dir)\s*=' -Quiet))){$custom=$true}
$rootFiles='^(\.codex-global-state\.json(\.bak)?|auth\.json|auth\.json\.lock|auth\.lock|cap_sid|installation_id|models_cache\.json|history\.jsonl|session_index\.jsonl(\.lock)?|transcription-history\.jsonl|realtime-voice-continuity\.json|version\.json|(\.codex-global-state|[a-z_]+_\d+)\.sqlite(-(wal|shm|journal))?)$'
$chatRoot=Join-Path $env:USERPROFILE 'Documents\Codex'
$activePaths=@($PWD.Path,$PSScriptRoot)
function Test-ChatFile([string]$Path){
 if(!$Path.StartsWith($chatRoot+'\',[StringComparison]::OrdinalIgnoreCase)){return $false}
 $parts=$Path.Substring($chatRoot.Length+1).Split('\')
 if($parts.Count -lt 4 -or $parts[0] -notmatch '^\d{4}-\d\d-\d\d$' -or $parts[1] -notmatch '^[\p{L}\p{N}_-]+$' -or $parts[2] -notin 'work','outputs'){return $false}
 $folder="$chatRoot\$($parts[0])\$($parts[1])\"
 foreach($a in $activePaths){if($a -and ($a+'\').StartsWith($folder,[StringComparison]::OrdinalIgnoreCase)){return $false}}
 return $true
}
$groups=@('sessions','archived_sessions','sqlite','cache','dictation-history','memories')
function Test-Target([string]$Path,[bool]$Full,[hashtable]$ScanDirs=$null){
 if([IO.Path]::GetFileName($Path) -eq 'config.toml'){return $false}
 if([IO.Path]::GetFileName($Path) -eq 'auth.json' -and $Path -ne "$base\auth.json"){return $false}
 if(![IO.Path]::IsPathRooted($Path) -or [IO.Path]::GetFullPath($Path) -cne $Path -or $Path.Substring(2).Contains(':') -or $Path -match '\\(\.git|worktrees|archived_worktrees)(\\|$)'){return $false}
 # Only the read-only planning pass shares parent checks between siblings.
 # Backup, removal and restore always walk the live path again.
 $parent=$dir=[IO.Path]::GetDirectoryName($Path)
 while($dir -and $dir -ne $env:USERPROFILE){
  if($null -ne $ScanDirs -and $ScanDirs.ContainsKey($dir)){break}
  if([IO.Directory]::Exists($dir) -and (([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) -or [IO.Directory]::Exists($dir+'\.git') -or [IO.File]::Exists($dir+'\.git') -or ([IO.File]::Exists($dir+'\HEAD') -and [IO.Directory]::Exists($dir+'\objects') -and [IO.Directory]::Exists($dir+'\refs')))){return $false}
  $dir=[IO.Path]::GetDirectoryName($dir)
 }
 if($null -ne $ScanDirs){$ScanDirs[$parent]=$true}
 if($Full -and $Path.StartsWith($chatRoot+'\',[StringComparison]::OrdinalIgnoreCase)){return Test-ChatFile $Path}
 if($Path.StartsWith($web+'\',[StringComparison]::OrdinalIgnoreCase)){
  return $Path.Substring($web.Length+1) -match '^(Default\\(Partitions\\[a-z0-9%._-]+\\)?)?(Cache\\Cache_Data|Code Cache\\(js|wasm))\\[a-f0-9]{16}_[01]$'
 }
 if($Path.StartsWith($logs+'\',[StringComparison]::OrdinalIgnoreCase)){return $Path.Substring($logs.Length+1) -match '^(\d{4}\\\d{2}\\\d{2}\\)?codex-desktop-[a-z0-9-]+\.log$'}
 if($env:TEMP -and [IO.Path]::GetDirectoryName($Path) -eq [IO.Path]::GetFullPath($env:TEMP).TrimEnd('\')){return [IO.Path]::GetFileName($Path) -match '^codex-clipboard-[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}\.png$'}
 if($Full -and $base -eq $defaultHome -and $Path.StartsWith($base+'\',[StringComparison]::OrdinalIgnoreCase)){
  $rel=$Path.Substring($base.Length+1)
  if($rel -match '^(sessions|archived_sessions)\\'){return $rel -match '^(sessions\\\d{4}\\\d{2}\\\d{2}|archived_sessions)\\rollout-\d{4}-\d\d-\d\dT\d\d-\d\d-\d\d-[a-f0-9-]{36}\.jsonl(\.zst)?$'}
  if($rel -match '^sqlite\\'){return $rel -match '^sqlite\\codex(-dev)?\.db$'}
  if($rel -match '^cache\\computer-use\\computer-use-app-catalog\\[a-f0-9-]{36}\\(shell-apps|user-assist)\.json$'){return $true}
  if($rel -match '^cache\\'){return $rel -match '^cache\\(codex_apps_server_info|codex_apps_tools|codex_app_directory|computer-use|remote_plugin_catalog)\\([a-f0-9]{16,64}|shell-apps|user-assist)\.json$'}
  if($rel -match '^dictation-history\\'){return $rel -match '^dictation-history\\[a-f0-9]{64}\\(metadata\.json|\d{10}\.chunk)$'}
  return ($rel -eq 'log\codex-tui.log' -or $rel -match $rootFiles)
 }
 return $false
}
$profileId='Windows / Codex local files v2'
function Assert-Profile([string]$Snapshot='-', [string]$Action='check',[bool]$Full=($Mode -in 'menu','check','scan','reset','dry-run','database')){
 if($env:USERPROFILE -ne [Environment]::GetFolderPath('UserProfile') -or
    $env:APPDATA -ne [Environment]::GetFolderPath('ApplicationData') -or
    $env:LOCALAPPDATA -ne [Environment]::GetFolderPath('LocalApplicationData') -or
    !(Test-Physical $env:USERPROFILE)){throw 'Storage paths differ from the supported Windows layout.'}
 foreach($path in $web,$logs){
  if((Test-Path -LiteralPath $path) -and !(Test-Physical $path)){throw "Linked storage path: $path"}
 }
 if(Test-Open){throw 'Close Codex and its CLI.'}
 if(!$Full -and !$Clipboard -and $Mode -ne 'restore'){return}
 if($Full -and $Mode -ne 'database' -and (Test-Path -LiteralPath $chatRoot) -and
   (!(Test-Physical $chatRoot) -or [Environment]::GetFolderPath('MyDocuments') -ne (Split-Path $chatRoot))){throw 'Cannot verify Documents\Codex.'}
 if($custom -or !(Test-Physical $base)){throw 'Cannot verify the default Codex home.'}
 if($Mode -ne 'database' -and ($Clipboard -or $Full -or $Mode -eq 'restore')){
  if(!(Test-Physical $env:TEMP) -or [IO.Path]::GetFullPath($env:TEMP).TrimEnd('\') -ne (Join-Path $env:LOCALAPPDATA 'Temp')){throw 'Unexpected temp directory.'}
 }
 if(!$Full){return}
 $sqlDir=Join-Path $base 'sqlite'
 if((Test-Path -LiteralPath $sqlDir) -and !(Test-Physical $sqlDir)){throw 'Linked SQLite folder.'}
 $dbs=@(Get-ChildItem -LiteralPath $base -Force | Where-Object Name -Match '\.(sqlite|db)($|-)')
 if((Test-Path -LiteralPath $sqlDir)){$dbs+=@(Get-ChildItem -LiteralPath $sqlDir -Force)}
 if(!$dbs.Count -and $Mode -ne 'database'){
  if($Snapshot -eq '-'){return}
  $manifest=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $Snapshot 'manifest.json')))
  $savedDb=$manifest.Files | Where-Object {
   $_.Path.StartsWith($base+'\',[StringComparison]::OrdinalIgnoreCase) -and $_.Path -match '\.(sqlite|db)($|-)'
  } | Select-Object -First 1
  if(!$savedDb){return}
 }
 $node=(Get-Command node.exe -CommandType Application -ErrorAction SilentlyContinue).Source
 if(!$node){throw 'SQLite verification unavailable. Install Node.js with node:sqlite support.'}
 $worker=@'
const fs=require('node:fs'), path=require('node:path'), crypto=require('node:crypto')
const {DatabaseSync}=require('node:sqlite'), {pathToFileURL}=require('node:url')
const [root,snapshot,action,days,scope]=process.argv.slice(2)
const profile={
 '.codex-global-state.sqlite':[1,'6fc4902af8bbfded4face7659bff9e4e189d3ae8c0fa5ae608d5c12383cf7365'],
 'goals_1.sqlite':[0,'758b9c2afe51277993c8637035f4c1e016084d0b674eac3a94bdb231a56619a6'],
 'logs_2.sqlite':[0,'b14713a82a9bd823d76ddc8d954a25243cf440cf729e6e02318babaaeaccec50'],
 'memories_1.sqlite':[0,'06dfc540f9afe74e7e9f7d465d96856e4c2c6f06f44cef390b1275a3aa114583'],
 'queue_1.sqlite':[0,'ea94752cdafcba36bde567df1efe92049576ce073e74d5f71bf052ead0659947'],
 'state_5.sqlite':[0,'7764f4a982fdbb5979d2b64a3962b8258093d9ef11114f1b552a6a3fb815d04f'],
 'thread_history_1.sqlite':[0,'dc42d74ac9c21dd9570d14683aad761967113bc18eccb771a604ee811a4dbd9c'],
 'turn_metadata_1.sqlite':[4096,'8cf027890472354f9b9b95f08a5931be8c9cc936bb769b4a1b6a8bbb2bdfac72'],
 'sqlite/codex-dev.db':[34,'2e9f1605e1c3b05bcd9889117ec1d7cdc2e83044ae25f0a4b3e145e091de26c2'],
 'sqlite/codex.db':[34,'e98f793a14f2022ae5e7ab1aa3cdb88ec9d936fc56bdb04018485e375de47814']
}
function ensure(ok,msg){if(!ok) throw Error(msg)}
function value(db,sql,...args){return Object.values(db.prepare(sql).get(...args))[0]}
function verify(db,name){
 db.exec('PRAGMA trusted_schema=OFF')
 const rows=db.prepare("SELECT type,name,tbl_name,sql FROM sqlite_schema WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name").all()
 const hash=crypto.createHash('sha256').update(JSON.stringify(rows)).digest('hex')
 const [version,expected]=profile[name]
 ensure(value(db,'PRAGMA user_version')===version && hash===expected,'Unexpected SQLite schema in '+name)
}
function inspect(file,name){
 const st=fs.lstatSync(file)
 ensure(st.isFile() && st.nlink===1,'Linked database '+name)
 const db=new DatabaseSync(pathToFileURL(file).href+'?immutable=1',{readOnly:true})
 try{
  verify(db,name)
  if(action!=='check')ensure(value(db,'PRAGMA quick_check')==='ok','Damaged '+name)
  if(name==='logs_2.sqlite'){
   ensure(!value(db,"SELECT count(*) FROM logs WHERE typeof(ts)!='integer' OR ts<=0 OR ts>unixepoch()+86400"),'Unexpected log timestamps')
   return {old:value(db,'SELECT count(*) FROM logs WHERE ts < ?',cutoff),free:value(db,'PRAGMA freelist_count')*value(db,'PRAGMA page_size')}
  }
 }finally{db.close()}
}
const cutoff=Math.floor(Date.now()/1000)-Number(days)*86400
function check(){
 if(snapshot!=='-'){
  const m=JSON.parse(fs.readFileSync(path.join(snapshot,'manifest.json'),'utf8'))
  m.Files.forEach((f,i)=>{
   const rel=path.relative(root,f.Path).split(path.sep).join('/')
   if(rel.startsWith('../') || !/\.(sqlite|db)(-|$)/i.test(rel))return
   ensure(Object.hasOwn(profile,rel),'Unexpected backup database '+rel)
   inspect(path.join(snapshot,i+'.bin'),rel)
  })
 }
 const logsOnly=scope==='database'
 let report
 for(const prefix of ['','sqlite/']){
  const dir=path.join(root,prefix)
  if(prefix && !fs.existsSync(dir))continue
  ensure(fs.lstatSync(dir).isDirectory(),'Missing or linked database directory')
  for(const entry of fs.readdirSync(dir,{withFileTypes:true})){
   const rel=prefix+entry.name
   if(!prefix && !/\.(sqlite|db)($|-)/i.test(rel))continue
   if(logsOnly && !/^logs_2\.sqlite($|-)/.test(rel))continue
   ensure(entry.isFile() && Object.hasOwn(profile,rel),'Unknown database or SQLite sidecar '+rel+' (close Codex)')
   const result=inspect(path.join(root,rel),rel)
   if(result)report=result
  }
 }
 if(logsOnly)ensure(report,'Missing logs_2.sqlite')
 return report
}
function compact(report){
 const name='logs_2.sqlite', file=path.join(root,name)
 const stage=file+'.'+crypto.randomUUID()+'.tmp'
 const digest=p=>crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex')
 const original=digest(file)
 if(snapshot!=='-')ensure(original===digest(path.join(snapshot,'0.bin')),'Original changed since backup')
 ensure(report.old || report.free,'No maintenance needed')
 fs.copyFileSync(file,stage,fs.constants.COPYFILE_EXCL)
 try{
  ensure(digest(stage)===original,'Log database changed')
  const db=new DatabaseSync(stage)
  try{
   verify(db,name)
   const journal=value(db,'PRAGMA journal_mode')
   ensure(['wal','delete'].includes(journal),'Unexpected journal mode')
   db.exec('PRAGMA journal_mode=DELETE')
   const count=value(db,'SELECT count(*) FROM logs')
   const removed=db.prepare('DELETE FROM logs WHERE ts < ?').run(cutoff).changes
   ensure(removed===report.old,'Unexpected log count')
   db.exec('VACUUM')
   ensure(value(db,'PRAGMA journal_mode='+journal)===journal,'Journal mode changed')
   verify(db,name)
   ensure(value(db,'PRAGMA integrity_check')==='ok' && value(db,'SELECT count(*) FROM logs')===count-removed,'Log verification failed')
  }finally{db.close()}
  ensure(digest(file)===original && !['-wal','-shm','-journal'].some(s=>fs.existsSync(file+s)),'Log database is busy')
  fs.renameSync(stage,file)
 }finally{if(fs.existsSync(stage))fs.unlinkSync(stage)}
}
try{
 const report=check()
 if(action==='compact')compact(report)
 console.log(JSON.stringify({ok:true,...report}))
}catch(e){console.log(JSON.stringify({ok:false,error:e.message}))}
'@
 if(Test-Open){throw 'Close Codex and its CLI.'}
 if($Action -ne 'check'){Write-Host '  Checking database integrity...'}
 $result=$worker | & $node --no-warnings - $base $Snapshot $Action $Days $Mode
 if($LASTEXITCODE -ne 0 -or !$result){throw 'SQLite verification unavailable. Node.js with node:sqlite is required.'}
 $status=ConvertFrom-Json -InputObject $result
 if($status.ok -ne $true){throw "Verification failed. $($status.error)"}
 if(Test-Open){throw 'Close Codex and its CLI.'}
 return $status
}
function Show-Step($Label,$Index,$Total,$Path){
 if($Interactive -and ![Console]::IsOutputRedirected){
  if($Index -gt 1 -and $Index -lt $Total -and $progressTimer.ElapsedMilliseconds -lt 80){return}
  $progressTimer.Restart()
  $width=[Math]::Max(20,[Math]::Min(88,[Console]::WindowWidth-2))
  $line="  $Label  $Index/$Total  $([IO.Path]::GetFileName($Path))"
  Write-Host ("`r"+$line.PadRight($width).Substring(0,$width)) -NoNewline -ForegroundColor Cyan
  if($Index -eq $Total){Write-Host ''}
 }else{Show-Line "  [$Label $Index/$Total] $Path"}
}
function Assert-Plan {
 if($state.Incomplete -or $state.Unsafe){throw 'Incomplete scan. No changes allowed.'}
 foreach($item in $plan){
  $f=[IO.FileInfo]::new($item.FullName)
  if(!(Test-Physical $f.FullName) -or !(Test-Target $f.FullName $reset) -or !$f.Exists -or $f.Length -ne $item.Length -or $f.LastWriteTimeUtc -ne $item.LastWriteTimeUtc -or $f.CreationTimeUtc -ne $item.CreationTimeUtc){throw "File changed or unsafe. $f"}
 }
}
function Get-Digest([string]$Path){
 $algo=[Security.Cryptography.SHA256]::Create()
 $inputStream=[IO.File]::OpenRead($Path)
 try{return [BitConverter]::ToString($algo.ComputeHash($inputStream))}finally{$inputStream.Dispose();$algo.Dispose()}
}
function Get-AvailableBytes($Location) {
 $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($Location))
 if(!$drive.IsReady -or $drive.DriveType -ne 'Fixed'){throw 'Cannot verify local backup storage.'}
 return $drive.AvailableFreeSpace
}
function Assert-Space([long]$Bytes,[long]$Count,[string]$Purpose,[string]$Location=$vault){
 # Allow for allocation units, the manifest and concurrent disk use.
 $required=$Bytes+($Count*64KB)+[math]::Max([long]64MB,[long][math]::Ceiling($Bytes*0.05))
 $free=Get-AvailableBytes $Location
 if($null -eq $free -or $free -lt 0){throw 'Free space unavailable. Nothing changed.'}
 Write-Host "  $Purpose / $(Format-Size $required) required with reserve / $(Format-Size $free) available"
 if($free -lt $required){throw "Insufficient space. Need $(Format-Size ($required-$free)) more. Nothing removed."}
}
function Show-BackupInfo {
 Write-Host ''
 Write-Host '  BACKUP   /   Optional'
 Write-Host "    Folder     $vault"
 Write-Host '    Privacy    Unencrypted copies. Keep the folder private.'
 Write-Host '    Restore    Choose [2] to verify and restore files.'
 Write-Host ''
}
function Save-Snapshot($Items,[bool]$Full,[long]$ExtraBytes=0,[long]$ExtraCount=0){
 if(!$Items.Count){return}
 $total=$ExtraBytes
 foreach($item in $Items){$total+=$item.Length}
 Assert-Space $total ($Items.Count+$ExtraCount) 'Backup and working space'
 if((Test-Path -LiteralPath $vault) -and !(Test-Physical $vault)){throw 'Invalid backup location.'}
 $null=[IO.Directory]::CreateDirectory($vault)
 if(!(Test-Physical $vault)){throw 'Invalid backup location.'}
 $dest=Join-Path $vault ((Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))
 $null=New-Item -ItemType Directory -Path $dest
 $records=New-Object 'System.Collections.Generic.List[object]'
 Write-Host "  Copying and verifying $($Items.Count) files in $dest"
 foreach($f in $Items){
  $p=$f.FullName
  if([IO.Path]::GetFileName($p) -eq 'auth.json' -or !(Test-Physical $p) -or !(Test-Target $p $Full)){throw "Unsafe backup path: $p"}
  $out=Join-Path $dest ("$($records.Count).bin")
  [IO.File]::Copy($p,$out,$false)
  $digest=Get-Digest $out
  if((Get-Digest $p) -ne $digest){throw 'Backup mismatch. No deletion started.'}
  Show-Step Backup ($records.Count+1) $Items.Count $p
  $records.Add([ordered]@{Path=$p;Hash=$digest})
 }
 $json=ConvertTo-Json -InputObject ([ordered]@{Version=2;Profile=$profileId;Reset=$Full;Files=$records}) -Depth 5 -Compress
 [IO.File]::WriteAllText((Join-Path $dest 'manifest.json'),$json)
 $saved=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $dest 'manifest.json')))
 if($saved.Files.Count -ne $records.Count){throw 'Backup manifest incomplete.'}
 for($j=0;$j -lt $records.Count;$j++){
  $rec=$saved.Files[$j]
  if($rec.Path -cne $records[$j].Path -or $rec.Hash -ne (Get-Digest (Join-Path $dest "$j.bin")) -or $rec.Hash -ne (Get-Digest $rec.Path)){throw 'Backup verification failed.'}
  Show-Step Verified ($j+1) $records.Count $rec.Path
 }
 [IO.File]::WriteAllText((Join-Path $dest 'manifest.sha256'),(Get-Digest (Join-Path $dest 'manifest.json')))
 $script:lastBackup=$dest
 Write-Host "  Verified backup: $dest"
}
function Restore-Snapshot {
 if(!(Test-Physical $vault)){Write-Host '  No backup directory.';return}
 $sets=@(Get-ChildItem -LiteralPath $vault -Directory | Where-Object {$_.Name -match '^\d{8}-\d{6}-[a-f0-9]{8}$' -and (Test-Physical (Join-Path $_.FullName 'manifest.json')) -and (Test-Physical (Join-Path $_.FullName 'manifest.sha256'))} | Sort-Object CreationTimeUtc -Descending)
 if(!$sets.Count){Write-Host '  No completed backups.';return}
 for($i=0;$i -lt $sets.Count;$i++){Write-Host "  [$($i+1)] $($sets[$i].Name)"}
 $choice=Read-Host '  Backup number (Enter cancels)'
 if($choice -notmatch '^[1-9]\d{0,6}$' -or [int]$choice -gt $sets.Count){return}
 $dir=$sets[[int]$choice-1].FullName
 $marker=Join-Path $dir 'manifest.sha256'
 if(!(Test-Physical $marker) -or [IO.File]::ReadAllText($marker) -ne (Get-Digest (Join-Path $dir 'manifest.json'))){throw 'Incomplete, damaged or incompatible backup.'}
 $m=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $dir 'manifest.json')))
 if($m.Version -ne 2 -or $m.Profile -cnotin $profileId,'Windows MSIX 26.1212.5555.0 | CLI 0.165.0 | SQLite v1 (10 DBs)' -or $m.Reset -isnot [bool] -or !$m.Files.Count){throw 'Invalid backup.'}
 if($m.Reset -and $custom){throw 'Custom storage paths detected. Restore manually.'}
 $prior=New-Object 'System.Collections.Generic.List[object]'
 $known=@{}
 $sources=@{}
 $restoreBytes=0L
 $otherDrives=@{}
 $i=0
 foreach($file in $m.Files){
  $p=$file.Path
  $src=Join-Path $dir "$i.bin";$i++
  if([IO.Path]::GetFileName($p) -eq 'auth.json'){Write-Host '  Skipping auth.json in older backup.';continue}
  if(!(Test-Target $p $m.Reset) -or $known.ContainsKey($p) -or !(Test-Physical $src) -or (Get-Digest $src) -ne $file.Hash){throw "Invalid path or damaged backup: $p"}
  $sources[$p]=$src
  $known[$p]=$false
  $drive=[IO.Path]::GetPathRoot($p)
  $length=([IO.FileInfo]::new($src)).Length
  if($drive -eq [IO.Path]::GetPathRoot($vault)){$restoreBytes+=$length}
  else{
   if(!$otherDrives[$drive]){$otherDrives[$drive]=@{Bytes=0L;Count=0}}
   $otherDrives[$drive].Bytes+=$length
   $otherDrives[$drive].Count++
  }
  if(Test-Path -LiteralPath $p){
   if(!(Test-Physical $p) -or ![IO.File]::Exists($p)){throw "Unsafe destination: $p"}
   $known[$p]=Get-Digest $p
   $prior.Add([IO.FileInfo]::new($p))
  }
 }
 $files=@($m.Files | Where-Object {$sources.ContainsKey($_.Path)})
 $i=$files.Count
 if(!$i){Write-Host '  No files to restore.';return}
 $null=Assert-Profile $dir restore $m.Reset
 Write-Host "  Verified $i files / $dir"
 Write-Host "  Restore to original paths. $($prior.Count) current files will be replaced."
 Write-Host '  Other files stay in place. If interrupted, restore can be partial.'
 $savePrior=$false
 if($prior.Count){
  Show-BackupInfo
  $answer=Read-Host '  Back up every file being replaced? [Y/n] (N skips backup, Q cancels)'
  if($answer -notin '','y','yes','n','no'){return}
  $savePrior=$answer -notin 'n','no'
  if(!$savePrior){Write-Host '  No backup. Replaced files cannot be recovered by this tool.'}
 }
 $confirm=Read-Host '  Type RESTORE to continue or V to view destination paths'
 if($confirm -eq 'v'){
  foreach($file in $files){
   $label=if($known[$file.Path]){'Replace'}else{'Create'}
   Write-Host "  [$label] $($file.Path)"
  }
  $confirm=Read-Host '  Type RESTORE to continue'
 }
 if($confirm -cne 'RESTORE'){return}
 if(Test-Open){throw 'Close Codex first.'}
 $null=Assert-Profile $dir restore $m.Reset
 foreach($drive in $otherDrives.Keys){Assert-Space $otherDrives[$drive].Bytes $otherDrives[$drive].Count "Restore on $drive" $drive}
 if($savePrior){Save-Snapshot $prior $m.Reset $restoreBytes $i}
 elseif($restoreBytes){Assert-Space $restoreBytes $i 'Restore working space'}
 $null=Assert-Profile $dir restore $m.Reset
 foreach($file in $files){if((Get-Digest $sources[$file.Path]) -ne $file.Hash){throw "Backup changed."}}
 if(Test-Open){throw 'Close Codex first.'}

 $i=0
 foreach($file in $files){
  $p=$file.Path
  $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p))
  if(!(Test-Target $p $m.Reset)){throw "Destination changed: $p"}
  $stage=Join-Path ([IO.Path]::GetDirectoryName($p)) ([IO.Path]::GetRandomFileName())
  try{
   [IO.File]::Copy($sources[$p],$stage,$false)
   if((Get-Digest $stage) -ne $file.Hash){throw "Invalid staged copy: $p"}
   if($known[$p]){
    if(!(Test-Physical $p) -or (Get-Digest $p) -ne $known[$p]){throw "Destination changed: $p"}
    [IO.File]::Replace($stage,$p,($stage+'.old'));[IO.File]::Delete($stage+'.old')}
   else{[IO.File]::Move($stage,$p)}
  }finally{if([IO.File]::Exists($stage)){[IO.File]::Delete($stage)}}
  if((Get-Digest $p) -ne $file.Hash){throw "Restore incomplete: $p"}
  $i++
  Show-Step Restored $i $files.Count $p
 }
 Write-Host "  Restored and verified $i files."
}
function Measure-LocalFolder([string]$Path,[string]$Filter='*',[bool]$Recurse=$true){
 if(!(Test-Physical $Path)){return 0L}
 $pending=New-Object 'System.Collections.Generic.Stack[IO.DirectoryInfo]'
 $pending.Push([IO.DirectoryInfo]::new($Path))
 $size=0L
 while($pending.Count){
  $dir=$pending.Pop()
  try{
   foreach($item in $dir.GetFileSystemInfos($Filter)){
    if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
    if($item -is [IO.FileInfo]){$size+=$item.Length}
    elseif($Recurse){$pending.Push($item)}
   }
  }catch{continue}
 }
 return $size
}
function Get-Overview {
 $data=[ordered]@{
  'Chats and archives'=(Measure-LocalFolder "$base\sessions")+(Measure-LocalFolder "$base\archived_sessions")
  'Databases'=(Measure-LocalFolder $base '*.sqlite*' $false)+(Measure-LocalFolder "$base\sqlite")
  'Browser data'=(Measure-LocalFolder $web)
  'Clipboard images'=(Measure-LocalFolder $env:TEMP 'codex-clipboard-*.png' $false)
  'Documents\Codex'=(Measure-LocalFolder $chatRoot)
  'Desktop logs'=(Measure-LocalFolder $logs)
  'Local backups'=(Measure-LocalFolder $vault)
 }
 return $data
}
function Show-Overview($Data){
 $sum=0L;$max=1L
 foreach($n in $Data.Values){$sum+=$n;$max=[Math]::Max($max,[long]$n)}
 $free=try{"$(Format-Size (Get-AvailableBytes $vault)) free on $([IO.Path]::GetPathRoot($vault))"}catch{'Free space unknown'}
 Show-Line ('  '+('-'*66)) DarkGray
 Show-Line ('  {0,-35} {1,30}' -f "$(Format-Size $sum) used by these folders",$free) White
 Show-Line ('  '+('-'*66)) DarkGray
 foreach($k in ($Data.Keys | Sort-Object {$Data[$_]} -Descending)){
  $n=[int][Math]::Ceiling(24*$Data[$k]/$max)
  $bar=('#'*$n)+('.'*(24-$n))
  $tint=if($k -eq 'Local backups'){'Green'}else{'Cyan'}
  if($color){$bar=$bar.Replace('#',[char]9642).Replace('.',[char]183)}
  Show-Line ('  {0,-22}  {1}  {2,14}' -f $k,$bar,(Format-Size $Data[$k])) $tint
 }
 Show-Line ''
 Show-Line '  Choose [1] to see how much space a reset could free.' Gray
 Show-Line ('  '+('-'*66)) DarkGray
}
function Show-Verification {
 $spin=$null
 $started=[Diagnostics.Stopwatch]::StartNew()
 if(!$Plain -and ![Console]::IsOutputRedirected){
  [Console]::Write('  | Checking storage and compatibility...')
  $stop=[Threading.ManualResetEvent]::new($false)
  $spin=[powershell]::Create()
  $null=$spin.AddScript({
   param($done)
   $i=0
   while(!$done.WaitOne(90)){
    [Console]::Write([char]13+'  '+'/-\|'[$i%4]+' Checking storage and compatibility...')
    $i++
   }
  }).AddArgument($stop)
  $job=$spin.BeginInvoke()
 }
 try{
  if($Mode -eq 'menu'){$overview=Get-Overview}
  $version=try{(Get-AppxPackage OpenAI.Codex -ErrorAction Stop | Select-Object -First 1).Version}catch{$null}
  $problem=$null
  try{$null=Assert-Profile}catch{$problem=$_.Exception.Message}
 }finally{
  if($spin){
   if($firstScreen){Start-Sleep -Milliseconds ([Math]::Max(0L,750L-$started.ElapsedMilliseconds))}
   $null=$stop.Set()
   $null=$spin.EndInvoke($job)
   $spin.Dispose()
   $stop.Dispose()
   [Console]::Write([char]13+(' '*46)+[char]13)
  }
 }
 if($Mode -eq 'menu'){Show-Overview $overview}
 if($version){Show-Line "  Codex Desktop $version" Cyan}
 if($problem){
  if($problem -like 'Close Codex*'){Show-Line '  Codex is open. You can preview now. Close it to make changes.' Yellow}
  else{Show-Line "  Could not verify storage. $problem" Yellow}
  if($Mode -eq 'check'){throw $problem}
 }else{Show-Line '  Storage checked. We will check again before making changes.' Green}
}
function Suspend-QuickEdit {
 # Legacy console selection can suspend all output until Esc or Enter.
 if($Host.Name -ne 'ConsoleHost' -or $env:WT_SESSION){return}
 try{
  if(!('CodexCleaner.ConsoleMode' -as [type])){
   Add-Type -Namespace CodexCleaner -Name ConsoleMode -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("kernel32.dll")]
public static extern System.IntPtr GetStdHandle(int id);
[System.Runtime.InteropServices.DllImport("kernel32.dll")]
public static extern bool GetConsoleMode(System.IntPtr h, out int mode);
[System.Runtime.InteropServices.DllImport("kernel32.dll")]
public static extern bool SetConsoleMode(System.IntPtr h, int mode);
'@
  }
  $handle=[CodexCleaner.ConsoleMode]::GetStdHandle(-10)
  $flags=0
  if([CodexCleaner.ConsoleMode]::GetConsoleMode($handle,[ref]$flags) -and ($flags -band 0x40)){
   if([CodexCleaner.ConsoleMode]::SetConsoleMode($handle,(($flags -bor 0x80) -band (-bnot 0x40)))){
    return @{Handle=$handle;Flags=$flags}
   }
  }
 }catch{} # Some hosts have no Win32 console.
}
$progressTimer=[Diagnostics.Stopwatch]::StartNew()
if($Mode -eq 'menu'){
 $entry=$MyInvocation.MyCommand.ScriptBlock
 $view='home'
 $firstScreen=$true
 $consoleState=$null
 try{
 while($true){
  try{Clear-Host}catch{Write-Host ''}
  if($view -eq 'home'){
   Show-Line '  CODEX CLEANER                                      LOCAL STORAGE' Cyan
   if($firstScreen){$consoleState=Suspend-QuickEdit}
   Show-Verification
   $firstScreen=$false
   Show-Line ''
   Show-Line '  [1] Preview full reset      See what would be deleted' Green
   Show-Line '  [2] Restore backup          Put files back where they were' White
   Show-Line '  [3] Selective cleanup       Choose caches, logs or images' White
   Show-Line ''
   Show-Line '  Full reset deletes local chats, past work and chat outputs.' Yellow
   Show-Line '  It deletes auth.json without a backup. You may need to log in.' Yellow
   Show-Line ''
   Show-Line '  [R] Refresh     [Q] Quit' Cyan
   switch(Read-Host '  Choose'){
    '1' {$view='reset'}
    '2' {$view='restore'}
    '3' {$view='panel'}
    'q' {return}
   }
   continue
  }
  try{
   if($view -eq 'reset'){
    & $entry -Mode dry-run -Plain:$Plain -Interactive
    Show-Line ''
    Show-Line '  Close Codex Desktop and the CLI before continuing.'
    $view='home'
    while((Read-Host '  [C] Recheck and review reset options    [Enter] Back') -eq 'c'){
     if(!(Test-Open)){$view='reset';break}
     Show-Line '  Codex is still open. Close it and try again.' Yellow
    }
    if($view -eq 'home'){continue}
    # Closing Codex can change the files. Build a fresh plan for confirmation.
    try{Clear-Host}catch{}
   }
   & $entry -Mode $view -NoWeb:$NoWeb -NoCode:$NoCode -NoLogs:$NoLogs -Days $Days -Clipboard:$Clipboard -Top:$Top -Plain:$Plain -Interactive
  }catch{Show-Line $_.Exception.Message Yellow}
  if($view -ne 'panel'){$Top=$false;[void](Read-Host '  Press Enter to return');$view='home';continue}
  Show-Line ''
  Show-Line '  [T] Set days     [A] Select all     [D] Defaults' Gray
  Show-Line '  [V] View files   [C] Clean          [M] More     [Q] Back' Cyan
  $choice=Read-Host '  Choose'
  switch($choice){
   'q' {$view='home'}
   '1' {$NoWeb=!$NoWeb}
   '2' {$NoCode=!$NoCode}
   '3' {$NoLogs=!$NoLogs}
   '4' {$Clipboard=!$Clipboard}
   'a' {$NoWeb=$false;$NoCode=$false;$NoLogs=$false;$Clipboard=$true}
   'd' {$NoWeb=$false;$NoCode=$false;$NoLogs=$false;$Clipboard=$false;$Days=30}
   'v' {$view='list'}
   'c' {$view='clean'}
   'm' {
    try{Clear-Host}catch{}
    Show-Line '  CODEX CLEANER   /   More' Cyan
    Show-Line ''
    Show-Line '  [1] Disk usage and largest local chats'
    Show-Line '  [2] Storage paths'
    Show-Line '  [3] Compact diagnostic logs'
    Show-Line ''
    switch(Read-Host '  Choose or press Enter to go back'){
     '1' {$view='scan';$Top=$true}
     '2' {$view='paths'}
     '3' {$view='database'}
    }
   }
   't' {
    Show-Line '  Enter 10 to include only files older than 10 days.' Cyan
    while($true){
     $age=Read-Host "  Days (1-3650, Enter keeps $Days)"
     if(!$age){break}
     if($age -match '^[1-9][0-9]{0,3}$' -and [int]$age -le 3650){$Days=[int]$age;break}
     Show-Line '  Enter a whole number from 1 to 3650.' Yellow
    }
   }
  }
 }
 }finally{
  if($consoleState){$null=[CodexCleaner.ConsoleMode]::SetConsoleMode($consoleState.Handle,$consoleState.Flags)}
 }
}
if($Mode -eq 'check'){
 Show-Verification
 return
}
if($Mode -eq 'database'){
 $report=Assert-Profile '-' verify
 Show-Line "  logs_2.sqlite / $($report.old) diagnostic rows older than $Days days."
 Show-Line "  $(Format-Size $report.free) in unused pages. Chat and project databases stay intact."
 if(!$report.old -and !$report.free){return}
 $file=Get-Item -LiteralPath (Join-Path $base 'logs_2.sqlite')
 Show-Line '  The backup may use more space than compaction frees.' Yellow
 Show-BackupInfo
 $answer=Read-Host '  Back up every file before compaction? [Y/n] (N skips backup, Q cancels)'
 if($answer -notin '','y','yes','n','no'){return}
 $backup=$answer -notin 'n','no'
 if(!$backup){Show-Line '  No backup. Removed log rows cannot be restored.' Yellow}
 if((Read-Host '  Type COMPACT to proceed') -cne 'COMPACT'){return}
 $null=Assert-Profile
 $snapshot='-'
 if($backup){Save-Snapshot @($file) $true ($file.Length*3) 3;$snapshot=$script:lastBackup}
 else{Assert-Space ($file.Length*3) 3 'SQLite working space'}
 Show-Line '  Compacting and checking diagnostic logs...' Cyan
 $null=Assert-Profile $snapshot compact
 Show-Line '  Diagnostic logs compacted and verified.' Green
 return
}
if($Mode -eq 'paths'){
 foreach($p in @($base,$env:CODEX_SQLITE_HOME,(Join-Path $base 'log'),$web,$logs,$env:TEMP,$chatRoot,$vault)){
  if(!$p){continue}
  $status=if(Test-Physical $p){'found'}else{'missing or linked'}
  Show-Line "  [$status] $p"
 }
 Show-Line '  Temp is limited to codex-clipboard UUID PNG files.'
 Show-Line '  CLI and desktop may share Codex home.'
 if($custom){Show-Line '  Custom storage settings detected. Check config.toml.' Yellow}
 return
}
if($Mode -eq 'restore'){
 if(Test-Open){throw 'Close Codex first.'}
 Restore-Snapshot
 return
}
$reset=$Mode -in 'reset','dry-run'
if($reset -and $custom){
 if($Mode -eq 'reset'){throw 'Reset requires default Codex home, SQLite and log paths.'}
 Show-Line '  Partial estimate. Custom Codex storage excluded.' Yellow
}
$cut=[datetime]::UtcNow.AddDays(-$Days)
$usage=[ordered]@{}
$eligible=@{}
$totals=@{}
$plan=New-Object 'System.Collections.Generic.List[object]'
$largest=New-Object 'System.Collections.Generic.List[object]'
$state=@{Unsafe=$false;Skipped=0;Blocked=0;Incomplete=$false}
$selected=@{'Browser cache'=!$NoWeb;'Code cache'=!$NoCode;'Desktop logs'=!$NoLogs;'Pasted images'=[bool]$Clipboard}
$refs=@{}
# Search raw filenames in bounded chunks. No transcript text is printed or stored.
function Read-References([string]$Path){
 if($state.Incomplete){return}
 if($Path.EndsWith('.zst')){$state.Incomplete=$true;return}
 $stream=$null
 try{
  $stream=[IO.File]::Open($Path,'Open','Read',[IO.FileShare]::ReadWrite)
  $length=$stream.Length
  $tail=''
  while(($read=$stream.Read($buffer,0,$buffer.Length)) -gt 0){
   $chunk=$tail+[Text.Encoding]::ASCII.GetString($buffer,0,$read)
   if($chunk.IndexOf('codex-clipboard-',[StringComparison]::OrdinalIgnoreCase) -ge 0){
    foreach($hit in $pattern.Matches($chunk)){$refs[$hit.Value]=$true}
   }
   $tail=$chunk.Substring([Math]::Max(0,$chunk.Length-64))
  }
  if($length -ne $stream.Length){$state.Incomplete=$true}
 }catch{$state.Incomplete=$true}finally{if($stream){$stream.Dispose()}}
}
if($Clipboard){
 Show-Line '  Checking pasted image names against local chat data...' Cyan
 $buffer=New-Object byte[] 1048576
 $pattern=[regex]'(?i)codex-clipboard-[a-f0-9-]{36}\.png'
 if($custom -or !(Test-Physical $base)){$state.Incomplete=$true}
}
function Add-Tree([string]$Root,[string]$Group,[string]$Kind='read'){
 if(!$Root -or ![IO.Directory]::Exists($Root)){return}
 $critical=$Kind -in 'logs','web','chats' -or ($reset -and $Kind -eq 'home')
 if(!(Test-Physical $Root)){if($critical){$state.Unsafe=$true};$state.Skipped++;return}
 $rootPath=[IO.Path]::GetFullPath($Root).TrimEnd('\')
 $scanDirs=@{}
 $todo=New-Object 'System.Collections.Generic.Stack[string]'
 $todo.Push($rootPath)
 while($todo.Count){
  $dir=$todo.Pop()
  if($Kind -eq 'chats' -and ((Test-Path -LiteralPath "$dir\.git") -or (Test-Path -LiteralPath "$dir\.hg") -or (Test-Path -LiteralPath "$dir\.svn"))){continue}
  $checking=$Clipboard -and $Kind -eq 'home' -and ($dir -eq $rootPath -or $dir.Substring($rootPath.Length+1).Split('\')[0] -in 'sessions','archived_sessions','sqlite')
  try{$entries=([IO.DirectoryInfo]$dir).GetFileSystemInfos()}catch{if($checking){$state.Incomplete=$true};if($critical){$state.Unsafe=$true};$state.Skipped++;continue}
  foreach($f in $entries){
   if($reset -and $Kind -eq 'home' -and $dir -eq $rootPath -and $f.Name -notin $groups -and $f.Name -ne 'log' -and $f.Name -notmatch $rootFiles){continue}
   if($f.Attributes -band [IO.FileAttributes]::ReparsePoint){
    if($checking -and ($dir -ne $rootPath -or $f.Name -match '^(sessions|archived_sessions|sqlite)$|\.(sqlite|json)')){$state.Incomplete=$true}
    if($critical -and $Kind -ne 'chats'){$state.Unsafe=$true};$state.Skipped++;continue
   }
   $key=$Group
   $sub=$f.FullName.Substring($rootPath.Length+1)
   if($Kind -eq 'chats'){
    $parts=$sub.Split('\')
    if($parts[0] -notmatch '^\d{4}-\d\d-\d\d$'){continue}
    if($parts.Count -ge 3 -and !(Test-ChatFile ($f.FullName+'\probe'))){continue}
    if($parts.Count -lt 4 -and $f -isnot [IO.DirectoryInfo]){continue}
    if($parts.Count -ge 3){$key="Chat "+$parts[2]}
   }
   if($Kind -eq 'home'){
    $first=$sub.Split('\')[0]
    $key=switch($first){
     'sessions' {'Local Codex chats'}
     'archived_sessions' {'Archived local chats'}
     'worktrees' {'Git worktrees'}
     {$_ -in 'generated_images','attachments','visualizations','plans'} {'Creative files'}
     {$_ -match '\.sqlite($|-)'} {'Databases'}
     default {'Other Codex home'}
    }
   }
   if($reset -and $Kind -eq 'home' -and $first -ne 'log' -and $first -notin $groups -and $sub -notmatch $rootFiles){continue}
   if($f -is [IO.DirectoryInfo]){
    if($Kind -ne 'clip'){$todo.Push($f.FullName)}
    continue
   }
   if($checking -and ($dir -ne $rootPath -or $f.Name -match '\.(sqlite.*|jsonl?|db.*)$')){Read-References $f.FullName}
   $match=switch($Kind){
    'clip' {$f.Name -match '^codex-clipboard-[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}\.png$'}
    'logs' {$sub -match '^(\d{4}\\\d{2}\\\d{2}\\)?codex-desktop-[a-z0-9-]+\.log$'}
    'web' {$sub -match '^(Default\\(Partitions\\[a-z0-9%._-]+\\)?)?(Cache\\Cache_Data|Code Cache\\(js|wasm))\\[a-f0-9]{16}_[01]$'}
    default {$false}
   }
   if(!$match -and ($Kind -eq 'clip' -or ($reset -and $Kind -in 'web','logs'))){continue}
   if($match -and $Kind -eq 'web'){
    $key=if($sub -match 'Code Cache\\'){'Code cache'}else{'Browser cache'}
   }
   try{$n=$f.Length}catch{if($critical){$state.Unsafe=$true};$state.Skipped++;continue}
   $usage[$key]+=$n
   if($Top -and $key -in 'Local Codex chats','Archived local chats'){$largest.Add($f)}
   if($reset){
    if(Test-Target $f.FullName $true $scanDirs){$plan.Add($f);$totals[$key]+=$n}
    elseif($Kind -eq 'home' -or $match){
     $state.Unsafe=$true
     if($f.Name -match '\.(sqlite|db)-(wal|shm|journal)$'){$state.Sidecars=$true}
    }
    if($Interactive -and !$Plain -and $progressTimer.ElapsedMilliseconds -ge 80 -and ![Console]::IsOutputRedirected){
     [Console]::Write([char]13+"  Scanning local files... $($plan.Count)  /  $key".PadRight(68))
     $progressTimer.Restart()
    }
    continue
   }
   if(!$match -or !$selected[$key] -or $f.LastWriteTimeUtc -ge $cut -or $f.CreationTimeUtc -ge $cut){continue}
   if($Kind -eq 'clip' -and ($state.Incomplete -or $refs.ContainsKey($f.Name))){$state.Blocked++;continue}
   if($Kind -eq 'web'){
    $stem=$f.FullName.Substring(0,$f.FullName.Length-1)
    $peer=if($f.Name.EndsWith('_0')){'1'}else{'0'}
    if([IO.File]::Exists($stem+$peer) -or [IO.File]::Exists($stem+'s')){$state.Blocked++;continue}
   }
   $eligible[$key]+=$n
   $plan.Add($f)
  }
 }
}
if($reset){
 $Clipboard=$false
 if($Interactive -and !$Plain -and ![Console]::IsOutputRedirected){[Console]::Write('  Scanning local files...')}
 Add-Tree $chatRoot 'Chat files' chats
}
if(!$reset -or !$custom){Add-Tree $base 'Other Codex home' home}
Add-Tree (Join-Path $env:APPDATA 'Codex\web\Codex') 'Other browser data' web
Add-Tree (Join-Path $env:LOCALAPPDATA 'Codex\Logs') 'Desktop logs' logs
if(!$reset){
Add-Tree (Join-Path $env:USERPROFILE '.cache\codex-runtimes') 'Runtimes'
Add-Tree (Join-Path $env:LOCALAPPDATA 'OpenAI\Codex') 'Local tools'
}
Add-Tree $env:TEMP 'Pasted images' clip
$open=if($Mode -eq 'dry-run'){$false}else{Test-Open}
$sum=0L;$max=1L;$ready=0L
foreach($k in $usage.Keys){$sum+=$usage[$k];$max=[math]::Max($max,[long]$usage[$k]);$ready+=[long]$eligible[$k]}
if($reset){
 if($Interactive -and !$Plain -and ![Console]::IsOutputRedirected){[Console]::Write([char]13+(' '*68)+[char]13)}
 $dry=$Mode -eq 'dry-run'
 $tag=if($dry){'PREVIEW'}else{'REVIEW CHANGES'}
 $rule='  '+('-'*66)
 $bytes=0L;$hasAuth=$false
 foreach($f in $plan){$bytes+=$f.Length;if($f.Name -eq 'auth.json'){$hasAuth=$true}}
 Show-Line ('  {0,-38}{1,28}' -f "FULL LOCAL RESET   /   $tag","$($plan.Count) files   $(Format-Size $bytes)") White
 Show-Line $rule DarkGray
 if($dry){Show-Line '  Preview only. No files will change.' Green}
 elseif($open){Show-Line '  Close Codex Desktop and the CLI to run a reset.' Yellow}
 else{Show-Line '  Nothing changes until you type RESET.' Cyan}
 Show-Line '  Full reset ignores the age and category filters.'
 Show-Line ''
 Show-Line ('  {0,-25}{1,41}' -f 'WHAT RESET DELETES','SIZE') Cyan
 $maxSize=[long]1
 foreach($n in $totals.Values){$maxSize=[math]::Max($maxSize,[long]$n)}
 foreach($k in ($totals.Keys | Sort-Object {$totals[$_]} -Descending)){
  $n=[int][math]::Ceiling(16*$totals[$k]/$maxSize)
  $bar=('#'*$n)+('.'*(16-$n))
  Show-Line ('  {0,-23}  {1}  {2,23}' -f $k,$bar,(Format-Size $totals[$k])) White
 }
 Show-Line $rule DarkGray
 Show-Line '  HOW MUCH SPACE YOU COULD FREE' Cyan
 Show-Line ('    {0,-44}{1,20}' -f 'With backup on this drive','About 0 B')
 Show-Line ('    {0,-44}{1,20}' -f 'Without backup',"Up to $(Format-Size $bytes)")
 Show-Line ''
 Show-Line '  BEFORE YOU RESET' Yellow
 Show-Line '    You lose local chats and sidebar links. Cloud data stays.'
 Show-Line '    Reset deletes past chat work and outputs in Documents\Codex.'
 if($hasAuth){Show-Line '    Reset deletes auth.json without a backup. You may need to log in.' Yellow}
 Show-Line ''
 Show-Line '  WHAT STAYS' Green
 Show-Line '    Other project folders, Git repos, worktrees and config.toml'
 Show-Line '    Skills, plugins, generated_images and installed tools'
 Show-Line $rule DarkGray
 if($state.Sidecars){Show-Line '  Database files may still be in use. Close Codex and check again.' Yellow}
 elseif($state.Unsafe -and !$open){Show-Line '  Some files could not be checked. Reset is blocked for now.' Yellow}
 if($dry){
  $i=0
  foreach($f in $plan){$i++;Show-Step 'Would remove' $i $plan.Count $f.FullName}
  Show-Line '  Preview complete. No files changed. No backup created.' Green
  return
 }
 if($open -and $Interactive){return}
 if(!$plan.Count){return}
 if($state.Skipped){Show-Line "  Skipped links or unreadable entries: $($state.Skipped)" Yellow}
}else{
if($Mode -eq 'panel' -or ($Interactive -and $Mode -in 'list','clean')){
 $unit=if($Days -eq 1){'day'}else{'days'}
 Show-Line '  CODEX CLEANER                                     LOCAL' Cyan
 Show-Line ''
 Show-Line ("  {0} selected   /   {1} files   /   Older than {2} {3}" -f (Format-Size $ready),$plan.Count,$Days,$unit) White
 Show-Line '  -------------------------------------------------------' DarkGray
 Show-Line '  Toggle     Category                   Total    Selected' Gray
 $number=0
 foreach($k in 'Browser cache','Code cache','Desktop logs','Pasted images'){
  $number++
  $mark=' ';$value='off';$tint='Gray'
  if($selected[$k]){
   $mark='x';$tint='White';$value=Format-Size $eligible[$k]
   if($eligible[$k]){$tint='Green'}
   if($k -eq 'Pasted images' -and $state.Incomplete){$value='skipped';$tint='Yellow'}
  }
  Show-Line ('  [{0}]  [{1}]  {2,-20}  {3,10}  {4,10}' -f $number,$mark,$k,(Format-Size $usage[$k]),$value) $tint
 }
 Show-Line '  -------------------------------------------------------' DarkGray
 if($open){Show-Line '  Close Codex and its CLI to enable cleanup.' Yellow}
 if($state.Incomplete){Show-Line '  Image links could not be checked. All images kept.' Yellow}
 elseif($Clipboard){Show-Line '  Some image references may be undetectable.' Yellow}
 if($Mode -eq 'panel'){return}
 if($open -and $Mode -eq 'clean'){return}
 if(!$plan.Count){Show-Line '  No files selected.';return}
 if($Mode -eq 'list'){
  $i=0
  foreach($f in $plan){
   if($i -and $i%10 -eq 0 -and (Read-Host "  $i of $($plan.Count) | Enter for more, Q to stop") -eq 'q'){break}
   Show-Line ("  {0,10}  {1}" -f (Format-Size $f.Length),$f.FullName)
   $i++
  }
  return
 }
}else{
$rule='  '+('-'*64)
Show-Line ''
Show-Line ('  CODEX  /  CLEANER                            {0,18}' -f $Mode.ToUpper()) Cyan
Show-Line $rule DarkGray
Show-Line ("  {0} scanned    {1} eligible    {2} files" -f (Format-Size $sum),(Format-Size $ready),$plan.Count) White
$unit=if($Days -eq 1){'day'}else{'days'}
Show-Line "  Only files older than $Days $unit qualify for cleanup." Cyan
Show-Line $rule DarkGray
Show-Line '  CATEGORY                 RELATIVE SIZE         TOTAL     ELIGIBLE' DarkGray
foreach($k in ($usage.Keys | Sort-Object { $usage[$_] } -Descending)){
 $n=[int][math]::Ceiling(16*$usage[$k]/$max)
 $bar=('#'*$n)+('.'*(16-$n))
 $tag='protected';$tint='Gray'
 if($eligible.ContainsKey($k)){$tag=Format-Size $eligible[$k];$tint='Green'}
 elseif($selected.ContainsKey($k)){$tag=if($selected[$k]){'0 B'}else{'off'}}
 Show-Line ('  {0,-23}  {1}  {2,10}  {3,11}' -f $k,$bar,(Format-Size $usage[$k]),$tag) $tint
}
Show-Line $rule DarkGray
Show-Line '  Kept on disk: Codex chat history, archives and app settings.' Cyan
Show-Line '  Project files stay intact, including uncommitted Git changes.' Cyan
Show-Line '  No connection to ChatGPT or Codex Cloud.' DarkGray
if($state.Blocked){Show-Line "  Kept $($state.Blocked) linked or unverified files." Yellow}
if($state.Incomplete){Show-Line '  Reference check incomplete. All pasted images excluded.' Yellow}
elseif($Clipboard){Show-Line '  Local name check only. Other image references may exist.' Yellow}
if($open){Show-Line '  Codex appears open. Cleanup is locked.' Yellow}
if($state.Skipped){Show-Line "  Skipped links or unreadable entries: $($state.Skipped)" Yellow}
if($Top){
 Show-Line '  Largest chat files  /  read only' Cyan
 foreach($f in ($largest | Sort-Object Length -Descending | Select-Object -First 5)){Show-Line ("  {0,10}  {1}" -f (Format-Size $f.Length),$f.FullName)}
}
if($Mode -eq 'scan'){return}
if($Clipboard){Show-Line '  Pasted images may be referenced by old chats. Review them first.' Yellow}
if($Mode -ne 'auto'){foreach($f in $plan){Show-Line ("  {0,10}  {1}" -f (Format-Size $f.Length),$f.FullName)}}
if($Mode -eq 'list' -or !$plan.Count){return}
}
}
if($open){throw 'Close Codex first. No files removed.'}
Assert-Plan
$null=Assert-Profile '-' verify
if($Mode -in 'clean','reset'){
 $backupItems=@($plan | Where-Object {$_.Name -ne 'auth.json'})
 $backup=$false
 if($backupItems.Count){
  Show-BackupInfo
  $answer=Read-Host "  Back up $($backupItems.Count) files? [Y/n]    [Q] Cancel"
  if($answer -notin '','y','yes','n','no'){Show-Line '  Cancelled.';return}
  $backup=$answer -notin 'n','no'
 }
 if(!$backup){Show-Line '  No backup. You cannot undo this removal with Codex Cleaner.' Yellow}
 if(!$reset -and $backup){Show-Line '  A same-drive backup uses roughly the space you recover.' Yellow}
 $word=if($reset){'RESET'}else{'DELETE'}
 $action=if($backup){"Back up $($backupItems.Count) and remove"}else{'Permanently remove without backup'}
 if($reset -and $hasAuth){Show-Line '  WARNING   auth.json will be deleted without backup.' Yellow}
 if((Read-Host "  $action $($plan.Count) files? Type $word") -cne $word){Show-Line '  Cancelled.';return}
 if(Test-Open){throw 'Close Codex first.'}
 Assert-Plan
 $null=Assert-Profile
 if($backup){
  Save-Snapshot $backupItems $reset
  $null=Assert-Profile $script:lastBackup verify
  Assert-Plan
 }
}
if(Test-Open){throw 'Codex is running. Cancelled.'}
$removed=0;$bytes=0L
foreach($f in $plan){
 try{
  if(!(Test-Physical $f.FullName)){continue}
  $now=[IO.FileInfo]::new($f.FullName)
  if(!$now.Exists -or $now.LastWriteTimeUtc -ne $f.LastWriteTimeUtc -or $now.CreationTimeUtc -ne $f.CreationTimeUtc -or $now.Length -ne $f.Length){continue}
  if(!$reset -and $f.Name -match '^[0-9a-f]{16}_[01]$'){
   $stem=$f.FullName.Substring(0,$f.FullName.Length-1)
   $peer=if($f.Name.EndsWith('_0')){'1'}else{'0'}
   if([IO.File]::Exists($stem+$peer) -or [IO.File]::Exists($stem+'s')){continue}
  }
  if(!(Test-Target $f.FullName $reset)){continue}
  [IO.File]::Delete($f.FullName)
  $bytes+=$f.Length;$removed++
  Show-Step Removed $removed $plan.Count $f.FullName
 }catch{Write-Warning $_.Exception.Message}
}
Show-Line "  Removed $removed files / $(Format-Size $bytes). Skipped $($plan.Count-$removed)." Green
if($removed -ne $plan.Count){exit 2}
