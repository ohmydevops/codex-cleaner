# Codex Cleaner | Windows PowerShell 5.1+ | no modules required
[CmdletBinding()]
param(
 [ValidateSet('scan','list','clean','auto','help','menu')][string]$Mode='menu',
 [ValidateRange(1,3650)][int]$Days=30,
 [switch]$NoWeb, [switch]$NoCode, [switch]$NoLogs,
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
 $view='scan'
 while($true){
  try { Clear-Host } catch { Write-Host '' }
  & $entry -Mode $view -NoWeb:$NoWeb -NoCode:$NoCode -NoLogs:$NoLogs -Days $Days -Clipboard:$Clipboard -Top:$Top -Plain:$Plain
  $view='scan'
  Show-Line ''
  $unit=if($Days -eq 1){'day'}else{'days'}
  Show-Line "  [1] Refresh       [2] Largest local chats  [3] Files older than $Days $unit" White
  Show-Line '  [4] Review files  [5] Clean manually       [Q] Quit' White
  function Box($selected){if($selected){'[x]'}else{'[ ]'}}
  Show-Line "  6 $(Box $Clipboard) Pasted images    7 $(Box (!$NoWeb)) Browser cache" Cyan
  Show-Line "  8 $(Box (!$NoCode)) Code cache       9 $(Box (!$NoLogs)) Desktop logs" Cyan
  Show-Line '  [A] Select all four     [D] Restore defaults (30 days)' White
  $choice=Read-Host '  Choose'
  if(!$choice -or $choice -eq 'q'){return}
  switch($choice){
   '2' {$Top=!$Top}
   '3' {
    Show-Line '  Enter 10 to consider only files older than 10 days for cleanup.' Cyan
    Show-Line '  Changing this filter does not delete anything.'
    while($true){
     $age=Read-Host "  Days (1-3650, Enter keeps $Days)"
     if(!$age){break}
     if($age -match '^[1-9][0-9]{0,3}$' -and [int]$age -le 3650){$Days=[int]$age;break}
     Show-Line '  Enter a whole number from 1 to 3650.' Yellow
    }
   }
   '4' {$view='list'}
   '5' {if(Get-Process -Name 'Codex','codex-desktop','codex-app' -ErrorAction SilentlyContinue){Show-Line '  Close Codex before manual cleanup.' Yellow}else{$view='clean'}}
   '6' {$Clipboard=!$Clipboard}
   '7' {$NoWeb=!$NoWeb}
   '8' {$NoCode=!$NoCode}
   '9' {$NoLogs=!$NoLogs}
   'a' {$NoWeb=$false;$NoCode=$false;$NoLogs=$false;$Clipboard=$true}
   'd' {$NoWeb=$false;$NoCode=$false;$NoLogs=$false;$Clipboard=$false;$Days=30}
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
 if(!(Test-Physical $base)){$state.Incomplete=$true}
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
Add-Tree $base 'Other Codex home' home
Add-Tree (Join-Path $env:APPDATA 'Codex\web\Codex') 'Other browser data' web
Add-Tree (Join-Path $env:LOCALAPPDATA 'Codex\Logs') 'Desktop logs' logs
Add-Tree (Join-Path $env:USERPROFILE '.cache\codex-runtimes') 'Runtimes'
Add-Tree (Join-Path $env:LOCALAPPDATA 'OpenAI\Codex') 'Local tools'
Add-Tree $env:TEMP 'Pasted images' clip
$open=Test-Open
$sum=0L;$max=1L;$ready=0L
foreach($k in $usage.Keys){$sum+=$usage[$k];$max=[math]::Max($max,[long]$usage[$k]);$ready+=[long]$eligible[$k]}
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
if($open){throw 'Close Codex first. No files removed.'}
if($Mode -eq 'clean' -and (Read-Host "  Permanently remove $($plan.Count) files? Type DELETE") -cne 'DELETE'){Show-Line '  Cancelled.';return}
if(Test-Open){throw 'Codex is running. Cancelled.'}
$removed=0;$bytes=0L
foreach($f in $plan){
 try{
  if(!(Test-Physical $f.FullName)){continue}
  $now=[IO.FileInfo]::new($f.FullName)
  if(!$now.Exists -or $now.LastWriteTimeUtc -ne $f.LastWriteTimeUtc -or $now.CreationTimeUtc -ne $f.CreationTimeUtc -or $now.Length -ne $f.Length){continue}
  if($f.Name -match '^[0-9a-f]{16}_[01]$'){
   $stem=$f.FullName.Substring(0,$f.FullName.Length-1)
   $peer=if($f.Name.EndsWith('_0')){'1'}else{'0'}
   if([IO.File]::Exists($stem+$peer) -or [IO.File]::Exists($stem+'s')){continue}
  }
  [IO.File]::Delete($f.FullName)
  $bytes+=$f.Length;$removed++
 }catch{Write-Warning $_.Exception.Message}
}
Show-Line "  Removed $removed files / $(Format-Size $bytes). Skipped $($plan.Count-$removed)." Green
if($removed -ne $plan.Count){exit 2}
