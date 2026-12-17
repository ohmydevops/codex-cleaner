# Codex Cleaner | Windows PowerShell 5.1+ | no modules required
[CmdletBinding()]
param(
 [ValidateSet('scan','list','clean','auto','help','menu','panel','reset','restore','paths')][string]$Mode='menu',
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
if($Mode -eq 'menu'){
 $entry=$MyInvocation.MyCommand.ScriptBlock
 $view='panel'
 while($true){
  try{Clear-Host}catch{Write-Host ''}
  try{
   & $entry -Mode $view -NoWeb:$NoWeb -NoCode:$NoCode -NoLogs:$NoLogs -Days $Days -Clipboard:$Clipboard -Top:$Top -Plain:$Plain -Interactive
  }catch{Show-Line $_.Exception.Message Yellow}
  if($view -ne 'panel'){$Top=$false;[void](Read-Host '  Press Enter to return');$view='panel';continue}
  Show-Line ''
  Show-Line '  [T] Set days     [A] Select all     [D] Defaults' Gray
  Show-Line '  [V] View files   [C] Clean          [M] More     [Q] Quit' Cyan
  $choice=Read-Host '  Choose'
  switch($choice){
   'q' {return}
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
    Show-Line '  [3] Restore a local backup'
    Show-Line '  [4] Reset local data (includes chats and sign-in)' Yellow
    Show-Line ''
    switch(Read-Host '  Choose or press Enter to go back'){
     '1' {$view='scan';$Top=$true}
     '2' {$view='paths'}
     '3' {$view='restore'}
     '4' {$view='reset'}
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
function Test-Open {return [bool](Get-Process -Name 'Codex','codex-desktop','codex-app' -ErrorAction SilentlyContinue)}
$base=if($env:CODEX_HOME){$env:CODEX_HOME}else{Join-Path $env:USERPROFILE '.codex'}
$web=Join-Path $env:APPDATA 'Codex\web\Codex'
$logs=Join-Path $env:LOCALAPPDATA 'Codex\Logs'
$vault=Join-Path $env:USERPROFILE '.codex-cleaner-backups'
$defaultHome=Join-Path $env:USERPROFILE '.codex'
$custom=($base -ne $defaultHome -or !!$env:CODEX_SQLITE_HOME)
$config=Join-Path $base 'config.toml'
if((Test-Path -LiteralPath $config) -and (!(Test-Physical $config) -or (Select-String -LiteralPath $config -Pattern '^\s*(sqlite_home|log_dir)\s*=' -Quiet))){$custom=$true}
$rootFiles='^(\.codex-global-state\.json(\.bak)?|auth\.json|auth\.json\.lock|auth\.lock|cap_sid|installation_id|models_cache\.json|history\.jsonl|session_index\.jsonl(\.lock)?|transcription-history\.jsonl|realtime-voice-continuity\.json|version\.json|(\.codex-global-state|[a-z_]+_\d+)\.sqlite(-(wal|shm|journal))?)$'
$groups=@('sessions','archived_sessions','sqlite','cache','dictation-history','memories')
function Test-Target([string]$Path,[bool]$Full){
 if([IO.Path]::GetFileName($Path) -eq 'config.toml'){return $false}
 if(![IO.Path]::IsPathRooted($Path) -or [IO.Path]::GetFullPath($Path) -cne $Path -or $Path.Substring(2).Contains(':') -or $Path -match '\\(\.git|worktrees|archived_worktrees)(\\|$)'){return $false}
 $dir=[IO.Path]::GetDirectoryName($Path)
 while($dir -and $dir -ne $env:USERPROFILE){
  if([IO.Directory]::Exists($dir) -and (([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) -or [IO.Directory]::Exists($dir+'\.git') -or [IO.File]::Exists($dir+'\.git'))){return $false}
  $dir=[IO.Path]::GetDirectoryName($dir)
 }
 if($Path.StartsWith($web+'\',[StringComparison]::OrdinalIgnoreCase)){
  return $Full -or $Path.Substring($web.Length+1) -match '^(Default\\(Partitions\\[a-z0-9%._-]+\\)?)?(Cache\\Cache_Data|Code Cache\\(js|wasm))\\[a-f0-9]{16}_[01]$'
 }
 if($Path.StartsWith($logs+'\',[StringComparison]::OrdinalIgnoreCase)){return $Path.Substring($logs.Length+1) -match '^(\d{4}\\\d{2}\\\d{2}\\)?codex-desktop-[a-z0-9-]+\.log$'}
 if($env:TEMP -and [IO.Path]::GetDirectoryName($Path) -eq $env:TEMP){return [IO.Path]::GetFileName($Path) -match '^codex-clipboard-[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}\.png$'}
 if($Full -and $base -eq $defaultHome -and $Path.StartsWith($base+'\',[StringComparison]::OrdinalIgnoreCase)){
  $rel=$Path.Substring($base.Length+1)
  return ($rel -eq 'log\codex-tui.log' -or $rel -match $rootFiles -or ($rel.Contains('\') -and $rel.Split('\')[0] -in $groups))
 }
 return $false
}
function Get-Digest([string]$Path){
 $algo=[Security.Cryptography.SHA256]::Create()
 $inputStream=[IO.File]::OpenRead($Path)
 try{return [BitConverter]::ToString($algo.ComputeHash($inputStream))}finally{$inputStream.Dispose();$algo.Dispose()}
}
function Save-Snapshot($Items,[bool]$Full){
 if(!$Items.Count){return}
 if((Test-Path -LiteralPath $vault) -and !(Test-Physical $vault)){throw 'Invalid backup location.'}
 $null=[IO.Directory]::CreateDirectory($vault)
 if(!(Test-Physical $vault)){throw 'Invalid backup location.'}
 $dest=Join-Path $vault ((Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))
 $null=New-Item -ItemType Directory -Path $dest
 $records=New-Object 'System.Collections.Generic.List[object]'
 Write-Host "  Copying and verifying $($Items.Count) files in $dest"
 foreach($f in $Items){
  $p=$f.FullName
  if(!(Test-Physical $p) -or !(Test-Target $p $Full)){throw "Unsafe backup path: $p"}
  $out=Join-Path $dest ("$($records.Count).bin")
  [IO.File]::Copy($p,$out,$false)
  $digest=Get-Digest $out
  if((Get-Digest $p) -ne $digest){throw 'Backup mismatch. No deletion started.'}
  $records.Add([ordered]@{Path=$p;Hash=$digest})
 }
 $json=ConvertTo-Json -InputObject ([ordered]@{Version=1;Reset=$Full;Files=$records}) -Depth 5 -Compress
 [IO.File]::WriteAllText((Join-Path $dest 'manifest.json'),$json)
 Write-Host "  Verified backup: $dest"
}
function Restore-Snapshot {
 if(!(Test-Physical $vault)){Write-Host '  No backup directory.';return}
 $sets=@(Get-ChildItem -LiteralPath $vault -Directory | Where-Object {$_.Name -match '^\d{8}-\d{6}-[a-f0-9]{8}$' -and (Test-Physical (Join-Path $_.FullName 'manifest.json'))} | Sort-Object Name -Descending)
 if(!$sets.Count){Write-Host '  No completed backups.';return}
 for($i=0;$i -lt $sets.Count;$i++){Write-Host "  [$($i+1)] $($sets[$i].Name)"}
 $choice=Read-Host '  Backup number (Enter cancels)'
 if($choice -notmatch '^[1-9]\d{0,6}$' -or [int]$choice -gt $sets.Count){return}
 $dir=$sets[[int]$choice-1].FullName
 $m=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $dir 'manifest.json')))
 if($m.Version -ne 1 -or $m.Reset -isnot [bool] -or !$m.Files.Count){throw 'Invalid backup.'}
 if($m.Reset -and $custom){throw 'Custom storage paths detected. Restore manually.'}
 $prior=New-Object 'System.Collections.Generic.List[object]'
 $known=@{}
 $i=0
 foreach($file in $m.Files){
  $p=$file.Path
  $src=Join-Path $dir "$i.bin";$i++
  if(!(Test-Target $p $m.Reset) -or $known.ContainsKey($p) -or !(Test-Physical $src) -or (Get-Digest $src) -ne $file.Hash){throw "Invalid path or damaged backup: $p"}
  $known[$p]=$true
  if(Test-Path -LiteralPath $p){
   if(!(Test-Physical $p) -or ![IO.File]::Exists($p)){throw "Unsafe destination: $p"}
   $prior.Add([IO.FileInfo]::new($p))
  }
 }
 # Stage newer SQLite sidecars before replacing a database.
 $extra=@()
 foreach($p in $known.Keys){
  if($p -notmatch '\.(sqlite|db)$'){continue}
  foreach($suffix in '-shm','-wal','-journal'){
   $q=$p+$suffix
   if(!$known.ContainsKey($q) -and [IO.File]::Exists($q)){$prior.Add([IO.FileInfo]::new($q));$extra+=$q}
  }
 }
 Write-Host "  Restore $i files to their original locations. Back up $($prior.Count) current files first."
 if((Read-Host '  Type RESTORE to continue') -cne 'RESTORE'){return}
 if(Test-Open){throw 'Close Codex first.'}
 Save-Snapshot $prior $m.Reset
 if(Test-Open){throw 'Close Codex first.'}
 foreach($q in $extra){[IO.File]::Delete($q)}
 $i=0
 foreach($file in $m.Files){
  $p=$file.Path
  $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p))
  if(!(Test-Target $p $m.Reset)){throw "Destination changed: $p"}
  if([IO.File]::Exists($p)){[IO.File]::Delete($p)}
  [IO.File]::Copy((Join-Path $dir "$i.bin"),$p,$false)
  if((Get-Digest $p) -ne $file.Hash){throw "Restore incomplete: $p"}
  $i++
 }
 Write-Host "  Restored and verified $i files."
}
if($Mode -eq 'paths'){
 foreach($p in @($base,$env:CODEX_SQLITE_HOME,(Join-Path $base 'log'),$web,$logs,$env:TEMP,$vault)){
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
$reset=$Mode -eq 'reset'
if($reset -and $custom){throw 'Reset requires default Codex home, SQLite and log paths.'}
$cut=[datetime]::UtcNow.AddDays(-$Days)
$usage=[ordered]@{}
$eligible=@{}
$plan=New-Object 'System.Collections.Generic.List[object]'
$largest=New-Object 'System.Collections.Generic.List[object]'
$state=@{Skipped=0;Blocked=0;Incomplete=$false}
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
 if(!(Test-Physical $Root)){$state.Skipped++;return}
 $rootPath=[IO.Path]::GetFullPath($Root).TrimEnd('\')
 $todo=New-Object 'System.Collections.Generic.Stack[string]'
 $todo.Push($rootPath)
 while($todo.Count){
  $dir=$todo.Pop()
  $checking=$Clipboard -and $Kind -eq 'home' -and ($dir -eq $rootPath -or $dir.Substring($rootPath.Length+1).Split('\')[0] -in 'sessions','archived_sessions','sqlite')
  try{$entries=([IO.DirectoryInfo]$dir).GetFileSystemInfos()}catch{if($checking){$state.Incomplete=$true};$state.Skipped++;continue}
  foreach($f in $entries){
   if($f.Attributes -band [IO.FileAttributes]::ReparsePoint){
    if($checking -and ($dir -ne $rootPath -or $f.Name -match '^(sessions|archived_sessions|sqlite)$|\.(sqlite|json)')){$state.Incomplete=$true}
    $state.Skipped++;continue
   }
   $key=$Group
   $sub=$f.FullName.Substring($rootPath.Length+1)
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
   if($Kind -eq 'clip' -and !$match){continue}
   if($match -and $Kind -eq 'web'){
    $key=if($sub -match 'Code Cache\\'){'Code cache'}else{'Browser cache'}
   }
   try{$n=$f.Length}catch{$state.Skipped++;continue}
   $usage[$key]+=$n
   if($Top -and $key -in 'Local Codex chats','Archived local chats'){$largest.Add($f)}
   if($reset){
    if(($Kind -in 'home','web' -or $match) -and (Test-Target $f.FullName $true)){$plan.Add($f)}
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
 if(Test-Open){throw 'Close the Codex app and CLI before reset.'}

}
Add-Tree $base 'Other Codex home' home
Add-Tree (Join-Path $env:APPDATA 'Codex\web\Codex') 'Other browser data' web
Add-Tree (Join-Path $env:LOCALAPPDATA 'Codex\Logs') 'Desktop logs' logs
if(!$reset){
Add-Tree (Join-Path $env:USERPROFILE '.cache\codex-runtimes') 'Runtimes'
Add-Tree (Join-Path $env:LOCALAPPDATA 'OpenAI\Codex') 'Local tools'
}
Add-Tree $env:TEMP 'Pasted images' clip
$open=Test-Open
$sum=0L;$max=1L;$ready=0L
foreach($k in $usage.Keys){$sum+=$usage[$k];$max=[math]::Max($max,[long]$usage[$k]);$ready+=[long]$eligible[$k]}
if($reset){
 Show-Line '  FULL LOCAL RESET  /  ignores age and category filters' Yellow
 Show-Line '  Removes CLI and desktop chats, archives, databases, auth.json,'
 Show-Line '  browser state, CLI and desktop logs and Codex clipboard PNGs.'
 Show-Line '  Always keeps config.toml.' Cyan
 Show-Line '  Keeps projects, Git worktrees, skills, plugins, generated files'
 Show-Line '  and installed tools. No cloud requests.'
 foreach($p in $base,$web,$logs,$env:TEMP){Show-Line "  $p"}
 $bytes=0L;foreach($f in $plan){$bytes+=$f.Length}
 Show-Line "  $($plan.Count) files / $(Format-Size $bytes)" Yellow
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
if($Mode -in 'clean','reset'){
 Show-Line '  Backups contain private data and use local disk space.' Yellow
 $answer=Read-Host '  Back up every file before removal? [Y/n] (Q cancels)'
 if($answer -notin '','y','yes','n','no'){Show-Line '  Cancelled.';return}
 $backup=$answer -notin 'n','no'
 $word=if($reset){'RESET'}else{'DELETE'}
 $action=if($backup){'Back up and remove'}else{'Permanently remove without backup'}
 if((Read-Host "  $action $($plan.Count) files? Type $word") -cne $word){Show-Line '  Cancelled.';return}
 if(Test-Open){throw 'Close Codex first.'}
 if($backup){Save-Snapshot $plan $reset}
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
 }catch{Write-Warning $_.Exception.Message}
}
Show-Line "  Removed $removed files / $(Format-Size $bytes). Skipped $($plan.Count-$removed)." Green
if($removed -ne $plan.Count){exit 2}
