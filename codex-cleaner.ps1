# Codex Cleaner | Windows PowerShell 5.1+ | no modules required
[CmdletBinding()]
param(
 [ValidateSet('scan','list','clean','auto','help','menu','reset','restore','paths','check','database','dry-run','simulate','chats','inside','worktrees')][string]$Mode='menu',
 [ValidateRange(1,3650)][int]$Days=30,
 [switch]$Interactive, [switch]$NoWeb, [switch]$NoCode, [switch]$NoLogs,
 [switch]$Clipboard, [switch]$Top, [switch]$Plain
)
$ErrorActionPreference='Stop'
if ($Mode -eq 'help') {
@'
  CODEX CLEANER  /  Windows
  .\codex-cleaner.ps1 [scan|list|clean|auto] [-Days 30] [-Clipboard] [-Top] [-Plain]

  menu    Show disk usage and available actions
  inside  How does Codex store your data? A read-only tour
  chats   List local chat names, archives, automations, projects and agents
  worktrees  Inspect Git worktrees without changing files
  scan    Storage report only
  list    Preview all eligible paths
  clean   Preview, then type DELETE to remove those files permanently
  auto    Unattended cache + desktop logs only, minimum age 30 days
  paths   Show detected storage locations
  dry-run List reset targets without writing files
  simulate Rehearse all reset prompts without writing files
  check   Verify local storage and SQLite compatibility
  database  Compact diagnostic logs with an optional backup
  reset   Reset local Codex data after a separate confirmation
  restore Review and overwrite original paths without a second backup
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
$divider='  '+('-'*66)
$script:lastBackup=$null
$script:treeGit=$null
$color = !$Plain -and !$env:NO_COLOR -and ![Console]::IsOutputRedirected
function Show-Line([string]$Message,[string]$Tint='Gray'){
 if($color -and $Message -match '^  (.{23}|.{35})  ([#.]{16})  (.+)$'){
  Write-Host ('  '+$Matches[1]+'  ') -NoNewline -ForegroundColor White
  $barTint=if($Tint -eq 'Green'){'Green'}else{'Cyan'}
  Write-Host ($Matches[2].Replace('#',[char]9642).Replace('.',[char]183)) -NoNewline -ForegroundColor $barTint
  Write-Host ('  '+$Matches[3]) -ForegroundColor $Tint
 }elseif($color){Write-Host $Message -ForegroundColor $Tint}else{Write-Output $Message}
}
# Keep layout out of the pipeline: callers use the returned answer directly.
function Read-CleanerChoice([string]$Prompt,[switch]$Separated){
 if(!$Separated){if($color){Write-Host $divider -ForegroundColor DarkGray}else{Write-Host $divider}}
 $reply=Read-Host $Prompt
 Write-Host ''
 if($color){Write-Host $divider -ForegroundColor Cyan}else{Write-Host $divider}
 Write-Host ''
 return $reply
}
# Only inspect known table names. The coffee counts come from a two-turn CLI run.
function Get-InsideDatabaseRoot {
 $root=if($env:CODEX_SQLITE_HOME){$env:CODEX_SQLITE_HOME}else{$base}
 if(!$env:CODEX_SQLITE_HOME -and (Test-Physical $config)){
  foreach($line in (Get-Content -LiteralPath $config -ErrorAction SilentlyContinue)){
   if($line -match '^\s*\['){break}
   if($line -match '^\s*sqlite_home\s*=\s*(["''])(.+?)\1\s*(#.*)?$'){
    $root=$Matches[2]
    if($Matches[1] -eq '"'){$root=$root.Replace('\\','\')}
    if(![IO.Path]::IsPathRooted($root)){$root=Join-Path $base $root}
    break
   }
  }
 }
 return $root
}
function Show-LongestChat([switch]$AllPaths, $View, [switch]$Details) {
 $Details=$Details -or $AllPaths
 $root=Get-InsideDatabaseRoot
 $sql=@{
  'Recorded file changes'="SELECT json_group_array(json_object('path',path)) FROM (SELECT DISTINCT json_extract(j.value,'`$.path') AS path FROM thread_items i,json_each(i.item_json,'`$.changes') j WHERE i.thread_id='@id' AND i.item_type='fileChange')"
  'Viewed images'="SELECT json_group_array(json_object('path',path)) FROM (SELECT DISTINCT json_extract(item_json,'`$.path') AS path FROM thread_items WHERE thread_id='@id' AND item_type='imageView')"
  'Command folders'="SELECT json_group_array(json_object('path',path)) FROM (SELECT DISTINCT json_extract(item_json,'`$.cwd') AS path FROM thread_items WHERE thread_id='@id' AND item_type='commandExecution')"
  'Related agents'="SELECT json_group_array(json_object('path',path)) FROM (SELECT DISTINCT json_extract(item_json,'`$.agentThreadId') AS path FROM thread_items WHERE thread_id='@id' AND item_type='subAgentActivity')"
  chatName="SELECT json_group_array(json_object('name',name)) FROM threads WHERE id='@id'"
  rank="SELECT json_group_array(json_object('id',id,'n',n)) FROM (SELECT thread_id AS id,count(*) AS n FROM thread_items WHERE item_type='userMessage' GROUP BY thread_id)"
  candidates="SELECT json_group_array(json_object('id',id,'updated',updated_at,'path',rollout_path,'cwd',cwd)) FROM (SELECT id,updated_at,rollout_path,cwd FROM threads WHERE archived=0 AND coalesce(source,'') NOT LIKE '%subagent%')"
  att="SELECT json_group_array(json_object('n',n)) FROM (SELECT count(*) AS n FROM thread_attachments WHERE thread_id='@id')"
  turns="SELECT json_group_array(json_object('n',n)) FROM (SELECT count(*) AS n FROM thread_turns WHERE thread_id='@id')"
  items="SELECT json_group_array(json_object('kind',kind,'n',n)) FROM (SELECT item_type AS kind,count(*) AS n FROM thread_items WHERE thread_id='@id' GROUP BY item_type ORDER BY n DESC)"
  media="SELECT json_group_array(json_object('path',path)) FROM (SELECT CASE WHEN j.type='object' AND json_extract(j.value,'`$.type')='localImage' THEN json_extract(j.value,'`$.path') ELSE '[embedded image]' END AS path FROM thread_items i,json_each(i.item_json,'`$.content') j WHERE i.thread_id='@id' AND i.item_type='userMessage' AND j.type='object' AND (json_extract(j.value,'`$.type')='localImage' OR (json_extract(j.value,'`$.type')='image' AND json_extract(j.value,'`$.url') LIKE 'data:image/%')) UNION ALL SELECT json_extract(item_json,'`$.savedPath') FROM thread_items WHERE thread_id='@id' AND item_type='imageGeneration' AND json_extract(item_json,'`$.savedPath') IS NOT NULL)"
  logs="SELECT json_group_array(json_object('n',n)) FROM (SELECT count(*) AS n FROM logs WHERE thread_id='@id')"
 }
 $files=@{}
 if(Test-Physical $root){
  foreach($file in (Get-ChildItem -LiteralPath $root -File -Filter '*.sqlite' -ErrorAction SilentlyContinue)){
   if($file.Name -match '^(state|thread_history|logs|goals|queue|memories|turn_metadata)_(\d{1,8})\.sqlite$'){
    $type=$Matches[1]
    $version=[int]$Matches[2]
    if(!$files[$type] -or $version -gt $files[$type].version){
     $files[$type]=@{version=$version;path=$file.FullName}
    }
   }
  }
 }
 function Read-ChatData($type,$query){
  if(!$files[$type]){throw 'Unavailable'}
  $file=$files[$type].path
  if(!$file -or !(Test-Physical $file)){throw 'Unavailable'}
  Read-CatalogRows $file ($sql[$query].Replace('@id',[string]$id)) | ForEach-Object {$_}
 }
 function Show-ChatCount($type,$query,$label){
  try{$value=(Read-ChatData $type $query).n}catch{$value=$null}
  if($null -eq $value){$value='Unavailable'}
  Show-Line ('    {0,-23} {1}' -f $label,$value)
 }
 Show-Line '  Your biggest chat  /  By messages you sent' Cyan
 $id=''
 try{
  $counts=@{}
  foreach($row in (Read-ChatData thread_history rank)){$counts[$row.id]=[long]$row.n}
  $chat=Read-ChatData state candidates | Where-Object {$counts[$_.id] -gt 0 -and (!$View.id -or $_.id -eq $View.id)} |
   Sort-Object @{Expression={$counts[$_.id]};Descending=$true},@{Expression={[long]$_.updated};Descending=$true},id | Select-Object -First 1
 }catch{Show-Line '  Cannot compare chats. Check the state and history databases.' Yellow;return}
 if(!$chat){Show-Line '  No indexed chat with user messages found.';return}
 $id=$chat.id
 if($id -notmatch '^[a-f0-9-]{36}$'){Show-Line '  Unknown chat ID format.' Yellow;return}
 $date=[DateTimeOffset]::FromUnixTimeSeconds([long]$chat.updated).LocalDateTime.ToString('yyyy-MM-dd HH:mm:ss')
 if($View){$View.id=$id}
 if(!$Details){
  # The title column may be the first prompt. Use the same names as My chats.
  $name=''
  try{$name=Get-DisplayName (Read-ChatData state chatName).name}catch{}
  if(!$name){
   $idx=Join-Path $base 'session_index.jsonl'
   try{
    if(Test-Physical $idx){
     foreach($line in [IO.File]::ReadLines($idx)){
      if(!$line.Contains($id)){continue}
      try{$row=ConvertFrom-Json -InputObject $line}catch{continue}
      if($row.id -eq $id -and $row.thread_name){$name=Get-DisplayName $row.thread_name}
     }
    }
   }catch{}
  }
  if(!$name){$name='Untitled chat'}
  if($View -and !$View.display){$View.display=New-CatalogDisplay $name}
  Show-Line "  $(Format-CatalogText $name $View.display)" White
  Show-Line "  Last updated  $date"
  Show-Line $divider DarkGray
  Show-Line '  Conversation' White
  Show-Line ('    {0,-23} {1}' -f 'Messages you sent',$counts[$id])
  try{
   $totals=@{}
   foreach($item in (Read-ChatData thread_history items)){$totals[$item.kind]=[long]$item.n}
   Show-Line ('    {0,-23} {1}' -f 'Messages from Codex',[long]$totals.agentMessage)
   Show-ChatCount thread_history turns 'Turns'
   Show-Line $divider DarkGray
   Show-Line '  What Codex did' White
   $actions=[ordered]@{commandExecution='Commands run';fileChange='File change events';webSearch='Web searches';imageGeneration='Image generations';imageView='Images viewed';mcpToolCall='MCP tool calls';subAgentActivity='Subagent events'}
   $shown=0
   foreach($kind in $actions.Keys){
    if($totals[$kind]){Show-Line ('    {0,-23} {1}' -f $actions[$kind],$totals[$kind]);$shown++}
   }
   if(!$shown){Show-Line '    No matching actions recorded.'}
  }catch{Show-Line '    Activity unavailable.'}
 }else{
  Show-Line "  Updated  $date    Your messages  $($counts[$id])"
 }
 if($Details){Show-Line "  Chat ID  $id"}
 $cwd=([string]$chat.cwd) -replace '^\\\\\?\\',''
 if($Details){Show-Line "  Folder   $(Get-DisplayName $cwd)"}
 Show-Line $divider DarkGray
 Show-Line '  Chat file' Cyan
 $path=([string]$chat.path) -replace '^\\\\\?\\',''
 if($Details){Show-Line "  $(Get-DisplayName $path)"}
 $sessions=(Join-Path $base 'sessions')+'\'
 if($path.StartsWith($sessions,[StringComparison]::OrdinalIgnoreCase) -and $path.Substring($sessions.Length) -match ('^\d{4}\\\d{2}\\\d{2}\\'+$rolloutName) -and $Matches.thread -eq $id -and (Test-Physical $path)){
  Show-Line "  Size  $(Format-Size ([IO.FileInfo]$path).Length)"
 }else{Show-Line '  File missing or not verified.' Yellow}
 if(!$Details){return}
 Show-Line $divider DarkGray
 Show-Line '  SQLite records for this chat' Cyan
 Show-Line "  $(Get-DisplayName $root)"
 Show-Line "  $([IO.Path]::GetFileName($files.state.path))" White
 Show-ChatCount state att 'Attachment records'
 if($files.thread_history){
  Show-Line "  $([IO.Path]::GetFileName($files.thread_history.path))" White
  Show-ChatCount thread_history turns 'Turns'
  try{
   $items=@(Read-ChatData thread_history items)
   if(!$items.Count){Show-Line '    No history entries yet.'}
   foreach($item in $items){
    $label=switch($item.kind){
     'userMessage' {'Your messages'}
     'agentMessage' {'Codex messages'}
     'commandExecution' {'Commands'}
     'imageGeneration' {'Image generations'}
     default {Get-DisplayName $item.kind}
    }
    Show-Line ('    {0,-23} {1}' -f $label,$item.n)
   }
  }catch{Show-Line '    History unavailable.' Yellow}
 }else{Show-Line '  History database unavailable.'}
 if($files.logs){
  Show-Line "  $([IO.Path]::GetFileName($files.logs.path))" White
  Show-ChatCount logs logs 'Log entries'
 }
 Show-Line $divider DarkGray
 Show-Line '  Images in chat history' Cyan
 try{
  $media=@(Read-ChatData thread_history media)
  $paths=@($media | Where-Object {$_.path -and $_.path -ne '[embedded image]'} | Select-Object -ExpandProperty path -Unique)
  $embedded=@($media | Where-Object path -eq '[embedded image]').Count
  Show-Line "  Embedded  $embedded     File paths  $($paths.Count)"
  if($AllPaths){foreach($p in $paths){Show-Line "    $(Get-DisplayName $p)"}}
 }catch{Show-Line '  Image details unavailable.'}
 Show-Line $divider DarkGray
 Show-Line '  Git workspace today' Cyan
 try{
  if($cwd -notmatch '^[a-z]:\\' -or !(Test-Physical $cwd)){throw 'Missing'}
  $top=(Invoke-TreeGit $cwd @('rev-parse','--show-toplevel')).Replace('/','\')
  $list=(Invoke-TreeGit $cwd @('worktree','list','--porcelain','-z')) -split '\x00\x00'
  $main=($list[0] -split '\x00')[0].Substring(9).Replace('/','\')
  $kind=if($main -eq $top){'Main checkout'}else{'Linked worktree'}
  Show-Line "  $kind  $(Get-DisplayName $top)"
  if($main -ne $top){Show-Line "  Main checkout  $(Get-DisplayName $main)"}
  $branch=Invoke-TreeGit $cwd @('rev-parse','--abbrev-ref','HEAD')
  if($branch -eq 'HEAD'){$branch='No branch'}
  $head=Invoke-TreeGit $cwd @('rev-parse','--short','HEAD')
  Show-Line "  $(Get-DisplayName $branch)  $(Get-DisplayName $head)"
  foreach($record in $list){
   if(!$record.StartsWith('worktree ')){continue}
   $other=($record -split '\x00')[0].Substring(9).Replace('/','\')
   if($other -ne $top -and $other.StartsWith("$base\worktrees\",[StringComparison]::OrdinalIgnoreCase)){
    Show-Line "  Same repo only  $(Get-DisplayName $other)"
   }
  }
 }catch{Show-Line '  No Git checkout verified for this folder.'}
 Show-Line $divider DarkGray
 Show-Line '  Other links to this chat' Cyan
 foreach($label in 'Recorded file changes','Viewed images','Command folders','Related agents'){
  try{
   $entries=@(Read-ChatData thread_history $label | Where-Object {$_.path})
   Show-Line ('    {0,-23} {1}' -f $label,$entries.Count)
   if($AllPaths){foreach($entry in $entries){Show-Line "      $(Get-DisplayName $entry.path)"}}
  }catch{Show-Line "    $label unavailable"}
 }
 if(!$AllPaths){return}
 foreach($rel in 'generated_images','plans','attachments','thread-writer-locks'){
  $target=Join-Path $base "$rel\$id"
  if($rel -eq 'thread-writer-locks'){$target+='.lock'}
  if(Test-Physical $target){Show-Line "    $(Get-DisplayName $target)"}
 }
 $vis=Join-Path $base 'visualizations'
 if(Test-Physical $vis){
  foreach($day in (Get-ChildItem -LiteralPath $vis -Directory -ErrorAction SilentlyContinue | Where-Object {$_.Name -match '^\d{4}$' -and (Test-Physical $_.FullName)})){
   foreach($month in (Get-ChildItem -LiteralPath $day.FullName -Directory -ErrorAction SilentlyContinue | Where-Object {$_.Name -match '^\d\d$' -and (Test-Physical $_.FullName)})){
    foreach($d in (Get-ChildItem -LiteralPath $month.FullName -Directory -ErrorAction SilentlyContinue)){
     $target=Join-Path $d.FullName $id
     if($d.Name -match '^\d\d$' -and (Test-Physical $d.FullName) -and (Test-Physical $target)){Show-Line "    $(Get-DisplayName $target)"}
    }
   }
  }
 }
 $dbPaths=@($files.Values | ForEach-Object {$_.path})+@(Join-Path $base 'sqlite\codex.db')
 foreach($dbPath in $dbPaths){
  if(!(Test-Physical $dbPath)){continue}
  try{
   $links=Read-CatalogRows $dbPath "SELECT json_group_array(json_object('t',m.name,'c',p.name)) FROM sqlite_master m JOIN pragma_table_info(m.name) p WHERE m.type='table' AND p.name IN ('thread_id','parent_thread_id','child_thread_id','target_thread_id','session_id','attached_thread_parent_id')"
   foreach($link in $links){
    $t=$link.t;$c=$link.c
    if($t -notmatch '^[a-z_0-9]+$' -or $c -notmatch '^[a-z_]+$' -or $t -in 'logs','thread_turns','thread_items','thread_attachments'){continue}
    $n=Read-CatalogRows $dbPath "SELECT count(*) FROM [$t] WHERE [$c]='$id'"
    if($n){Show-Line "    $([IO.Path]::GetFileName($dbPath)) / $t.$c  $n"}
   }
  }catch{Show-Line "    Additional links unavailable in $([IO.Path]::GetFileName($dbPath))"}
 }
 if($cwd.StartsWith($chatRoot+'\',[StringComparison]::OrdinalIgnoreCase) -and $cwd.Substring($chatRoot.Length+1) -match '^\d{4}-\d\d-\d\d\\[\w-]+$'){
  $out=Join-Path $cwd 'outputs'
  if(Test-Physical $out){
   Show-Line $divider DarkGray
   Show-Line "  Workspace files  $(Get-DisplayName $out)" Cyan
   Get-ChildItem -LiteralPath $out -File -ErrorAction SilentlyContinue | ForEach-Object {Show-Line "    $(Get-DisplayName $_.Name)"}
  }
 }
}

function Show-InsideDatabases {
 $root=Get-InsideDatabaseRoot
 Show-Line "  $root" Gray
 $notes=[ordered]@{
  threads='1 chat ID, title, dates and file path'
  thread_attachments='No separate row for receipt.png'
  thread_turns='2 requests with times and status'
  thread_items='2 questions and 2 replies'
 }
 $found=$false
 $sql="SELECT json_group_array(name) FROM sqlite_master WHERE type='table' AND name IN ('threads','thread_attachments','thread_turns','thread_items')"
 if(Test-Physical $root){
  foreach($file in (Get-ChildItem -LiteralPath $root -File -Filter '*.sqlite' -ErrorAction SilentlyContinue |
    Where-Object {$_.Name -match '^(state|thread_history)_\d+\.sqlite$' -and (Test-Physical $_.FullName)} | Sort-Object Name)){
   $found=$true
   Show-Line "    +-- $($file.Name)" White
   try{$tables=@(Read-CatalogRows $file.FullName $sql | ForEach-Object {$_})}catch{$tables=@()}
   if(!$tables.Count){Show-Line '      No matching tables visible.';continue}
   foreach($key in $notes.Keys){
    if($tables -contains $key){Show-Line ('        {0,-20} {1}' -f $key,$notes[$key])}
   }
  }
 }
 if(!$found){Show-Line '    No matching chat databases found here.'}
}


function Wait-TourFrame([int]$Milliseconds){
 # Consume the Enter that reveals the page before Read-Host sees it.
 do{
  if([Console]::KeyAvailable){
   $press=[Console]::ReadKey($true)
   if($press.Key -eq 'Enter'){return $false}
   if($press.Key -eq 'Q'){ $tourInput.choice='q';return $false }
   if($press.Key -in 'P','L'){ $tourInput.choice=$press.KeyChar;return $false }
  }
  $delay=[Math]::Min(15,$Milliseconds)
  [Threading.Thread]::Sleep($delay)
  $Milliseconds-=$delay
 }while($Milliseconds -gt 0)
 return $true
}
function Show-Inside {
 $pages=@(
@'
#1 / 2    Let's walk through a real example.
-
!YOU     Two coffees at $4 each. Did I pay too much?
+        [ receipt.png ]   [ https://example.com/menu ]

                                    .------------------------.
           ( (         ) )          |         RECEIPT        |
            ) )       ( (           |------------------------|
+        .-------.  .-------.       |  Coffee      2 x $4.50 |
+        |       |) |       |)      |                        |
+        \_______/  \_______/       |  PAID            $9.00 |
         ---------  ---------       '~~^~~^~~^~~^~~^~~^~~^~~^'

>CODEX   Yep. The receipt says $4.50 per cup.
         That's 50 cents extra on each coffee.
-
!YOU     Can you put that in one line for me?

>CODEX   $9 paid - $8 on the menu = $1 extra.
+        +-- saved to outputs/comparison.txt
'@
@'
#2 / 2    So where did it all go?
-
+01   JSONL   |   What happened in the chat?
 Codex gives each chat an ID. Its JSONL file records events
 in order, one per line, including messages and tool results.

!In our example
 The file held both questions, both replies, the menu link
 and a full copy of receipt.png.
 @SESSION@

 Pasted screenshots may also leave a temporary copy here.
 @TEMP@
-
+02   SQLite   |   How do you find a chat again?
 Codex stores titles, dates and file paths in a database so it
 can list recent chats without opening every file. It also
 groups messages and actions by chat and by request.

!In our example
 One chat ID links the price check and the summary.
 @DATABASES@
-
+03   The saved reply
 We saved the final reply separately. Example path
+@OUTPUT@
-
!Want to see details for your biggest chat?
+Type L and press Enter to see the overview.
 We pick the non-archived chat where you sent the most messages.
'@
 )
 $paths=@{
  '@SESSION@'=Join-Path $base ('sessions\'+(Get-Date -Format 'yyyy-MM-dd').Replace('-','\')+'\rollout-*.jsonl')
  '@TEMP@'=Join-Path $env:TEMP 'codex-clipboard-*.png'
  '@OUTPUT@'=Join-Path $PWD.Path 'outputs\comparison.txt'
 }
 $paging=$Interactive -or (![Console]::IsOutputRedirected -and ![Console]::IsInputRedirected)
 $canAnimate=$paging -and $color -and $Host.Name -eq 'ConsoleHost' -and ![Console]::IsInputRedirected
 $index=0
 while($index -lt $pages.Count){
  $animate=$canAnimate
  $tourInput=@{choice=$null}
  if($paging){try{Clear-Host}catch{}}elseif($index){Show-Line ''}
  Show-Line '  How does Codex store your data?                  Windows' White
  Show-Line $divider DarkGray
  foreach($line in ($pages[$index] -split '\r?\n')){
   if($line -eq ' @DATABASES@'){Show-InsideDatabases;continue}
   if($line -eq '-') {Show-Line $divider DarkGray;continue}
   if(!$line){Show-Line '';continue}
   $tint=switch($line[0]){
    '#' {'Cyan'}
    '+' {'White'}
    '!' {'Cyan'}
    '>' {'Green'}
    default {'Gray'}
   }
   $text='  '+$line.Substring(1)
   if($line.Contains('@')){foreach($key in $paths.Keys){$text=$text.Replace($key,$paths[$key])}}
   if($animate -and $line[0] -in '#','!','>'){
    if($line.StartsWith('>CODEX')){$animate=Wait-TourFrame 320}
    for($pos=0;$pos -lt $text.Length;$pos++){
     if(!$animate){Write-Host $text.Substring($pos) -ForegroundColor $tint -NoNewline;break}
     $letter=$text[$pos]
     Write-Host $letter -ForegroundColor $tint -NoNewline
     $animate=Wait-TourFrame 9
    }
    Write-Host ''
   }else{
    Show-Line $text $tint
    if($animate){$animate=Wait-TourFrame 45}
   }
  }
  if(!$paging){$index++;continue}
  $prompt=if($index -eq 0){'  [Enter] Where did it go?   [Q] Exit'}
          else{'  [L] Chat overview   [P] Previous   [Enter] Finish   [Q] Exit'}
  $key=if($tourInput.choice){[string]$tourInput.choice}else{Read-CleanerChoice $prompt}
  if($null -eq $key -or $key -eq 'q'){return}
  if($index -eq 1 -and $key -eq 'l'){
   try{Clear-Host}catch{}
   $view=@{}
   do{
    try{
     try{Show-LongestChat -View $view}catch{Show-Line '  Chat details unavailable.' Yellow}
     $back=if($view.id){Read-CleanerChoice '  [D] Full details   [Enter] Back   [Q] Exit'}else{Read-CleanerChoice '  [Enter] Back   [Q] Exit'}
    }finally{if($view.display){$view.display.Dispose();$view.display=$null}}
    if(!$view.id -or $back -ne 'd'){break}
    try{Clear-Host}catch{}
    try{Show-LongestChat -Details -View $view}catch{Show-Line '  Chat details unavailable.' Yellow}
    $back=Read-CleanerChoice '  [A] All paths   [Enter] Overview   [Q] Exit'
    if($back -eq 'a'){
     try{Clear-Host}catch{}
     try{Show-LongestChat -AllPaths -View $view}catch{Show-Line '  Chat details unavailable.' Yellow}
     $back=Read-CleanerChoice '  [Enter] Overview   [Q] Exit'
    }
    if($null -eq $back -or $back -eq 'q'){return}
    try{Clear-Host}catch{}
   }while($true)
   if($null -eq $back -or $back -eq 'q'){return}
   continue
  }
  if($key -eq 'p'){$index=[Math]::Max(0,$index-1);continue}
  if($key -ne ''){continue}
  $index++
 }
}


function Format-Size([double]$Value){
 $u=0
 while($Value -ge 1000 -and $u -lt 4){$u++; $Value/=1000}
 '{0:0.##} {1}' -f $Value,@('B','KB','MB','GB','TB')[$u]
}
function Test-Physical([string]$Path,[hashtable]$Issue=$null){
 try{
  $p=[IO.Path]::GetFullPath($Path)
  while($p){
   if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){
    if($null -ne $Issue){$Issue.Path=$p;$Issue.Reason='Link or reparse point. Cannot verify the scan location.'}
    return $false
   }
   $p=[IO.Path]::GetDirectoryName($p)
  }
  return $true
 }catch{
  if($null -ne $Issue){
   $Issue.Path=if($p){$p}else{$Path}
   $Issue.Reason='Cannot verify path attributes. '+$_.Exception.GetBaseException().Message
  }
  return $false
 }
}
function Get-CodexProcess {
 Get-Process -ErrorAction Stop | Where-Object {$_.ProcessName -in 'Codex','codex-desktop','codex-app','codex-app-server'}
}
function Test-Open {return [bool](Get-CodexProcess)}
function Get-CodexSource($Process,[string]$ParentName){
 $path=$null
 try{$path=$Process.Path}catch{} # The executable can be inaccessible or already gone.
 if($ParentName -in 'Code','Code - Insiders' -or $path -match '\\\.vscode(-insiders)?\\extensions\\openai\.chatgpt-[^\\]+\\'){return 'VS Code extension'}
 if($ParentName -eq 'Cursor' -or $path -match '\\\.cursor\\extensions\\openai\.chatgpt-[^\\]+\\'){return 'Cursor extension'}
 if($ParentName -eq 'ChatGPT'){return 'ChatGPT desktop'}
 if($ParentName -in 'codex-desktop','codex-app' -or $Process.ProcessName -in 'codex-desktop','codex-app' -or $path -match '\\WindowsApps\\OpenAI\.Codex_'){return 'Codex desktop'}
 if($ParentName -in 'pwsh','powershell','cmd','bash' -or $path -match '\\node_modules\\@openai\\codex[^\\]*\\'){return 'Codex CLI'}
 return "$($Process.ProcessName).exe"
}
function Show-CodexProcesses($Processes){
 # Parent metadata is optional. Only the original process check determines the lock.
 $parents=@{}
 try{
  $filter=($Processes | ForEach-Object {"ProcessId = $($_.Id)"}) -join ' OR '
  foreach($row in (Get-CimInstance Win32_Process -Property ProcessId,ParentProcessId -Filter $filter -ErrorAction Stop)){
   $parents[[int]$row.ProcessId]=(Get-Process -Id $row.ParentProcessId -ErrorAction SilentlyContinue).ProcessName
  }
 }catch{}
 Show-Line '  Codex is still running:' Yellow
 foreach($proc in $Processes){
  $source=Get-CodexSource $proc $parents[$proc.Id]
  Show-Line "    - $source (PID: $($proc.Id))" White
 }
 Show-Line '  Close the listed apps or CLI sessions, then retry.' Yellow
}
$base=if($env:CODEX_HOME){$env:CODEX_HOME}else{Join-Path $env:USERPROFILE '.codex'}
$web=Join-Path $env:APPDATA 'Codex\web\Codex'
$logs=Join-Path $env:LOCALAPPDATA 'Codex\Logs'
$vault=Join-Path $env:USERPROFILE '.codex-cleaner-backups'
$defaultHome=Join-Path $env:USERPROFILE '.codex'
$custom=($base -ne $defaultHome -or !!$env:CODEX_SQLITE_HOME)
$config=Join-Path $base 'config.toml'
if((Test-Path -LiteralPath $config) -and (!(Test-Physical $config) -or (Select-String -LiteralPath $config -Pattern '^\s*(sqlite_home|log_dir)\s*=' -Quiet))){$custom=$true}
$rootFiles='^(\.codex-global-state\.json(\.bak)?|auth\.json|models_cache\.json|history\.jsonl|session_index\.jsonl(\.lock)?|transcription-history\.jsonl|realtime-voice-continuity\.json|version\.json|(\.codex-global-state|[a-z_]+_\d+)\.sqlite(-(wal|shm|journal))?)$'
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
# Codex manages memories as a separate Git repository. Only count it as kept space.
$memoryStore='^memories_1\.sqlite(?:-(?:wal|shm|journal))?$'
$groups=@('sessions','archived_sessions','sqlite','cache','dictation-history','automations')
$rolloutUuid='[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}'
$rolloutName='rollout-(?<day>\d{4}-\d\d-\d\d)T\d\d-\d\d-\d\d-(?<thread>'+$rolloutUuid+')(?:_'+$rolloutUuid+')?\.jsonl(?:\.zst)?$'
$rolloutPath='^(?:sessions\\\d{4}\\\d{2}\\\d{2}|archived_sessions)\\'+$rolloutName
$taskPattern='^automations\\[^\\]+\\automation\.toml$'
# Only a confirmed full reset may remove the primary login file. Never back it up or restore it.
$loginPath=Join-Path $base 'auth.json'
$protectedFilePattern='^(cap_sid|installation_id|\.?(auth|credentials|oauth|tokens?|access_token|refresh_token|id_token|api_key)(\..+)?)$'
function Test-Target([string]$Path,[bool]$Full,[hashtable]$ScanDirs=$null,[ref]$KeepExtra,[switch]$Existing){
 if($null -ne $KeepExtra){$KeepExtra.Value=$false}
 $leaf=[IO.Path]::GetFileName($Path)
 if($leaf -eq 'config.toml'){return $false}
 if($leaf -match $protectedFilePattern -and !($Full -and $Path -eq $loginPath)){return $false}
 if(![IO.Path]::IsPathRooted($Path) -or [IO.Path]::GetFullPath($Path) -cne $Path -or $Path.Substring(2).Contains(':') -or $Path -match '\\(\.git|worktrees|archived_worktrees)(\\|$)'){return $false}
 # Only the read-only planning pass shares parent checks between siblings.
 # Backup, removal and restore always walk the live path again.
 $parent=$dir=[IO.Path]::GetDirectoryName($Path)
 # For existing files combine Test-Physical and the repository walk.
 # Check reparse points all the way to the drive root, even above USERPROFILE.
 if($Existing -and ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint)){return $false}
 $checkRepo=$true
 while($dir){
  if($dir -eq $env:USERPROFILE){
   if(!$Existing){break}
   $checkRepo=$false
  }
  if(!$Existing -and $null -ne $ScanDirs -and $ScanDirs.ContainsKey($dir)){break}
  if($Existing -or [IO.Directory]::Exists($dir)){
   if([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint){return $false}
   if($checkRepo -and ([IO.Directory]::Exists($dir+'\.git') -or [IO.File]::Exists($dir+'\.git') -or ([IO.File]::Exists($dir+'\HEAD') -and [IO.Directory]::Exists($dir+'\objects') -and [IO.Directory]::Exists($dir+'\refs')))){return $false}
  }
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
  if($rel -match $taskPattern){return $true}
  if($rel -match '\.(sqlite|db)($|-)'){return ($rel.Replace('\','/') -cin $profiles.Keys)}
  if($rel -match $rolloutPath){return $true}

  if($rel -match '^cache\\computer-use\\computer-use-app-catalog\\[a-f0-9-]{36}\\(shell-apps|user-assist)\.json$'){return $true}
  if($rel -match '^cache\\(codex_apps_server_info|codex_apps_tools|codex_app_directory|computer-use|remote_plugin_catalog)\\([a-f0-9]{16,64}|shell-apps|user-assist)\.json$'){return $true}
  if($rel -match '^dictation-history\\[a-f0-9]{64}\\(metadata\.json|\d{10}\.chunk)$'){return $true}
  if($rel -eq 'log\codex-tui.log' -or $rel -match $rootFiles){return $true}
  # Only ordinary name mismatches are optional. Unsafe paths and databases returned above.
  if($null -ne $KeepExtra -and $rel -match '^(sessions|archived_sessions|cache|log|dictation-history)\\'){$KeepExtra.Value=$true}
 }
 return $false
}
$profileId='Windows / Codex local files v2'
# Each profile stores user_version followed by accepted sqlite_master digests.
$profiles=@{
  '.codex-global-state.sqlite'=@(1,'6fc4902af8bbfded4face7659bff9e4e189d3ae8c0fa5ae608d5c12383cf7365')
  'goals_1.sqlite'=@(0,'758b9c2afe51277993c8637035f4c1e016084d0b674eac3a94bdb231a56619a6')
  'logs_2.sqlite'=@(0,'b14713a82a9bd823d76ddc8d954a25243cf440cf729e6e02318babaaeaccec50')
  'memories_1.sqlite'=@(0,'06dfc540f9afe74e7e9f7d465d96856e4c2c6f06f44cef390b1275a3aa114583')
  'queue_1.sqlite'=@(0,'ea94752cdafcba36bde567df1efe92049576ce073e74d5f71bf052ead0659947')
  'state_5.sqlite'=@(0,'7764f4a982fdbb5979d2b64a3962b8258093d9ef11114f1b552a6a3fb815d04f')
  'thread_history_1.sqlite'=@(0,'dc42d74ac9c21dd9570d14683aad761967113bc18eccb771a604ee811a4dbd9c')
  'turn_metadata_1.sqlite'=@(4096,'8cf027890472354f9b9b95f08a5931be8c9cc936bb769b4a1b6a8bbb2bdfac72')
  'sqlite/codex-dev.db'=@(34,'2e9f1605e1c3b05bcd9889117ec1d7cdc2e83044ae25f0a4b3e145e091de26c2')
  'sqlite/codex.db'=@(34,'e98f793a14f2022ae5e7ab1aa3cdb88ec9d936fc56bdb04018485e375de47814','9fbd0885fce7017cf84d3c2fad3034105a2fefab1263dd8cf1be8590e2997270')
 }


$databasePrefix=[IO.Path]::GetFullPath($base).TrimEnd('\')+'\'
$walReviewed=@{}
$walSnapshot=@{}
$settled=@{}
function Get-DatabaseName([string]$Path){
 if($Path.StartsWith($databasePrefix,[StringComparison]::OrdinalIgnoreCase)){
  $rel=$Path.Substring($databasePrefix.Length).Replace('\','/')
  if($rel -cin $profiles.Keys){return $rel}
 }
}
function Assert-NoSidecars([string]$Path){
 foreach($suffix in '-wal','-shm','-journal'){
  if(Test-Path -LiteralPath ($Path+$suffix)){throw "Database changed. Close Codex and retry."}
 }
}
function Sync-Database([string]$Path,[string]$Name){
 $hasFrames=[IO.File]::Exists("$Path-wal") -and [IO.FileInfo]::new("$Path-wal").Length -gt 32
 $db=[CodexCleaner.WindowsSQLiteV3]::new($Path,$true)
 try{
  if($db.Query('PRAGMA journal_mode') -ne 'wal'){throw "Unexpected journal mode in $Name"}
  Assert-Schema $db $Name
  if($hasFrames -and [int]$db.Scalar('PRAGMA wal_checkpoint(PASSIVE)',1,$null) -le 0){throw "No valid WAL frames in $Name"}
  if($db.Query('PRAGMA wal_checkpoint(TRUNCATE)') -ne '0'){throw "Database busy. Close Codex and retry."}
 }finally{$db.Dispose()}
 Assert-NoSidecars $Path
}
# Reject open, linked, malformed and orphaned files. Never trust a stale shared-memory index.
# Only SQLite itself may consolidate the originals, and only after explicit confirmation.
function Read-WalGroup([string]$Path,[string]$Name,[string]$Action){
 $handles=@{}
 $stage=$null
 try{
  foreach($suffix in '','-wal','-shm'){
   $part=$Path+$suffix
   if($suffix -and !(Test-Path -LiteralPath $part)){continue}
   if(!(Test-Physical $part) -or ![IO.File]::Exists($part)){throw "Unsafe database file. $Name$suffix"}
   try{$stream=[IO.File]::Open($part,'Open','Read','None')}
   catch{throw "Database busy. Close Codex and its CLI, then press R."}
   $handles[$suffix]=$stream
   [CodexCleaner.WindowsSQLiteV3]::CheckLinks($stream)
  }
  $main=$handles['']
  $header=[byte[]]::new(32)
  if($main.Read($header,0,32) -ne 32 -or $header[18] -ne 2 -or $header[19] -ne 2){throw "Invalid WAL database. $Name"}
  $page=256*[int]$header[16]+$header[17]
  if($page -eq 1){$page=65536}
  $wal=$handles['-wal']
  $shm=$handles['-shm']
  if($shm -and (!$shm.Length -or $shm.Length%32768)){throw "Invalid shared memory file. $Name"}
  if($wal -and $wal.Length){
   if($wal.Read($header,0,32) -ne 32 -or [BitConverter]::ToString($header,0,8) -notmatch '^37-7F-06-8[23]-00-2D-E2-18$' -or
      [Net.IPAddress]::NetworkToHostOrder([BitConverter]::ToInt32($header,8)) -ne $page -or ($wal.Length-32)%($page+24)){throw "Invalid write-ahead log. $Name"}
  }
  if($Action -eq 'simulate'){$state.PendingWal=$true;return}
  if($Action -eq 'final' -or $Action -eq 'compact'){throw 'Database reopened. Close Codex and retry.'}
  $signature=foreach($suffix in '','-wal','-shm'){
   $stream=$handles[$suffix]
   if(!$stream){'-';continue}
   $stream.Position=0
   $sha=[Security.Cryptography.SHA256]::Create()
   try{[BitConverter]::ToString($sha.ComputeHash($stream))}finally{$sha.Dispose()}
   $stream.Position=0
  }
  if($Action -eq 'settle'){
   if($walReviewed[$Path] -ne ($signature -join '/')){throw "Database changed. Review again. $Name"}
  }else{
   # Validate committed WAL data on a private copy, never on a stale immutable main file.
   $candidate=Join-Path $base ('.cleaner-'+[guid]::NewGuid().ToString('N')+'.tmp')
   foreach($suffix in '','-wal'){
    if(!$handles[$suffix]){continue}
    $out=[IO.File]::Open($candidate+$suffix,'CreateNew','Write','None')
    $stage=$candidate
    try{$handles[$suffix].CopyTo($out)}finally{$out.Dispose()}
   }
   Sync-Database $stage $Name
   $result=Read-Database $stage $Name
   $walReviewed[$Path]=$signature -join '/'
   if($Action -ne 'check'){$walSnapshot[$Path]=Get-Digest $stage}
   return $result
  }
 }finally{
  foreach($stream in $handles.Values){$stream.Dispose()}
  if($stage){
   foreach($suffix in '','-wal','-shm','-journal'){
    $temp=$stage+$suffix
    if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}
   }
  }
 }
 if(Test-Open){throw 'Close Codex and its CLI.'}
 Sync-Database $Path $Name
 if($walSnapshot[$Path] -ne (Get-Digest $Path)){throw "WAL checkpoint differs from the verified copy. $Name"}
 $settled[$Path]=$true
 Read-Database $Path $Name
}


function Initialize-WindowsSQLite {
 if('CodexCleaner.WindowsSQLiteV3' -as [type]){return}
 $dll=Join-Path ([Environment]::SystemDirectory) 'winsqlite3.dll'
 if(![IO.File]::Exists($dll)){throw 'Windows SQLite is unavailable. Cannot verify databases.'}
 # Bind only the system DLL. Use UTF-8 filenames and UTF-16 SQL on both PowerShell editions.
 $code=@'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace CodexCleaner {
 public sealed class WindowsSQLiteV3 : IDisposable {
  const string Library = @"__WINDOWS_SQLITE__";
  const CallingConvention C = CallingConvention.Cdecl;
  [DllImport(Library, CallingConvention=C)] static extern int sqlite3_open_v2(byte[] path, out IntPtr db, int flags, IntPtr vfs);
  [DllImport(Library, CallingConvention=C)] static extern int sqlite3_close(IntPtr db);
  [DllImport(Library, CallingConvention=C)] static extern IntPtr sqlite3_errmsg16(IntPtr db);
  [DllImport(Library, CallingConvention=C, CharSet=CharSet.Unicode, ExactSpelling=true)]
  static extern int sqlite3_prepare16_v2(IntPtr db, string sql, int length, out IntPtr statement, IntPtr tail);
  [DllImport(Library, CallingConvention=C)] static extern int sqlite3_step(IntPtr statement);
  [DllImport(Library, CallingConvention=C)] static extern int sqlite3_finalize(IntPtr statement);
  [DllImport(Library, CallingConvention=C)] static extern IntPtr sqlite3_column_text16(IntPtr statement, int column);

  [StructLayout(LayoutKind.Sequential)]
  struct FileInfoNative {
   public uint Attributes;
   public System.Runtime.InteropServices.ComTypes.FILETIME Created, Accessed, Modified;
   public uint Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
  }
  [DllImport("kernel32.dll")] static extern bool GetFileInformationByHandle(SafeFileHandle file, out FileInfoNative info);
  public static void CheckLinks(FileStream stream) {
   FileInfoNative info;
   if(!GetFileInformationByHandle(stream.SafeFileHandle, out info) || info.Links != 1)
    throw new IOException("Linked or unreadable file: " + stream.Name);
  }

  IntPtr db;
  FileStream guard;
  public WindowsSQLiteV3(string path, bool writable) : this(path, writable, false) {}
  public WindowsSQLiteV3(string path, bool writable, bool catalog) {
   if(catalog && writable) throw new ArgumentException("The catalog is read-only.");
   try {
    // Only the catalog shares with live writers. Reset verification still excludes them.
    if(path!=":memory:" || !writable){
     guard = File.Open(path, FileMode.Open, FileAccess.Read, catalog ? FileShare.ReadWrite : FileShare.Read);
     CheckLinks(guard);
     if(writable){guard.Dispose(); guard=null;}
    }
    const int ReadOnly=1, ReadWrite=2, UriFlag=64;
    string name = writable ? path : new Uri(path).AbsoluteUri + (catalog ? "?mode=ro" : "?immutable=1");
    int flags = writable ? ReadWrite : ReadOnly | UriFlag;
    Check(sqlite3_open_v2(Encoding.UTF8.GetBytes(name + "\0"), out db, flags, IntPtr.Zero));
    Query("PRAGMA trusted_schema=OFF");
    if(Query("PRAGMA trusted_schema")!="0") throw new IOException("Windows SQLite does not support trusted_schema.");
   } catch {Dispose(); throw;}
  }
  void Check(int rc) {
   if(rc!=0) throw new IOException("SQLite " + rc + ": " + (db==IntPtr.Zero ? "open failed" : Marshal.PtrToStringUni(sqlite3_errmsg16(db))));
  }
  // Statements either return one scalar or no rows. Multiple integrity errors must fail closed.
  [DllImport(Library, CallingConvention=C, CharSet=CharSet.Unicode, ExactSpelling=true)]
  static extern int sqlite3_bind_text16(IntPtr stmt, int index, string text, int bytes, IntPtr destructor);
  public string Query(string sql) {return Scalar(sql,0,null);}
  public string Scalar(string sql, int column, string input) {
   if(db==IntPtr.Zero) throw new ObjectDisposedException("SQLite");
   IntPtr stmt;
   Check(sqlite3_prepare16_v2(db, sql, -1, out stmt, IntPtr.Zero));
   if(stmt==IntPtr.Zero) throw new IOException("Empty SQLite statement.");
   try {
    if(!String.IsNullOrEmpty(input)) Check(sqlite3_bind_text16(stmt,1,input,checked(input.Length*2),new IntPtr(-1)));
    int rc=sqlite3_step(stmt);
    string result=null;
    if(rc==100){
     result=Marshal.PtrToStringUni(sqlite3_column_text16(stmt,column));
     rc=sqlite3_step(stmt);
     if(rc==100) throw new IOException("Unexpected SQLite result rows.");
    }
    if(rc!=101) Check(rc);
    return result;
   } finally {sqlite3_finalize(stmt);}
  }
  public void Dispose() {
   if(db!=IntPtr.Zero){sqlite3_close(db); db=IntPtr.Zero;}
   if(guard!=null){guard.Dispose(); guard=null;}
  }
  public static void ReplaceDatabase(string stage, string file) { File.Replace(stage,file,null); }
 }
}
'@
 Add-Type -TypeDefinition $code.Replace('__WINDOWS_SQLITE__',$dll)
}

function Assert-Schema($Db,[string]$Name){
 # Preserve the compact JSON representation used by the existing schema hashes.
 $sql=@'
SELECT json_group_array(json_object('type',type,'name',name,'tbl_name',tbl_name,'sql',sql))
FROM (SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name)
'@
 $rows=$Db.Query($sql)
 $sha=[Security.Cryptography.SHA256]::Create()
 try{$hash=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($rows))).Replace('-','')}
 finally{$sha.Dispose()}
 $expected=$profiles[$Name]
 if($Db.Query('PRAGMA user_version') -ne [string]$expected[0] -or $hash -notin $expected[1..($expected.Count-1)]){throw "Unexpected SQLite schema in $Name"}
}

function Read-Database([string]$Path,[string]$Name){
 if($Name -cnotin $profiles.Keys){throw "Unknown database in backup. $Name"}
 if(!(Test-Physical $Path) -or ![IO.File]::Exists($Path)){throw "Missing or linked database $Name"}
 $db=[CodexCleaner.WindowsSQLiteV3]::new($Path,$false)
 try{
  Assert-Schema $db $Name
  if($Action -ne 'check' -and $db.Query('PRAGMA quick_check') -cne 'ok'){throw "Damaged $Name"}
  # For reset, read committed metadata from the verified copy, including WAL frames.
  if($Mode -eq 'reset' -and $Action -eq 'verify'){Read-ResetMetadata $db $Name}
  if($Name -ceq 'logs_2.sqlite'){
   if($db.Query("SELECT count(*) FROM logs WHERE typeof(ts)!='integer' OR ts<=0 OR ts>CAST(strftime('%s','now') AS INTEGER)+86400") -ne '0'){throw 'Unexpected log timestamps'}
   return @{
    old=[long]$db.Query("SELECT count(*) FROM logs WHERE ts < $cutoff")
    free=([long]$db.Query('PRAGMA freelist_count'))*([long]$db.Query('PRAGMA page_size'))
   }
  }
 }finally{$db.Dispose()}
}

# Desktop mirrors project definitions and preferences in both JSON files and SQLite.
# Use the same key list for chat data in both stores. Leave unrelated preferences alone.
$historyKeys=@(
 'prompt-history','chatgpt-conversation-prompt-drafts-v2','codex-dictation-feedback-messages-v1',
 'composer-prompt-drafts-v2','composer-response-annotation-drafts-v1','composer-retained-documents-v1',
 'draft-thread-identities-v1','app-server-pinned-thread-order-v1','chatgpt-conversation-resume-tokens-v1',
 'client-thread-bindings-v1','desktop-last-route-v1','files-content-search-history','pinned-thread-ids',
 'plan-feedback-by-thread-v1','projectless-thread-ids','pull-request-attachment-records-v3','queued-follow-ups',
 'recent-workspace-files-v3','sidebar-expanded-thread-lists-v1','sidebar-project-thread-orders',
 'thread-descriptions-v1','thread-project-assignments','thread-project-membership-host-ids',
 'thread-user-activity-times-v1','electron-thread-read-state-v1','unified-sidebar-pinned-order-v1'
)
$historyWhere="key IN ('"+($historyKeys -join "','")+"') OR key GLOB 'thread-tab-route*' OR key GLOB 'thread-client-id*' OR key GLOB 'thread-reference*' OR key GLOB 'pending-side-chat-*' OR key GLOB 'composer-prompt-drafts-*'"
function Clear-PreferenceCopy([string]$Path){
 $utf8=[Text.UTF8Encoding]::new($false,$true)
 $json=[IO.File]::ReadAllText($Path,$utf8)
 if(!$json -or $json.Contains([char]0)){throw 'Invalid desktop preferences.'}
 $db=[CodexCleaner.WindowsSQLiteV3]::new(':memory:',$true)
 try{
  if($db.Scalar('SELECT json_type(?1)',0,$json) -ne 'object'){throw 'Invalid desktop preferences.'}
  $paths=foreach($key in $historyKeys){"'$.$key'";"'$.electron-persisted-atom-state.$key'"}
  $clean=$db.Scalar("SELECT json_remove(?1,$($paths -join ','))",0,$json)
  if(!$clean -or $db.Scalar('SELECT json_type(?1)',0,$clean) -ne 'object'){throw 'Could not verify desktop preferences.'}
  [IO.File]::WriteAllText($Path,$clean,$utf8)
 }finally{$db.Dispose()}
}


# Only local IDs are eligible. Explicit local search keys also identify stale
# chats from older resets. Keep remote hosts and retained automation targets.
function Clear-ThreadSettings($Db){
 $local=@{}
 foreach($id in $chatInfo.Keys){$local[$id]=$true}
 foreach($file in $plan){
  if($file.FullName.StartsWith($databasePrefix,[StringComparison]::OrdinalIgnoreCase) -and $file.FullName.Substring($databasePrefix.Length) -match $rolloutPath){
   $local[$Matches.thread]=$true
  }
 }
 $keys=$Db.Query("SELECT json_group_array(DISTINCT key) FROM settings WHERE key GLOB 'search-mcp-context:*'")
 $removed=0
 foreach($key in (ConvertFrom-Json -InputObject $keys)){
  if($key -cmatch ('^search-mcp-context:\[\s*"local"\s*,\s*"('+$rolloutUuid+')"\s*\]$')){
   $id=$Matches[1]
   if(!$linked[$id]){
    $local[$id]=$true
    $null=$Db.Scalar('DELETE FROM settings WHERE key=?1',0,$key)
    $removed+=[long]$Db.Query('SELECT changes()')
   }
  }
 }
 $drop=@($local.Keys | Where-Object {$_ -match "^$rolloutUuid$" -and !$linked[$_]})
 if(!$drop.Count){return $removed}
 $null=$Db.Query('CREATE TEMP TABLE reset_ids(id TEXT PRIMARY KEY COLLATE NOCASE)')
 $null=$Db.Scalar('INSERT INTO reset_ids SELECT value FROM json_each(?1)',0,(ConvertTo-Json -InputObject $drop -Compress))
 # Keep JSON types and unrelated fields intact. Walk migration lists backwards
 # so removing an array entry never changes the index of the next removal.
 # Desktop scopes pending assignments by "local:<Codex home>". Match only
 # direct array elements for this home, using SQLite's JSON path escaping.
 $paths=$Db.Scalar(@'
SELECT json_group_array(json_object('k',k,'p',p,'v',v)) FROM (
 SELECT DISTINCT s.key k,j.fullkey p,CASE WHEN typeof(j.key)='integer' THEN j.atom END v
 FROM settings s,json_tree(CASE WHEN json_valid(s.value) THEN s.value END) j
 WHERE ((s.key='heartbeat-thread-permissions-by-id'
         OR s.key GLOB 'electron-owner-value:thread-projectless-output-directories:?*'
         OR s.key GLOB 'electron-owner-value:thread-workspace-root-hints:?*')
        AND j.path='$' AND j.key IN (SELECT id FROM reset_ids))
    OR (s.key GLOB 'electron-owner-value:app-server-projects-migration-by-host:?*'
        AND (j.path IN ('$','$.local') OR j.path GLOB '$.local.*' OR j.path GLOB '$.local[[]*'
             OR (typeof(j.key)='integer' AND j.type='text'
                 AND j.path = '$.' || json_quote(?1) || '.pendingThreadAssignmentIds'))
        AND (j.key IN (SELECT id FROM reset_ids)
             OR (typeof(j.key)='integer' AND j.atom IN (SELECT id FROM reset_ids))))
 ORDER BY j.id DESC
)
'@,0,('local:'+$defaultHome))
 foreach($entry in (ConvertFrom-Json -InputObject $paths)){
  $null=$Db.Scalar(@'
UPDATE settings SET value=json_remove(value,json_extract(?1,'$.p'))
WHERE key=json_extract(?1,'$.k') AND CASE WHEN json_valid(value) THEN
 json_type(value,json_extract(?1,'$.p')) IS NOT NULL AND
 (json_extract(?1,'$.v') IS NULL OR json_extract(value,json_extract(?1,'$.p'))=json_extract(?1,'$.v')) END
'@,0,(ConvertTo-Json -InputObject $entry -Compress))
 }
 return $removed
}

# Named user tables are cleared only after their complete schema matches a reviewed profile.
# Retain migration history so Codex does not rerun already applied migrations.
function Clear-DatabaseCopy([string]$Path,[string]$Name){
 $db=[CodexCleaner.WindowsSQLiteV3]::new($Path,$true)
 try{
  Assert-Schema $db $Name
  $journal=$db.Query('PRAGMA journal_mode')
  $appId=$db.Query('PRAGMA application_id')
  if($journal -cnotin 'wal','delete' -or $db.Query('PRAGMA journal_mode=DELETE') -cne 'delete'){throw "Unsupported journal in $Name"}
  $tables=$db.Query("SELECT group_concat(name,',') FROM (SELECT name FROM sqlite_master WHERE type='table' ORDER BY name='queued_thread_revisions',name)").Split(',')
  $keep=@('_sqlx_migrations','codex_schema_migrations','settings','local_app_server_feature_enablement','projects','project_roots','thread_sections','remote_control_enrollments')
  if(!$deleteTasks){$keep+='automations'}
  $filters=@{}
  if($linked.Count){
   # Bind the ID list as data. Only chat state survives, never queues or run history.
   $ids=ConvertTo-Json -InputObject @($linked.Keys) -Compress
   $inList='IN (SELECT value FROM json_each(?1))'
   $filters.threads="id $inList"
   foreach($t in 'thread_dynamic_tools','thread_attachments','thread_read_receipts','thread_turns','thread_items','thread_history_projection_state','thread_realtime_items','local_thread_catalog','thread_timeline_ledger'){
    $filters[$t]="thread_id $inList"
   }
   $filters.turns="rollout $inList"
   $filters.facts="turn IN (SELECT id FROM turns WHERE rollout $inList)"
  }
  $saved=@{}
  foreach($table in $tables){
   if($table -cnotmatch '^[a-zA-Z0-9_]+$'){throw "Unexpected table in $Name"}
   if($table -in $keep){$saved[$table]=$db.Query("SELECT count(*) FROM [$table]")}
  }
  $null=$db.Query('PRAGMA foreign_keys=ON')
  $null=$db.Query('BEGIN IMMEDIATE')
  try{
   $null=$db.Query('PRAGMA defer_foreign_keys=ON')
   if('settings' -in $tables){
    $null=$db.Query("DELETE FROM settings WHERE $historyWhere")
    $saved['settings']=[long]$saved['settings']-[long]$db.Query('SELECT changes()')
    $saved['settings']-=(Clear-ThreadSettings $db)
   }
   foreach($table in $tables){
    if($table -in $keep -or $table.StartsWith('sqlite_')){continue}
    if($filters[$table]){
     $condition=$filters[$table]
     $saved[$table]=$db.Scalar("SELECT count(*) FROM [$table] WHERE $condition",0,$ids)
     $null=$db.Scalar("DELETE FROM [$table] WHERE NOT coalesce(($condition),0)",0,$ids)
    }else{$null=$db.Query("DELETE FROM [$table]")}
   }
   if('sqlite_sequence' -in $tables){
    $null=$db.Query("DELETE FROM sqlite_sequence WHERE name NOT IN ('$($keep -join "','")')")
   }
   $null=$db.Query('COMMIT')
  }catch{try{$null=$db.Query('ROLLBACK')}catch{};throw}
  $null=$db.Query('VACUUM')
  if($db.Query("PRAGMA journal_mode=$journal") -ne $journal -or $db.Query('PRAGMA application_id') -ne $appId){throw "Database metadata changed in $Name"}
  Assert-Schema $db $Name
  foreach($table in $tables){
   if($table.StartsWith('sqlite_')){continue}
   $expected=if($saved.ContainsKey($table)){$saved[$table]}else{'0'}
   if($db.Query("SELECT count(*) FROM [$table]") -ne $expected){throw "Row check failed in $Name"}
  }
  if($db.Query('PRAGMA integrity_check') -cne 'ok' -or $null -ne $db.Query('PRAGMA foreign_key_check')){throw "Integrity check failed in $Name"}
 }finally{$db.Dispose()}
 Assert-NoSidecars $Path
}
function Reset-LocalState {
 Initialize-WindowsSQLite
 $stages=@{}
 $before=@{}
 $replaced=0
 try{
  foreach($file in $stateTargets.Values){
   $p=$file.FullName
   $name=Get-DatabaseName $p
   if($jsonTargets.ContainsKey($p) -or $p -eq $sessionIndex){$name=$file.Name}
   if(!$name -or !(Test-Physical $p) -or !(Test-Target $p $true) -or (Test-Open)){throw 'Database unavailable. Retry with Codex closed.'}
   Assert-NoSidecars $p
   $before[$p]=Get-Digest $p
   $stage=$p+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
   [IO.File]::Copy($p,$stage,$false)
   $stages[$p]=$stage
   if(!(Test-Physical $stage) -or (Get-Digest $stage) -ne $before[$p]){throw "Copy changed. $name"}
   Show-Step 'Preparing local data' $stages.Count $stateTargets.Count $p
   if($p -eq $sessionIndex){
    $lines=foreach($line in [IO.File]::ReadLines($stage)){
     if(!$line.Trim()){continue}
     $row=ConvertFrom-Json -InputObject $line
     if($row.id -and $linked[[string]$row.id]){$line}
    }
    [IO.File]::WriteAllLines($stage,[string[]]@($lines),[Text.UTF8Encoding]::new($false))
   }elseif($jsonTargets.ContainsKey($p)){Clear-PreferenceCopy $stage}
   else{Clear-DatabaseCopy $stage $name}
  }
  Assert-Plan
  foreach($p in $stages.Keys){
   $stage=$stages[$p]
   if(!(Test-Physical $stage) -or !(Test-Physical $p) -or !(Test-Target $p $true) -or (Get-Digest $p) -ne $before[$p] -or (Test-Open)){throw 'Database changed. Reset stopped.'}
   Assert-NoSidecars $p
   [CodexCleaner.WindowsSQLiteV3]::ReplaceDatabase($stage,$p)
   $replaced++
  }
 }catch{throw "Reset stopped. $replaced of $($stateTargets.Count) state files updated. $($_.Exception.Message)"}
 finally{
  foreach($stage in $stages.Values){
   foreach($suffix in '','-shm','-wal','-journal'){
    $tmp=$stage+$suffix
    if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}
   }
  }
 }
}


function Compress-DiagnosticLog($Report,[string]$Snapshot,[long]$Cutoff){
 $name='logs_2.sqlite'
 $file=Join-Path $base $name
 $stage=$file+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
 $original=Get-Digest $file
 if($Snapshot -ne '-' -and (Get-Digest (Join-Path $Snapshot '0.bin')) -ne $original){throw 'Original changed since backup'}
 if(!$Report.old -and !$Report.free){throw 'No maintenance needed'}
 [IO.File]::Copy($file,$stage,$false)
 try{
  if(!(Test-Physical $stage) -or (Get-Digest $stage) -ne $original){throw 'Log database changed'}
  $db=[CodexCleaner.WindowsSQLiteV3]::new($stage,$true)
  try{
   Assert-Schema $db $name
   $journal=$db.Query('PRAGMA journal_mode')
   if($journal -cnotin 'wal','delete' -or $db.Query('PRAGMA journal_mode=DELETE') -cne 'delete'){throw 'Unexpected journal mode'}
   $count=[long]$db.Query('SELECT count(*) FROM logs')
   $null=$db.Query("DELETE FROM logs WHERE ts < $Cutoff")
   if([long]$db.Query('SELECT changes()') -ne $Report.old){throw 'Unexpected log count'}
   $null=$db.Query('VACUUM')
   if($db.Query("PRAGMA journal_mode=$journal") -cne $journal){throw 'Journal mode changed'}
   Assert-Schema $db $name
   if($db.Query('PRAGMA integrity_check') -cne 'ok' -or [long]$db.Query('SELECT count(*) FROM logs') -ne ($count-$Report.old)){throw 'Log verification failed'}
  }finally{$db.Dispose()}
  if(!(Test-Physical $file) -or (Get-Digest $file) -ne $original -or (Test-Open)){throw 'Log database changed or Codex reopened'}
  foreach($suffix in '-wal','-shm','-journal'){
   if((Test-Path -LiteralPath ($file+$suffix)) -or (Test-Path -LiteralPath ($stage+$suffix))){throw 'Log database is busy'}
  }
  [CodexCleaner.WindowsSQLiteV3]::ReplaceDatabase($stage,$file)
 }finally{if([IO.File]::Exists($stage)){[IO.File]::Delete($stage)}}
}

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
 # Codex leaves this empty marker on disk after exit. Probe it without
 # creating, modifying or removing it. All other SQLite names stay in scope.
 $dbs=@(foreach($item in (Get-ChildItem -LiteralPath $base -Force)){
  if($item.Name -ceq '.sqlite-maintenance.lock'){
   if($item.PSIsContainer -or !(Test-Physical $item.FullName)){throw 'Unexpected maintenance marker. Leave it in place.'}
   Initialize-WindowsSQLite
   try{$probe=[IO.File]::Open($item.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)}
   catch{throw 'Database maintenance lock is busy or inaccessible. Close Codex and retry.'}
   try{
    [CodexCleaner.WindowsSQLiteV3]::CheckLinks($probe)
    if($probe.Length -ne 0){throw 'Unexpected maintenance marker. Leave it in place.'}
   }finally{$probe.Dispose()}
  }elseif($item.Name -match '\.(sqlite|db)($|-)'){$item}
 })
 if((Test-Path -LiteralPath $sqlDir)){$dbs+=@(Get-ChildItem -LiteralPath $sqlDir -Force)}
 if(!$dbs.Count -and $Mode -ne 'database'){
  if($Snapshot -eq '-'){return}
  $manifest=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $Snapshot 'manifest.json')))
  $savedDb=$manifest.Files | Where-Object {
   $_.Path.StartsWith($base+'\',[StringComparison]::OrdinalIgnoreCase) -and $_.Path -match '\.(sqlite|db)($|-)'
  } | Select-Object -First 1
  if(!$savedDb){return}
 }
 Initialize-WindowsSQLite
 $cutoff=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-86400L*$Days
 if(Test-Open){throw 'Close Codex and its CLI.'}
 if($Action -in 'verify','restore'){Write-Host '  Checking databases...'}
 $prefix=[IO.Path]::GetFullPath($base).TrimEnd('\')+'\'
 if($Snapshot -ne '-'){
  $manifest=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $Snapshot 'manifest.json')))
  $index=0
  foreach($entry in $manifest.Files){
   $slot=$index
   $index++
   if(!$entry.Path.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){continue}
   $rel=$entry.Path.Substring($prefix.Length).Replace('\','/')
   if($rel -match '\.(sqlite|db)($|-)'){$null=Read-Database (Join-Path $Snapshot "$slot.bin") $rel}
  }
 }
 $report=$null
 $groupsWithWal=@{}
 $mains=@{}
 foreach($item in $dbs){
  $rel=$item.FullName.Substring($prefix.Length).Replace('\','/')
  if($Mode -in 'reset','simulate' -and $rel -match $memoryStore){continue}
  if($Mode -eq 'database' -and $rel -notmatch '^logs_2\.sqlite($|-)'){continue}
  if($rel -cmatch '^(.+)-(shm|wal)$' -and $Matches[1] -cin $profiles.Keys){
   $groupsWithWal[$Matches[1]]=$true
  }elseif($rel -cin $profiles.Keys){$mains[$rel]=$item}
  else{throw "Unknown database or SQLite sidecar $rel"}
 }
 foreach($name in $groupsWithWal.Keys){
  if(!$mains.ContainsKey($name)){throw "Orphan SQLite files for $name"}
 }
 foreach($rel in $mains.Keys){
  $item=$mains[$rel]
  if($Mode -eq 'restore' -and !$known.ContainsKey($item.FullName)){continue}
  if($Mode -eq 'reset' -and !$dbTargets.ContainsKey($item.FullName)){throw 'Database list changed. Review again.'}
  if($groupsWithWal[$rel]){
   $result=Read-WalGroup $item.FullName $rel $Action
  }else{
   if($Action -eq 'settle' -and $walReviewed.ContainsKey($item.FullName)){throw 'Database changed. Review again.'}
   $result=Read-Database $item.FullName $rel
  }
  if($result){$report=$result}
 }
 if($Mode -eq 'database' -and !$report){throw 'Missing logs_2.sqlite'}
 if(Test-Open){throw 'Close Codex and its CLI.'}
 if($Action -eq 'compact'){
  Compress-DiagnosticLog $report $Snapshot $cutoff
  if(Test-Open){throw 'Codex reopened during compaction. Check the log database.'}
 }
 return $report
}
function Show-Step($Label,$Index,$Total,$Path){
 $preview=$Mode -eq 'simulate'
 # Keep explicit previews detailed. Limit real batch output even when piped.
 if(!$preview -and $Label -in 'Backup','Removed' -and $Total -gt 100 -and $Index -ne 1 -and $Index -ne $Total -and ($Index % 100) -ne 0){return}
 if($preview){$Label="DRY RUN | $Label"}
 if(($Interactive -or $preview) -and ![Console]::IsOutputRedirected){
  if(!$preview -and $Index -gt 1 -and $Index -lt $Total -and $progressTimer.ElapsedMilliseconds -lt 80){return}
  $progressTimer.Restart()
  $width=[Math]::Max(20,[Math]::Min(88,[Console]::WindowWidth-2))
  $line="  $Label  $Index/$Total"
  if($preview -or $Index -lt $Total){$line+="  $([IO.Path]::GetFileName($Path))"}
  $frame=[char]13+$line.PadRight($width).Substring(0,$width)
  if($preview){
   # Repaint in place, with at most 40 short pauses per operation.
   [Console]::Write($frame)
   if(!$Plain -and ($Index-1) % [Math]::Ceiling($Total/40.0) -eq 0){
    [Threading.Thread]::Sleep(30)
   }
  }else{Write-Host $frame -NoNewline -ForegroundColor Cyan}
  if($Index -eq $Total){Write-Host ''}
 }else{Show-Line "  [$Label $Index/$Total] $Path"}
}
# Keep diagnostics bounded even when a whole tree is outside the reset rules.
function Add-ScanIssue([string]$Path,[string]$Reason,[switch]$Reference,[switch]$Unsafe){
 if($Reference){$state.Incomplete=$true}
 if($Unsafe){$state.Unsafe=$true}
 $state.IssueCount++
 if($state.Issues.Count -lt 3){
  $state.Issues+=("  $(Get-DisplayName $Reason)" + [Environment]::NewLine + "    $($Path -replace '[\p{Cc}\u202a-\u202e\u2066-\u2069]',' ')")
 }
}
function Get-ScanReport([string]$Heading){
 $lines=@($Heading)+$state.Issues
 $remaining=$state.IssueCount-$state.Issues.Count
 if($remaining -eq 1){$lines+="  ... and 1 more scan issue."}elseif($remaining -gt 1){$lines+="  ... and $remaining more scan issues."}
 return $lines -join [Environment]::NewLine
}
function Assert-Plan {
 if($state.Incomplete -or $state.Unsafe){throw (Get-ScanReport 'Incomplete scan. No changes allowed.')}
 foreach($item in $plan){
  $f=[IO.FileInfo]::new($item.FullName)
  if(!(Test-Target $f.FullName $reset -Existing) -or !$f.Exists -or $f.Length -ne $item.Length -or $f.LastWriteTimeUtc -ne $item.LastWriteTimeUtc -or $f.CreationTimeUtc -ne $item.CreationTimeUtc){throw "File changed or unsafe. $f"}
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
 if($free -lt $required){throw "$Purpose. Insufficient space. Need $(Format-Size ($required-$free)) more. Nothing removed."}
}
function Show-BackupInfo {
 Show-Line '  Backups are unencrypted. Keep them private.'
 Show-Line '  The backup takes up space until you delete it.'
}
function Show-BackupResult([string]$Path){
 if(!$Path){return}
 Show-Line $divider DarkGray
 Show-Line '  Backup saved in this folder' Cyan
 Show-Line "  $Path" White
 Show-Line '  Open Codex and check that everything works.'
 Show-Line '  If you no longer need this backup, you can delete this folder.'
}

function Get-FileStamp([string]$Path){
 $item=[IO.FileInfo]::new($Path)
 if(!$item.Exists){throw 'File missing.'}
 return "$($item.Length)/$($item.LastWriteTimeUtc.Ticks)/$($item.CreationTimeUtc.Ticks)"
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
 Write-Host "  Copying and checking sizes of $($Items.Count) files..."
 foreach($f in $Items){
  $p=$f.FullName
  if($f.Name -match $protectedFilePattern -or !(Test-Target $p $Full -Existing)){throw "Unsafe backup path: $p"}
  $out=[IO.Path]::Combine($dest,"$($records.Count).bin")
  [IO.File]::Copy($p,$out,$false)
  $size=[IO.FileInfo]::new($out).Length
  if($size -ne $f.Length -or (Get-FileStamp $p) -ne "$($f.Length)/$($f.LastWriteTimeUtc.Ticks)/$($f.CreationTimeUtc.Ticks)"){throw 'Source changed during backup.'}
  Show-Step Backup ($records.Count+1) $Items.Count $p
  $records.Add([ordered]@{File="$($records.Count).bin";Path=$p;Bytes=$size})
 }
 # Publish only a completed manifest. No second pass over the file contents.
 $pending=Join-Path $dest 'pending.json'
 $json=ConvertTo-Json -InputObject ([ordered]@{Version=3;Profile=$profileId;Reset=$Full;Files=$records}) -Depth 5
 [IO.File]::WriteAllText($pending,$json)
 [IO.File]::Move($pending,(Join-Path $dest 'manifest.json'))
 $script:lastBackup=$dest
 if(!$Interactive){Write-Host "  Backup saved: $dest"}
}
function Restore-Snapshot {
 if(!(Test-Physical $vault)){Write-Host '  No backup directory.';return}
 $sets=@(Get-ChildItem -LiteralPath $vault -Directory | Where-Object {$_.Name -match '^\d{8}-\d{6}-[a-f0-9]{8}$' -and (Test-Physical (Join-Path $_.FullName 'manifest.json'))} | Sort-Object CreationTimeUtc -Descending)
 if(!$sets.Count){Write-Host '  No completed backups.';return}
 for($i=0;$i -lt $sets.Count;$i++){Write-Host "  [$($i+1)] $($sets[$i].Name)"}
 $choice=Read-CleanerChoice '  Backup number (Enter cancels)'
 if($choice -notmatch '^[1-9]\d{0,6}$' -or [int]$choice -gt $sets.Count){return}
 $dir=$sets[[int]$choice-1].FullName
 $marker=Join-Path $dir 'manifest.sha256'
 $manifestPath=Join-Path $dir 'manifest.json'
 $m=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($manifestPath))
 if($m.Version -notin 2,3 -or $m.Profile -cnotin $profileId,'Windows MSIX 26.1212.5555.0 | CLI 0.165.0 | SQLite v1 (10 DBs)' -or $m.Reset -isnot [bool] -or !$m.Files.Count){throw 'Incomplete, damaged or incompatible backup.'}
 if($m.Version -eq 2 -and (!(Test-Physical $marker) -or [IO.File]::ReadAllText($marker) -ne (Get-Digest $manifestPath))){throw 'Incomplete, damaged or incompatible backup.'}
 $stamps=@{}
 if($m.Reset -and $custom){throw 'Custom storage paths detected. Restore manually.'}
 $prior=New-Object 'System.Collections.Generic.List[object]'
 $known=@{}
 $sources=@{}
 $restoreBytes=0L
 $otherDrives=@{}
 $i=0
 foreach($file in $m.Files){
  $p=$file.Path
  if($m.Version -eq 3 -and $file.File -cne "$i.bin"){throw 'Invalid backup file number.'}
  $src=Join-Path $dir "$i.bin";$i++
  if([IO.Path]::GetFileName($p) -match $protectedFilePattern){continue}
  if(!(Test-Target $p $m.Reset) -or $known.ContainsKey($p) -or !(Test-Physical $src) -or ![IO.File]::Exists($src)){throw "Invalid path or damaged backup: $p"}
  if($m.Version -eq 2){
   if((Get-Digest $src) -ne $file.Hash){throw "Invalid path or damaged backup: $p"}
  }elseif($null -eq $file.Bytes -or [IO.FileInfo]::new($src).Length -ne $file.Bytes){throw "Invalid size or damaged backup: $p"}
  $stamps[$p]=Get-FileStamp $src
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
   $known[$p]=Get-FileStamp $p
   $prior.Add([IO.FileInfo]::new($p))
  }
 }
 $files=@($m.Files | Where-Object {$sources.ContainsKey($_.Path)})
 $i=$files.Count
 if(!$i){Write-Host '  No files to restore.';return}
 $null=Assert-Profile $dir restore $m.Reset
 Write-Host "  Checked $i backup files / $dir"
 Write-Host "  RESTORE will overwrite $($prior.Count) existing files without a backup."
 Write-Host '  Other files stay in place. If interrupted, restore can be partial.'
 $confirm=Read-CleanerChoice '  Type RESTORE to continue or V to view destination paths'
 if($confirm -eq 'v'){
  foreach($file in $files){
   $label=if($known[$file.Path]){'Replace'}else{'Create'}
   Write-Host "  [$label] $($file.Path)"
  }
  $confirm=Read-CleanerChoice '  Type RESTORE to continue'
 }
 if($confirm -cne 'RESTORE'){return}
 if(Test-Open){throw 'Close Codex first.'}
 foreach($entry in $prior){
  if((Get-FileStamp $entry.FullName) -ne $known[$entry.FullName]){throw 'Destination changed.'}
 }
 $null=Assert-Profile $dir settle $m.Reset
 foreach($entry in $prior){
  if($settled[$entry.FullName]){$entry.Refresh();$known[$entry.FullName]=Get-FileStamp $entry.FullName}
 }
 foreach($drive in $otherDrives.Keys){Assert-Space $otherDrives[$drive].Bytes $otherDrives[$drive].Count "Restore on $drive" $drive}
 if($restoreBytes){Assert-Space $restoreBytes $i 'Restore working space'}
 $null=Assert-Profile $dir final $m.Reset
 if(Test-Open){throw 'Close Codex first.'}

 $i=0
 foreach($file in $files){
  $p=$file.Path
  if(!(Test-Physical $sources[$p]) -or (Get-FileStamp $sources[$p]) -ne $stamps[$p]){throw 'Backup changed.'}
  if(!(Test-Target $p $m.Reset)){throw "Destination changed: $p"}
  $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p))
  if(!(Test-Target $p $m.Reset)){throw "Destination changed: $p"}
  $stage=Join-Path ([IO.Path]::GetDirectoryName($p)) ([IO.Path]::GetRandomFileName())
  try{
   [IO.File]::Copy($sources[$p],$stage,$false)
   if([IO.FileInfo]::new($stage).Length -ne [IO.FileInfo]::new($sources[$p]).Length -or (Get-FileStamp $sources[$p]) -ne $stamps[$p] -or ($m.Version -eq 2 -and (Get-Digest $stage) -ne $file.Hash)){throw "Invalid staged copy: $p"}
   if(Get-DatabaseName $p){Assert-NoSidecars $p}
   if($known[$p]){
    if(!(Test-Physical $p) -or (Get-FileStamp $p) -ne $known[$p]){throw "Destination changed: $p"}
    Initialize-WindowsSQLite
    [CodexCleaner.WindowsSQLiteV3]::ReplaceDatabase($stage,$p)}
   else{[IO.File]::Move($stage,$p)}
  }finally{if([IO.File]::Exists($stage)){[IO.File]::Delete($stage)}}
  $i++
  Show-Step Restored $i $files.Count $p
 }
 Write-Host "  Restored $i files."
}
function Get-ResetWorkingBytes {
 $total=0L
 $biggest=0L
 foreach($file in $stateTargets.Values){
  $total+=$file.Length
  $biggest=[math]::Max($biggest,$file.Length)
 }
 return $total+2*$biggest
}

# Deliberately separate simulation from all write paths, including WAL checkpointing.
function Show-ResetSimulation {
 if($Interactive){try{Clear-Host}catch{}}
 Show-Line '  DRY RUN   /   Preview only. No files will change.' Cyan
 Show-Line $divider DarkGray
 $working=Get-ResetWorkingBytes
 try{
  if($backup){Assert-Space ($backupBytes+$working) ($backupItems.Count+$stateTargets.Count) 'Backup and working space'}
  elseif($working){Assert-Space $working $stateTargets.Count 'Reset working space'}
 }catch{Show-Line "  [!] $($_.Exception.Message)" Yellow}
 if($backup){
  $i=0
  foreach($item in $backupItems){$i++;Show-Step Backup $i $backupItems.Count $item.FullName}
 }
 $i=0
 foreach($path in $stateTargets.Keys){$i++;Show-Step 'Clear history' $i $stateTargets.Count $path}
 $i=0
 foreach($item in $plan){
  if($stateTargets.ContainsKey($item.FullName)){continue}
  $i++
  Show-Step Remove $i ($plan.Count-$stateTargets.Count) $item.FullName
 }
 $i=0
 foreach($tree in $selectedTrees){
  $i++
  Show-Step 'Remove worktree' $i $selectedTrees.Count $tree.Path
 }
 Show-Line $divider DarkGray
 Show-Line '  Dry run complete. No files changed. No backup created.' Green
 $when=if($backup){'Potential savings after backup removal'}else{'Potential savings without a backup'}
 Show-Line ('  {0,-40}{1,26}' -f $when,"Up to $(Format-Size $bytes)") White
}


function Get-CliLabel {
 # Inspect the command PowerShell resolves, without running any launcher from PATH.
 try{
  $cmd=Get-Command codex -CommandType ExternalScript,Application -ErrorAction Stop | Select-Object -First 1
  $version=$null
  if($cmd.Name -in 'codex.ps1','codex.cmd','codex'){
   $manifest=Join-Path (Split-Path -LiteralPath $cmd.Source) 'node_modules\@openai\codex\package.json'
   $info=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($manifest))
   if($info.name -ceq '@openai/codex'){$version=$info.version}
  }elseif($cmd.Name -eq 'codex.exe'){
   $version=[Diagnostics.FileVersionInfo]::GetVersionInfo($cmd.Source).ProductVersion
  }
  if($version -match '^\d+\.\d+\.\d+(\.\d+)?([-+][a-z0-9.-]+)?$'){return "CLI $version"}
  return 'CLI unknown'
 }catch [System.Management.Automation.CommandNotFoundException]{return 'CLI not found'}
 catch{return 'CLI unknown'}
}

function Get-DesktopLabel {
 # The Appx module is unavailable in some PowerShell 7 hosts.
 try{
  $version=(Get-AppxPackage -Name OpenAI.Codex -ErrorAction Stop | Select-Object -First 1).Version
  if($version -match '^\d+(\.\d+){2,3}$'){return "Codex Desktop $version"}
 }catch{}
 try{
  $key='HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages'
  $versions=foreach($pkg in (Get-ChildItem -LiteralPath $key -ErrorAction Stop)){
   if($pkg.PSChildName -match '^OpenAI\.Codex_(\d+\.\d+\.\d+\.\d+)_\w+__2p2nqsd0c76g0$'){[version]$Matches[1]}
  }
  if($versions){return "Codex Desktop $(($versions | Sort-Object -Descending | Select-Object -First 1))"}
 }catch{}
 return 'Codex Desktop (version unknown)'
}

# Count retained files for the overview only. Never include these paths in a reset.
function Measure-KeptFolder([string]$Path) {
 if(![IO.Directory]::Exists($Path) -or !(Test-Physical $Path)){return 0L}
 $size=0L
 $dirs=[Collections.Generic.Stack[IO.DirectoryInfo]]::new()
 $dirs.Push([IO.DirectoryInfo]::new($Path))
 while($dirs.Count){
  $dir=$dirs.Pop()
  try{
   foreach($entry in $dir.EnumerateFileSystemInfos()){
    if($entry.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
    if($entry -is [IO.FileInfo]){$size+=$entry.Length}else{$dirs.Push($entry)}
   }
  }catch{$state.Partial=$true}
 }
 return $size
}

# Read only the metadata needed for the list and the reset choice.
function Read-LocalTasks {
 $root=Join-Path $base 'automations'
 if(!(Test-Path -LiteralPath $root -ErrorAction Stop)){return}
 if(!(Test-Physical $root)){throw 'Linked folder'}
 foreach($folder in (Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction Stop)){
  if(!(Test-Physical $folder.FullName)){throw 'Linked folder'}
  $path=Join-Path $folder.FullName 'automation.toml'
  if(![IO.File]::Exists($path)){continue}
  if(!(Test-Physical $path)){throw 'Linked definition'}
  $fields=@{id=$folder.Name}
  $delimiter=$null
  foreach($line in [IO.File]::ReadLines($path)){
   # Ignore multiline prompt bodies, including lines resembling task metadata.
   if($delimiter){
    if($line.Contains($delimiter)){$delimiter=$null}
    continue
   }
   if($line -match '^\s*[\w-]+\s*=\s*("{3}|''{3})'){
    if(!$line.Substring($Matches[0].Length).Contains($Matches[1])){$delimiter=$Matches[1]}
    continue
   }
   if($line -match '^\s*(id|name|status|rrule|target_thread_id)\s*=\s*"((?:[^"\\]|\\.)*)"\s*(?:#.*)?$'){
    $fields[$Matches[1]]=[regex]::Unescape($Matches[2])
   }elseif($line -match '^\s*(id|name|status|rrule|target_thread_id)\s*=\s*''([^'']*)'''){
    $fields[$Matches[1]]=$Matches[2]
   }
  }
  [pscustomobject]$fields
 }
}
function Add-ResetTask($Task){
 $id=[string]$Task.id
 if(!$id){throw 'Missing automation ID. Check local definitions.'}
 if(!$tasks.ContainsKey($id) -or $Task.name){$tasks[$id]=$Task}
 if($Task.target_thread_id){$linked[[string]$Task.target_thread_id]=$true}
}
function Read-ResetMetadata($Db,[string]$Name){
 if($Name -in 'sqlite/codex.db','sqlite/codex-dev.db'){
  $rows=$Db.Query("SELECT json_group_array(json_object('id',id,'name',name,'target_thread_id',target_thread_id)) FROM automations")
  foreach($task in (ConvertFrom-Json -InputObject $rows)){Add-ResetTask $task}
 }elseif($Name -eq 'state_5.sqlite'){
  # title may contain a private first prompt. Only show explicit names.
  $rows=$Db.Query("SELECT json_group_array(json_object('id',id,'name',name,'cwd',cwd)) FROM threads")
  foreach($row in (ConvertFrom-Json -InputObject $rows)){$chatInfo[$row.id]=$row}
 }
}
function Get-ResetTaskExamples {
 $names=@{}
 if($linked.Count -and [IO.File]::Exists($sessionIndex) -and (Test-Physical $sessionIndex)){
  foreach($line in [IO.File]::ReadLines($sessionIndex)){
   try{$row=ConvertFrom-Json -InputObject $line
    if($row.id -and $linked[$row.id]){$names[$row.id]=$row.thread_name}
   }catch{continue}
  }
 }
 foreach($task in ($tasks.Values | Get-Random -Count 3)){
  $name=if($task.name){$task.name}else{$task.id}
  $id=[string]$task.target_thread_id
  $title=''
  if($id){
   $title=$chatInfo[$id].name
   if(!$title){$title=$names[$id]}
   if(!$title){$title='ID '+$id.Substring(0,[Math]::Min(8,$id.Length))}
  }
  [pscustomobject]@{Automation=(Get-DisplayName $name);Chat=(Get-DisplayName $title)}
 }
}
function Show-ResetTasks($Examples,$Display){
 Show-Line "  Local automations: $($tasks.Count)" Cyan
 foreach($example in $Examples){
  Show-Line "    - $(Format-CatalogText $example.Automation $Display)" White
  if($example.Chat){Show-Line "      Chat: $(Format-CatalogText $example.Chat $Display)"}
 }
}
function Read-TaskChoice($Examples){
 while($true){
  $answer=Read-CleanerChoice '  Automations [K/d]    [Q] Cancel'
  if($answer -ne 'v'){return $answer}
  try{$Examples | Out-GridView -Title 'Codex Cleaner  /  Automations and linked chats' -Wait | Out-Null}
  catch{Write-Warning 'Separate window unavailable. Press Q to cancel.'}
 }
}
function Protect-TaskFiles {
 $folders=@{}
 foreach($id in $linked.Keys){
  $cwd=([string]$chatInfo[$id].cwd -replace '^\\\\\?\\','').TrimEnd('\')
  if($cwd){$folders[$cwd]=$true}
 }
 $found=@{}
 for($i=$plan.Count-1;$i -ge 0;$i--){
  $f=$plan[$i]
  $path=$f.FullName
  $label=$null
  if($path.StartsWith($databasePrefix,[StringComparison]::OrdinalIgnoreCase)){
   $rel=$path.Substring($databasePrefix.Length)
   if($rel -match $taskPattern){$label='Automations'}
   elseif($rel -match $rolloutPath -and $linked[$Matches.thread]){
    $found[$Matches.thread]=$true
    $label='Chats (sessions, archived_sessions)'
   }elseif($path -eq $sessionIndex -and $linked.Count){$stateTargets[$path]=$f}
  }elseif($path.StartsWith($chatRoot+'\',[StringComparison]::OrdinalIgnoreCase)){
   $parts=$path.Substring($chatRoot.Length+1).Split('\')
   if($folders["$chatRoot\$($parts[0])\$($parts[1])"]){$label='Work and outputs (Documents\Codex)'}
  }
  if($label){
   $totals[$label]-=$f.Length
   if(!$totals[$label]){$totals.Remove($label)}
   $plan.RemoveAt($i)
  }
 }
 if($found.Count -lt $linked.Count){Show-Line "  Missing local chats: $($linked.Count-$found.Count). Reset cannot recover them." Yellow}
}

function Get-DisplayName([string]$Text){
 # Treat imported names as text, never terminal control sequences.
 return ($Text -replace '[\p{Cc}\u202a-\u202e\u2066-\u2069]',' ' -replace '\s+',' ').Trim()
}
function Read-CatalogRows($Path,$Sql){
 if(![IO.File]::Exists($Path)){return}
 if(!(Test-Physical $Path)){throw 'Linked database'}
 $live=[IO.File]::Exists("$Path-wal")
 if($live -and (!(Test-Physical "$Path-wal") -or !(Test-Physical "$Path-shm"))){throw 'Unavailable WAL'}
 Initialize-WindowsSQLite
 $db=[CodexCleaner.WindowsSQLiteV3]::new($Path,$false,$live)
 try{
  $null=$db.Query('PRAGMA query_only=ON')
  $json=$db.Query($Sql)
 }finally{$db.Dispose()}
 if($json){ConvertFrom-Json -InputObject $json}
}

function Get-LocalCatalog {
 $threads=@{}
 $tasks=@{}
 $projects=@{}
 $partial=$false
 $index=Join-Path $base 'session_index.jsonl'
 if([IO.File]::Exists($index)){
  try{
   if(!(Test-Physical $index)){throw 'Linked index'}
   foreach($line in [IO.File]::ReadLines($index)){
    if(!$line.Trim()){continue}
    try{
     $row=ConvertFrom-Json -InputObject $line
     if($row.id -notmatch '^[a-f0-9-]{36}$'){continue}
     $date=if($row.updated_at){([datetime]$row.updated_at).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss')}else{''}
     $threads[$row.id]=@{name=$row.thread_name;date=$date}
    }catch{$partial=$true}
   }
  }catch{$partial=$true}
 }
 # Include unnamed rollouts, archived sessions and compressed chats even without SQLite.
 foreach($group in 'sessions','archived_sessions'){
  $root=Join-Path $base $group
  if(![IO.Directory]::Exists($root)){continue}
  try{
   if(!(Test-Physical $root)){throw 'Linked folder'}
   $dirs=[Collections.Generic.Stack[string]]::new()
   $dirs.Push($root)
   while($dirs.Count){
    foreach($file in ([IO.DirectoryInfo]$dirs.Pop()).GetFileSystemInfos()){
     if($file.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
     if($file -is [IO.DirectoryInfo]){
      if($file.Name -match '^\d{2,4}$'){$dirs.Push($file.FullName)}
     }elseif($file.Name -match ('^'+$rolloutName)){
      $id=$Matches.thread
      if(!$threads[$id]){$threads[$id]=@{date=$Matches.day}}
      $threads[$id].archived=$group -eq 'archived_sessions'
     }
    }
   }
  }catch{$partial=$true}
 }
 $dbRoot=if($env:CODEX_SQLITE_HOME){$env:CODEX_SQLITE_HOME}else{$base}
 $stateFile=Join-Path $dbRoot 'state_5.sqlite'
 # In Codex, title may contain the first prompt. Only request the explicit name.
 try{
  $sql="SELECT json_group_array(json_object('id',id,'name',name,'date',updated_at,'archived',archived,'agent',source LIKE '%subagent%','pinned',is_pinned)) FROM threads"
  foreach($row in (Read-CatalogRows $stateFile $sql)){
   if(!$row.id){continue}
   if(!$row.name){$row.name=$threads[$row.id].name}
   # Some Windows SQLite builds return NULL for datetime(...,'localtime').
   if($null -ne $row.date){
    $row.date=[DateTimeOffset]::FromUnixTimeSeconds([long]$row.date).LocalDateTime.ToString('yyyy-MM-dd HH:mm:ss',[Globalization.CultureInfo]::InvariantCulture)
   }else{$row.date=$threads[$row.id].date}
   $threads[$row.id]=$row
  }
 }catch{$partial=$true}
 try{
  foreach($row in (Read-CatalogRows $stateFile "SELECT json_group_array(json_object('id',id,'name',name)) FROM projects")){
   if($row.name){$projects[$row.id]=$row.name}
  }
 }catch{$partial=$true}
 $prefs=Join-Path $base '.codex-global-state.json'
 if([IO.File]::Exists($prefs)){
  try{
   if(!(Test-Physical $prefs)){throw 'Linked settings'}
   $data=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($prefs))
   # Desktop may keep both a legacy project ID and its newer SQLite ID.
   # Only merge an explicit, unambiguous mapping to a project in this catalog.
   $aliases=@{}
   foreach($hostMap in $data.'app-server-project-id-by-legacy-project-id-by-host'.PSObject.Properties){
    foreach($link in $hostMap.Value.PSObject.Properties){
     if($projects.ContainsKey([string]$link.Value)){
      $aliases[$link.Name]=@($aliases[$link.Name])+@($link.Value)
     }
    }
   }
   foreach($entry in $data.'local-projects'.PSObject.Properties){
    if(!$entry.Value.name -or $projects.ContainsKey($entry.Name)){continue}
    if(@($aliases[$entry.Name] | Where-Object {$_} | Sort-Object -Unique).Count -eq 1){continue}
    $projects[$entry.Name]=$entry.Value.name
   }
  }catch{$partial=$true}
 }
 try{
  foreach($task in (Read-LocalTasks)){$tasks[$task.id]=$task}
 }catch{$partial=$true}
 try{
  $sql="SELECT json_group_array(json_object('id',id,'name',name,'status',status,'rrule',rrule,'target_thread_id',target_thread_id)) FROM automations"
  foreach($task in (Read-CatalogRows (Join-Path $base 'sqlite\codex.db') $sql)){
   if($task.id){$tasks[$task.id]=$task}
  }
 }catch{$partial=$true}

 $groups=[ordered]@{Chats=@();Archived=@();Automations=@();Projects=@();'Agent tasks'=@()}
 $counts=@{}
 foreach($row in $threads.Values){
  $label=Get-DisplayName $row.name
  if($label){$counts[$label]++}
 }
 foreach($id in ($threads.Keys | Sort-Object {$threads[$_].date}, {$_} -Descending)){
  $row=$threads[$id]
  $section=if($row.agent){'Agent tasks'}elseif($row.archived){'Archived'}else{'Chats'}
  $name=Get-DisplayName $row.name
  $short=$id -replace '^.*(.{8})$','$1'
  if(!$name){$name="Untitled $short"}
  elseif($counts[$name] -gt 1){$name+="  [$short]"}
  if($row.pinned){$name='[Pinned] '+$name}
  if($row.agent -and $row.archived){$name='[Archived] '+$name}
  $groups[$section]+=('{0,-10}  {1}' -f ($row.date -split ' ')[0],$name)
 }
 foreach($task in ($tasks.Values | Sort-Object name)){
  $frequency=if($task.rrule -match 'FREQ=([A-Z]+)'){$Matches[1].ToLowerInvariant()}else{'scheduled'}
  if($task.rrule -match 'INTERVAL=([0-9]+)' -and $Matches[1] -ne '1'){$frequency=$task.rrule}
  $target=if($task.target_thread_id){'linked chat'}else{'no linked chat'}
  $groups.Automations+=Get-DisplayName "$($task.name)  [$($task.status) / $frequency / $target]"
 }
 $duplicateNames=@{}
 foreach($label in $projects.Values){$duplicateNames[$label]++}
 $groups.Projects=@(foreach($id in $projects.Keys){
  $label=Get-DisplayName $projects[$id]
  if($duplicateNames[$projects[$id]] -gt 1){$label+="  [$($id -replace '^.*(.{8})$','$1')]"}
  $label
 })
 $groups.Projects=@($groups.Projects | Sort-Object)
 return @{Items=$groups;Partial=$partial}
}
function Initialize-CatalogDisplay {
 if('CodexCleaner.CatalogDisplay' -as [type]){return}
 $icu=Join-Path ([Environment]::SystemDirectory) 'icu.dll'
 if(![IO.File]::Exists($icu)){return}
 $code=@'
using System;
using System.Runtime.InteropServices;
using System.Text;
namespace CodexCleaner {
 public sealed class CatalogDisplay : IDisposable {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  struct Font {
   public int Size, Index;
   public short Width, Height;
   public int Family, Weight;
   [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string Face;
  }
  [DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int id);
  [DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder name, int size);
  [DllImport("kernel32.dll")] static extern bool GetCurrentConsoleFontEx(IntPtr h, bool max, ref Font f);
  [DllImport("kernel32.dll")] static extern bool SetCurrentConsoleFontEx(IntPtr h, bool max, ref Font f);
  [DllImport(@"ICU_DLL", CallingConvention=CallingConvention.Cdecl, CharSet=CharSet.Unicode, ExactSpelling=true)]
  static extern int ubiditransform_transform(IntPtr ctx, string src, int length, [Out] char[] dest, int capacity,
    byte inLevel, int inOrder, byte outLevel, int outOrder, int mirror, uint shaping, ref int error);

  // Classic conhost paints individual cells. Shape the title in visual order only for display.
  public static string Visual(string text) {
   var dest = new char[text.Length + 1];
   int error = 0;
   // Default paragraph direction, logical to LTR cells, mirror brackets, U_SHAPE_LETTERS_SHAPE.
   int n = ubiditransform_transform(IntPtr.Zero, text, text.Length, dest, dest.Length, 0xfe, 0, 0, 1, 1, 8, ref error);
   if (error > 0 || n < 1 || n > dest.Length) return text;
   return new string(dest,0,n).Replace("\u200c","").Replace("\u200d","");
  }

  readonly IntPtr handle = GetStdHandle(-11);
  Font original;
  bool restore;
  public bool Enabled { get; private set; }
  public CatalogDisplay() {
   var name = new StringBuilder(64);
   GetClassName(GetConsoleWindow(), name, name.Capacity);
   if (name.ToString() != "ConsoleWindowClass" || Visual("\u0686\u062a") == "\u0686\u062a") return;
   original.Size = Marshal.SizeOf(typeof(Font));
   if (!GetCurrentConsoleFontEx(handle, false, ref original)) return;
   var current = original;
   if (original.Face != "Courier New") {
    current.Face = "Courier New";
    current.Family = 54; current.Index = 0; current.Width = 0;
    restore = SetCurrentConsoleFontEx(handle, false, ref current);
    if (!restore || !GetCurrentConsoleFontEx(handle, false, ref current)) return;
   }
   Enabled = current.Face == "Courier New";
  }
  public void Dispose() {
   if (restore) SetCurrentConsoleFontEx(handle, false, ref original);
   restore = false;
  }
 }
}
'@
 Add-Type -TypeDefinition ($code.Replace('ICU_DLL',$icu))
}

function New-CatalogDisplay($Names){
 if($Plain -or [Console]::IsOutputRedirected -or $env:WT_SESSION -or $Host.Name -ne 'ConsoleHost'){return}
 if(!($Names -match '[\u0600-\u06ff]')){return}
 try{
  Initialize-CatalogDisplay
  if('CodexCleaner.CatalogDisplay' -as [type]){return [CodexCleaner.CatalogDisplay]::new()}
 }catch{} # The separate window still supports Unicode without ICU.
}
function Format-CatalogText([string]$Text,$Display){
 if(!$Display.Enabled -or $Text -notmatch '[\u0600-\u06ff]'){return $Text}
 # Keep dates, pinned markers, short IDs and automation status outside the RTL title.
 if($Text -match '^((?:\d{4}-\d\d-\d\d  | {12})?(?:\[(?:Pinned|Archived)\] )*)(.*?)( {1,2}\[[^\[\]]+\])?$'){
  $prefix=$Matches[1];$name=$Matches[2];$suffix=$Matches[3]
  return $prefix+[CodexCleaner.CatalogDisplay]::Visual($name)+$suffix
 }
 return $Text
}
function Show-NamesWindow($Groups){
 # Legacy console fonts may lack Persian glyphs. Use Windows text rendering on request.
 $rows=foreach($section in $Groups.Keys){
  foreach($text in $Groups[$section]){
   $date='';$name=$text
   if($section -in 'Chats','Archived','Agent tasks' -and $text -match '^(\d{4}-\d\d-\d\d)  (.*)$'){
    $date=$Matches[1];$name=$Matches[2]
   }
   [pscustomobject]@{Section=$section;Updated=$date;Name=$name}
  }
 }
 $rows | Out-GridView -Title 'Codex Cleaner  /  My chats  /  Local only' -Wait
}
function Show-LocalCatalog($Navigation=$null) {
 if($Navigation){Show-Line '  Reading local names...' Cyan}
 $catalog=Get-LocalCatalog
 $sections=@($catalog.Items.Keys)
 if(!$Navigation){
  foreach($key in $sections){
   Show-Line "  $key ($($catalog.Items[$key].Count))" Cyan
   foreach($line in $catalog.Items[$key]){Show-Line "  $line" White}
  }
  if($catalog.Partial){Show-Line '  Some local records could not be read.' Yellow}
  return
 }
 $display=New-CatalogDisplay $(foreach($key in $sections){$catalog.Items[$key]})
 try{
  Show-CatalogPages $catalog $Navigation $display
 }finally{if($display){$display.Dispose()}}
}
function Show-CatalogPages($Catalog,$Navigation,$Display){
 $sections=@($catalog.Items.Keys)
 $tab=0;$page=0;$filter=''
 $limit=12
 while($true){
  try{Clear-Host}catch{}
  $key=$sections[$tab]
  $items=$catalog.Items[$key]
  if($filter){$items=@($items | Where-Object {$_.IndexOf($filter,[StringComparison]::OrdinalIgnoreCase) -ge 0})}
  $pages=[Math]::Max(1,[int][Math]::Ceiling($items.Count/$limit))
  Show-Line ('  {0,-40}{1,26}' -f 'MY CHATS  /  LOCAL ONLY',"Page $($page+1) of $pages") Cyan
  Show-Line $divider DarkGray
  $groups=$catalog.Items
  Show-Line "  [1] Chats ($($groups.Chats.Count))   [2] Archived ($($groups.Archived.Count))   [3] Automations ($($groups.Automations.Count))" White
  Show-Line "  [4] Projects ($($groups.Projects.Count))   [5] Agent tasks ($($groups.'Agent tasks'.Count))" White
  Show-Line $divider DarkGray
  Show-Line "  $key ($($items.Count))  $(Format-CatalogText $filter $Display)" Cyan
  if(!$items.Count){Show-Line '  No entries.'}
  for($i=$page*$limit;$i -lt [Math]::Min($items.Count,($page+1)*$limit);$i++){
   Show-Line ('  {0,3}  {1}' -f ($i+1),(Format-CatalogText $items[$i] $Display)) White
  }
  if($catalog.Partial){Show-Line '  Some local records could not be read.' Yellow}
  Show-Line $divider DarkGray
  Show-Line '  [V] Open in a separate window' Cyan
  $answer=Read-CleanerChoice '  [N] Next   [P] Prev   [S] Search   [Enter] Back   [Q] Quit'
  if($answer -eq 'v'){
   try{Show-NamesWindow $groups}
   catch{$null=Read-CleanerChoice '  Window unavailable. Press Enter to return'}
   continue
  }
  if(!$answer){return}
  if($answer -eq 'q'){$navigation.Quit=$true;return}
  if($answer -match '^[1-5]$'){$tab=[int]$answer-1;$page=0;$filter=''}
  if($answer -eq 'n' -and $page+1 -lt $pages){$page++}
  if($answer -eq 'p' -and $page){$page--}
  if($answer -eq 's'){$filter=Get-DisplayName (Read-CleanerChoice '  Search this section (Enter clears)');$page=0}
 }
}

function Read-Continue {
 if(!$Interactive){return $true}
 return ((Read-CleanerChoice '  [Enter] Continue    [Q] Cancel') -eq '')
}
function Show-Phase($Number,$Title){
 if($Interactive){try{Clear-Host}catch{}}
 Show-Line ''
 $badge=if($simulate){'DRY RUN'}else{'FULL RESET'}
 Show-Line ('  STEP [{0}/5]  {1,-38} {2,14}' -f $Number,$Title,$badge) Cyan
 Show-Line $divider DarkGray
}

# Keep Git diagnostics separate from machine-readable, NUL-delimited output.
function Invoke-TreeGit($Directory,[string[]]$Arguments){
 $info=[Diagnostics.ProcessStartInfo]::new()
 if(!$script:treeGit){$script:treeGit=(Get-Command git.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source}
 $info.FileName=$script:treeGit
 $info.WorkingDirectory=$Directory
 $info.UseShellExecute=$false
 $info.CreateNoWindow=$true
 $info.RedirectStandardOutput=$true
 $info.RedirectStandardError=$true
 $info.StandardOutputEncoding=[Text.UTF8Encoding]::new($false,$true)
 foreach($key in @($info.EnvironmentVariables.Keys)){
  if($key -like 'GIT_*'){$info.EnvironmentVariables.Remove($key)}
 }
 $info.EnvironmentVariables['GIT_TERMINAL_PROMPT']='0'
 $info.EnvironmentVariables['GIT_NO_LAZY_FETCH']='1'
 $info.Arguments='--no-optional-locks --no-replace-objects -c core.fsmonitor=false -c core.untrackedCache=false -c core.hooksPath=NUL '+(($Arguments | ForEach-Object {
  if($_ -match '["\r\n]'){throw 'Invalid Git argument'}
  '"'+$_+'"'
 }) -join ' ')
 $proc=[Diagnostics.Process]::Start($info)
 try{
  $out=$proc.StandardOutput.ReadToEndAsync()
  $err=$proc.StandardError.ReadToEndAsync()
  if(!$proc.WaitForExit(30000)){$proc.Kill();throw 'Git timeout'}
  if($proc.ExitCode -or $err.Result){throw 'Git check failed'}
  return $out.GetAwaiter().GetResult().TrimEnd([char[]]"`r`n")
 }finally{$proc.Dispose()}
}

if($Mode -eq 'inside'){Show-Inside;return}
function Get-TreeReport([string]$Path){
 $row=[pscustomobject]@{Path=$Path;Branch='-';Head='';Main='';Status='Unknown';RemoteRef='';Push='Not verified';Eligible=$false;CanRemove=$false;HasChanges=$false;Size=0L;Records=@()}
 try{
  if(!(Test-Physical $Path)){$row.Status='Link or missing';return $row}
  $marker=Join-Path $Path '.git'
  if([IO.Directory]::Exists($marker)){$row.Status='Standalone repository';return $row}
  if(![IO.File]::Exists($marker)){$row.Status='No Git worktree found';return $row}
  if(!(Test-Physical $marker)){return $row}
  $pointer=[IO.File]::ReadAllText($marker).TrimEnd()
  if($pointer -notmatch '^gitdir: (.+)$'){return $row}
  $admin=[IO.Path]::GetFullPath((Join-PathIfRelative $Path $Matches[1]))
  if($admin -notmatch '^([A-Za-z]:\\.+)\\\.git\\worktrees\\[^\\]+$'){return $row}
  $row.Main=$Matches[1]
  if($row.Main.StartsWith("$Path\",[StringComparison]::OrdinalIgnoreCase)){return $row}
  if(!(Test-Physical "$admin\gitdir")){$row.Status='Dangling? Missing or inaccessible Git metadata';return $row}
  $back=[IO.File]::ReadAllText("$admin\gitdir").TrimEnd()
  if([IO.Path]::GetFullPath((Join-PathIfRelative $admin $back)) -ne $marker){$row.Status='Dangling: broken backlink';return $row}
  $raw=Invoke-TreeGit $row.Main @('worktree','list','--porcelain','-z')
  $row.Records=@($raw -split '\x00\x00' | Where-Object {$_})
  $matchesHere=@($row.Records | Where-Object {($_.Split([char]0)[0].Substring(9).Replace('/','\')) -eq $Path})
  if($matchesHere.Count -ne 1){$row.Status='Dangling: Git does not list this worktree';return $row}
  $fields=$matchesHere[0].Split([char]0)
  $row.Head=([string]($fields -cmatch '^HEAD [a-f0-9]{40,64}$')) -replace '^HEAD ',''
  if(!$row.Head){return $row}
  $detached=$fields -contains 'detached'
  $row.Branch=if($detached){'Detached HEAD'}else{([string]($fields -cmatch '^branch refs/heads/')) -replace '^branch refs/heads/',''}
  $issues=[Collections.Generic.List[string]]::new()
  if($fields -match '^locked( |$)'){$issues.Add('Locked')}
  if($fields -match '^prunable( |$)'){$issues.Add('Dangling / prunable')}
  $row.Status=(@($issues)+@('Unknown')) -join ', '
  $top=Invoke-TreeGit $Path @('rev-parse','--show-toplevel')
  if($top.Replace('/','\') -ne $Path -or !(Test-Physical $row.Main)){return $row}
  # Use the reviewed commit even when HEAD is detached or has no upstream.
  $refs=Invoke-TreeGit $Path @('for-each-ref',"--contains=$($row.Head)",'--format=%(refname)','refs/heads','refs/remotes','refs/tags')
  $remoteRefs=@(($refs -split '\r?\n') -cmatch '^refs/remotes/[^/]+/(?!HEAD$).+')
  if($remoteRefs.Count){
   $row.RemoteRef=$remoteRefs[0]
   $row.Push='Pushed'
  }else{
   $row.Push='Unpushed'
   if($detached -and !$refs){$issues.Add('Dangling: no branch or tag')}
  }
  if(!$detached -and !$row.Branch){$issues.Add('Unknown HEAD')}
  $changes=Invoke-TreeGit $Path @('status','--porcelain=v1','-z','--untracked-files=all','--ignore-submodules=none')
  if($changes -match '(^|\x00)\?\? '){$issues.Add('Untracked')}
  if($changes -match '(^|\x00)[ MADRCUT][ MADRCUT] '){$issues.Add('Dirty')}
  if($changes -and !$issues.Count){$issues.Add('Dirty')}
  $row.HasChanges=[bool]$changes
  $files=Invoke-TreeGit $Path @('ls-files','-v','--stage','-z')
  if($files -cmatch '(^|\x00)(?=.)(?!H (100644|100755) )'){$issues.Add('Special index or submodule')}
  foreach($item in 'rebase-apply','rebase-merge','sequencer','MERGE_HEAD','CHERRY_PICK_HEAD','REVERT_HEAD','BISECT_START','index.lock'){
   if(Test-Path -LiteralPath "$admin\$item"){$issues.Add('Operation in progress');break}
  }
  if($PWD.Path.StartsWith("$Path\",[StringComparison]::OrdinalIgnoreCase) -or $PWD.Path -eq $Path -or ([string]$PSScriptRoot).StartsWith("$Path\",[StringComparison]::OrdinalIgnoreCase) -or $PSScriptRoot -eq $Path){$issues.Add('In use')}
  if((Invoke-TreeGit $Path @('rev-parse','HEAD')) -cne $row.Head){return $row}
  $row.Status=if($issues.Count){$issues -join ', '}else{'Clean'}
  # All may discard local work, but never overrides locks or failed checks.
  $row.CanRemove=(@($issues | Where-Object {$_ -notin 'Dirty','Untracked','Dangling: no branch or tag'}).Count -eq 0)
  $row.Eligible=($row.CanRemove -and !$issues.Count -and !$changes -and $row.Push.Equals('Pushed'))
 }catch{$row.Eligible=$false}
 return $row
}

function Join-PathIfRelative($Parent,$Child){
 if([IO.Path]::IsPathRooted($Child)){return $Child}
 Join-Path $Parent $Child
}

function Get-CodexWorktrees {
 $root=Join-Path $base 'worktrees'
 if(!(Test-Physical $root)){return}
 $seen=@{}
 foreach($dir in Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue){
  $paths=@()
  if((Test-Physical $dir.FullName) -and !(Test-Path -LiteralPath "$($dir.FullName)\.git")){
   $paths=@(Get-ChildItem -LiteralPath $dir.FullName -Directory -Force -ErrorAction SilentlyContinue | Where-Object {
    (Test-Physical $_.FullName) -and (Test-Path -LiteralPath "$($_.FullName)\.git")
   })
  }
  if(!$paths.Count){$paths=@($dir)}
  foreach($entry in $paths){
   $row=Get-TreeReport $entry.FullName
   if($row.Status -ne 'No Git worktree found'){$row.Size=Measure-KeptFolder $entry.FullName}
   $row
   foreach($record in $row.Records){
    if($record -notmatch '\x00prunable( |\x00|$)'){continue}
    $missing=$record.Split([char]0)[0].Substring(9).Replace('/','\')
    if(!$missing.StartsWith("$root\",[StringComparison]::OrdinalIgnoreCase) -or $seen[$missing] -or (Test-Path -LiteralPath $missing)){continue}
    $seen[$missing]=$true
    [pscustomobject]@{Path=$missing;Branch='-';Status='Dangling / prunable';Push='Missing checkout';Eligible=$false;CanRemove=$false;HasChanges=$false;Size=0L}
   }
  }
 }
}

function Get-TreeReason($Row){
 if($Row.Eligible){return 'No local changes, uploaded'}
 switch -Regex ($Row.Status){
  'Locked' {return 'Locked'}
  'In use' {return 'In use'}
  'Operation in progress' {return 'Git is busy'}
  'No Git worktree found' {return 'No Git worktree found'}
  'Standalone' {return 'Separate project'}
  'prunable' {return 'Missing or broken folder'}
  'Special index' {return 'Needs manual review'}
 }
 if(!$Row.CanRemove){return 'Could not verify folder'}
 if($Row.HasChanges){return 'Local changes'}
 if($Row.Status -match 'Dangling'){return 'Work may be lost'}
 return 'Upload not confirmed'
}

function Show-TreeReport($Rows){
 if($Mode -notin 'reset','simulate'){Show-Line '  GIT WORKTREES' Cyan}
 if(!$Rows.Count){Show-Line '  No worktrees found.';return}
 $layout='  {0,-19} {1,10}   {2,-7}  {3}'
 Show-Line ($layout -f 'FOLDER','SIZE','DEFAULT','WHY') White
 Show-Line $divider DarkGray
 foreach($row in $Rows){
  $name=$row.Path.Substring((Join-Path $base 'worktrees').Length+1)
  $label=if($name.Length -gt 19){$name.Substring(0,16)+'...'}else{$name}
  $tag=if($row.Eligible){'REMOVE'}elseif($row.CanRemove){'KEEP'}else{'KEEP*'}
  $tint=if($row.Eligible){'Yellow'}else{'Gray'}
  $sizeLabel=if($row.Status -eq 'No Git worktree found'){'-'}else{Format-Size $row.Size}
  Show-Line ($layout -f $label,$sizeLabel,$tag,(Get-TreeReason $row)) $tint
  if($label -ne $name){Show-Line "    $name" Gray}
 }
 Show-Line $divider DarkGray
 Show-Line '  Upload status is based on the last Git update.' Gray
 if(@($Rows | Where-Object {!$_.CanRemove}).Count){Show-Line '  KEEP* folders always stay.' Gray}
}

function Show-TreePages($Rows,$Navigation){
 $page=0
 $count=[int][Math]::Ceiling($Rows.Count/6.0)
 while($true){
  if($Interactive){try{Clear-Host}catch{}}
  $first=$page*6
  $last=[Math]::Min($Rows.Count-1,$first+5)
  Show-Line "  Worktree details    Page $($page+1) of $count" Cyan
  Show-TreeReport $Rows[$first..$last]
  $key=Read-CleanerChoice '  [N] Next   [P] Previous   [Enter] Back   [Q] Cancel'
  if($null -eq $key -or $key -eq 'q'){$Navigation.Cancel=$true;return}
  if($key -eq ''){return}
  if($key -eq 'n' -and $page+1 -lt $count){$page++}
  if($key -eq 'p' -and $page -gt 0){$page--}
 }
}

function Remove-ReviewedTree($Row,[bool]$All){
 $now=Get-TreeReport $Row.Path
 if(!$now.CanRemove -or (!$All -and !$now.Eligible) -or $now.Main -ne $Row.Main -or
    $now.Head -cne $Row.Head -or $now.Branch -cne $Row.Branch -or $now.RemoteRef -cne $Row.RemoteRef -or
    $now.Status -cne $Row.Status -or $now.HasChanges -ne $Row.HasChanges -or (Test-Open)){throw 'Worktree changed or busy'}
 $gitArgs=@('worktree','remove')
 if($All -and $now.HasChanges){$gitArgs+='--force'}
 $null=Invoke-TreeGit $now.Main ($gitArgs+@('--',$now.Path))
}

function Show-ResetBreakdown([long]$Recoverable){
 Show-Line ('  {0,-40}{1,26}' -f 'Space you can free',"Up to $(Format-Size $Recoverable)") Green
 Show-Line $divider DarkGray
 if(!$totals.Count){Show-Line '  No local data files selected.';return}
 $maxSize=[long]1
 foreach($n in $totals.Values){$maxSize=[math]::Max($maxSize,[long]$n)}
 foreach($k in ($totals.Keys | Sort-Object {$totals[$_]} -Descending)){
  $n=[int][math]::Ceiling(16*$totals[$k]/$maxSize)
  $bar=('#'*$n)+('.'*(16-$n))
  Show-Line ('  {0,-35}  {1}  {2,11}' -f $k,$bar,(Format-Size $totals[$k])) White
 }
 Show-Line '  Keeps Git repos, config.toml, MCP settings, skills, plugins and cloud data.' White
}
function Show-SpaceSummary([long]$Used,[long]$Recoverable){
 Show-Line $divider DarkGray
 Show-Line ('  {0,-40}{1,26}' -f 'Space used by Codex',(Format-Size $Used)) White
 Show-ResetBreakdown $Recoverable
 if($state.Unsafe -or $state.Incomplete){Show-Line (Get-ScanReport '  Incomplete scan. Reset blocked.') Yellow}
 elseif($state.Partial){Show-Line '  Some folders could not be counted.' Yellow}
 Show-Line $divider DarkGray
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
if($Mode -eq 'worktrees'){Show-TreeReport @(Get-CodexWorktrees);return}
if($Mode -eq 'chats'){Show-LocalCatalog;return}
if($Mode -eq 'menu'){
 $entry=$MyInvocation.MyCommand.ScriptBlock
 $consoleState=Suspend-QuickEdit
 try{
  :mainMenu while($true){
   try{Clear-Host}catch{Write-Host ''}
   $previewOK=$false
   try{
    & $entry -Mode dry-run -Plain:$Plain -Interactive
    $previewOK=$true
   }catch{Show-Line "  Preview failed. $($_.Exception.Message)" Yellow}
   if($previewOK){Show-Line '  [1] Dry run  [2] Full reset  [3] Restore  [4] My chats  [Q] Quit' Cyan}
   else{Show-Line '  [R] Retry      [3] Restore      [4] My chats      [Q] Quit' Cyan}
   Show-Line '  [I] How does Codex store your data?' White
   Show-Line $divider DarkGray
   $choice=Read-CleanerChoice '  Choose' -Separated
   if($null -eq $choice -or $choice -eq 'q'){return}
   if($choice -eq 'i'){& $entry -Mode inside -Plain:$Plain -Interactive;continue}
   if($choice -eq '4'){
    $navigation=@{Quit=$false}
    Show-LocalCatalog $navigation
    if($navigation.Quit){return}
    continue
   }
   if($choice -notin '1','2','3' -or (!$previewOK -and $choice -ne '3')){continue}
   try{
    while($choice -ne '1'){
     $blockers=@(Get-CodexProcess)
     if(!$blockers.Count){break}
     Show-CodexProcesses $blockers
     Show-Line '  Dry run is available from the main menu.' Cyan
     do{$reply=Read-CleanerChoice '  [R] Retry   [Enter] Back   [Q] Quit'}while($null -ne $reply -and $reply -notin 'r','','q')
     if($null -eq $reply -or $reply -eq 'q'){return}
     if($reply -eq ''){continue mainMenu}
     try{Clear-Host}catch{}
    }
    try{Clear-Host}catch{}
    # Rebuild the plan for each action. Simulations never switch into reset.
    switch($choice){
     '1' {& $entry -Mode simulate -Plain:$Plain -Interactive}
     '2' {& $entry -Mode reset -Plain:$Plain -Interactive}
     '3' {& $entry -Mode restore -Plain:$Plain -Interactive}
    }
   }catch{Show-Line $_.Exception.Message Yellow}
   if((Read-CleanerChoice '  [Enter] Back   [Q] Quit') -eq 'q'){return}

  }
 }finally{
  if($consoleState){$null=[CodexCleaner.ConsoleMode]::SetConsoleMode($consoleState.Handle,$consoleState.Flags)}
 }
}
if($Mode -eq 'check'){
 $null=Assert-Profile
 Show-Line '  Storage verified.' Green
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
 $answer=Read-CleanerChoice '  Back up every file before compaction? [Y/n] (N skips backup, Q cancels)'
 if($answer -notin '','y','yes','n','no'){return}
 $backup=$answer -notin 'n','no'
 if(!$backup){Show-Line '  No backup. Removed log rows cannot be restored.' Yellow}
 if((Read-CleanerChoice '  Type COMPACT to proceed') -cne 'COMPACT'){return}
 $null=Assert-Profile '-' settle
 $file.Refresh()
 $snapshot='-'
 if($backup){Save-Snapshot @($file) $true ($file.Length*3) 3;$snapshot=$script:lastBackup}
 else{Assert-Space ($file.Length*3) 3 'SQLite working space'}
 Show-Line '  Compacting and checking diagnostic logs...' Cyan
 $null=Assert-Profile $snapshot compact
 Show-Line '  Diagnostic logs compacted and verified.' Green
 if($backup){Show-BackupResult $script:lastBackup}
 return
}
if($Mode -eq 'paths'){
 foreach($p in @($base,$env:CODEX_SQLITE_HOME,(Join-Path $base 'log'),$web,$logs,$env:TEMP,$chatRoot,$vault)){
  if(!$p){continue}
  $status=if(Test-Physical $p){'found'}else{'missing or linked'}
  if($p -eq $env:TEMP){Show-Line "  [$status] $p\codex-clipboard-<UUID>.png"}
  else{Show-Line "  [$status] $p"}
 }
 Show-Line '  Only Codex clipboard images in Temp are in scope.'
 Show-Line '  CLI and desktop may share Codex home.'
 if($custom){Show-Line '  Custom storage settings detected. Check config.toml.' Yellow}
 return
}
if($Mode -eq 'restore'){
 $blockers=@(Get-CodexProcess)
 if($blockers.Count){Show-CodexProcesses $blockers;throw 'Close Codex first.'}
 Restore-Snapshot
 return
}
$simulate=$Mode -eq 'simulate'
$reset=$Mode -in 'reset','dry-run','simulate'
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
$dbTargets=@{}
$jsonTargets=@{}
$stateTargets=@{}
$tasks=@{}
$linked=@{}
$chatInfo=@{}
$deleteTasks=$false
$sessionIndex=Join-Path $base 'session_index.jsonl'
$summary=$Mode -eq 'dry-run' -and $Interactive
$state=@{Kept=0L;Partial=$false;WalBytes=0L;Unsafe=$false;Skipped=0;Blocked=0;Incomplete=$false;Issues=@();IssueCount=0}
$selected=@{'Browser cache'=!$NoWeb;'Code cache'=!$NoCode;'Desktop logs'=!$NoLogs;'Pasted images'=[bool]$Clipboard}
$refs=@{}
# Search raw filenames in bounded chunks. No transcript text is printed or stored.
function Read-References([string]$Path){
 if($state.Incomplete){return}
 if($Path.EndsWith('.zst')){Add-ScanIssue $Path 'Cannot check pasted image references in a compressed chat.' -Reference;return}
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
  if($length -ne $stream.Length){Add-ScanIssue $Path 'File size changed while checking image references. Close Codex and retry.' -Reference}
 }catch{Add-ScanIssue $Path ('Cannot read image references. '+$_.Exception.GetBaseException().Message) -Reference}finally{if($stream){$stream.Dispose()}}
}
if($Clipboard){
 Show-Line '  Checking pasted image names against local chat data...' Cyan
 $buffer=New-Object byte[] 1048576
 $pattern=[regex]'(?i)codex-clipboard-[a-f0-9-]{36}\.png'
 $issue=@{}
 if($custom){Add-ScanIssue $base 'Custom storage settings prevent a complete image reference check.' -Reference}
 elseif(!(Test-Physical $base $issue)){Add-ScanIssue $issue.Path $issue.Reason -Reference}
}
function Add-Tree([string]$Root,[string]$Group,[string]$Kind='read'){
 if(!$Root -or ![IO.Directory]::Exists($Root)){return}
 $critical=$Kind -in 'logs','web','chats' -or ($reset -and $Kind -eq 'home')
 $issue=@{}
 if(!(Test-Physical $Root $issue)){
  if($critical){Add-ScanIssue $issue.Path $issue.Reason -Unsafe}
  $state.Skipped++;return
 }
 $rootPath=[IO.Path]::GetFullPath($Root).TrimEnd('\')
 $scanDirs=@{}
 $todo=New-Object 'System.Collections.Generic.Stack[string]'
 $todo.Push($rootPath)
 while($todo.Count){
  $dir=$todo.Pop()
  if($Kind -eq 'chats' -and ((Test-Path -LiteralPath "$dir\.git") -or (Test-Path -LiteralPath "$dir\.hg") -or (Test-Path -LiteralPath "$dir\.svn"))){continue}
  $checking=$Clipboard -and $Kind -eq 'home' -and ($dir -eq $rootPath -or $dir.Substring($rootPath.Length+1).Split('\')[0] -in 'sessions','archived_sessions','sqlite')
  try{$entries=([IO.DirectoryInfo]$dir).GetFileSystemInfos()}catch{
   if($checking -or $critical){Add-ScanIssue $dir ('Cannot list folder. '+$_.Exception.GetBaseException().Message) -Reference:$checking -Unsafe:$critical}
   $state.Skipped++;continue
  }
  foreach($f in $entries){
   if($reset -and $Kind -eq 'home' -and $dir -eq $rootPath -and $f.Name -notin $groups -and $f.Name -ne 'log' -and ($f.Name -notmatch $rootFiles -or $f.Name -match $memoryStore)){
    if($summary -and !($f.Attributes -band [IO.FileAttributes]::ReparsePoint)){
     if($f -is [IO.FileInfo]){$state.Kept+=$f.Length}
     else{$state.Kept+=Measure-KeptFolder $f.FullName}
    }
    continue
   }
   if(($reset -or $checking) -and $f -is [IO.FileInfo] -and $f.Name -match $protectedFilePattern -and ($checking -or $f.FullName -ne $loginPath)){continue}
   if($f.Attributes -band [IO.FileAttributes]::ReparsePoint){
    $reference=$checking -and ($dir -ne $rootPath -or $f.Name -match '^(sessions|archived_sessions|sqlite)$|\.(sqlite|json)')
    $unsafe=$critical -and $Kind -ne 'chats'
    if($reference -or $unsafe){Add-ScanIssue $f.FullName 'Link or reparse point. The scanner does not follow links.' -Reference:$reference -Unsafe:$unsafe}
    $state.Skipped++;continue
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
     'automations' {'Automations'}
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
   if(!$match -and $Kind -eq 'clip'){continue}
   if(!$match -and $reset -and $Kind -in 'web','logs'){
    if($summary){$state.Kept+=$f.Length}
    continue
   }
   if($match -and $Kind -eq 'web'){
    $key=if($sub -match 'Code Cache\\'){'Code cache'}else{'Browser cache'}
   }
   try{$n=$f.Length}catch{
    if($critical){Add-ScanIssue $f.FullName ('Cannot read file size. '+$_.Exception.GetBaseException().Message) -Unsafe}
    $state.Skipped++;continue
   }
   $usage[$key]+=$n
   if($Top -and $key -in 'Local Codex chats','Archived local chats'){$largest.Add($f)}
   if($reset){
    # WAL files are managed exclusively by SQLite, never backed up or removed individually.
    if($Kind -eq 'home' -and $sub -cmatch '^(.+)-(shm|wal)$' -and $Matches[1].Replace('\','/') -cin $profiles.Keys){
     if($Matches[2] -eq 'wal'){$state.WalBytes+=$n;$totals['Databases and app data (.codex)']+=$n}
     continue
    }
    if($Kind -eq 'home' -and $first -eq 'automations' -and $sub -notmatch $taskPattern){continue}
    $keepExtra=$false
    if(Test-Target $f.FullName $true $scanDirs ([ref]$keepExtra)){
     $plan.Add($f)
     if($Kind -eq 'home' -and (Get-DatabaseName $f.FullName)){$dbTargets[$f.FullName]=$f}
     if($Kind -eq 'home' -and $sub -in '.codex-global-state.json','.codex-global-state.json.bak'){$jsonTargets[$f.FullName]=$f}
     $label=switch($key){
      'Automations' {'Automations'}
      'Local Codex chats' {'Chats (sessions, archived_sessions)'}
      'Archived local chats' {'Chats (sessions, archived_sessions)'}
      'Chat work' {'Work and outputs (Documents\Codex)'}
      'Chat outputs' {'Work and outputs (Documents\Codex)'}
      'Pasted images' {'Pasted images (Temp)'}
      'Browser cache' {'Cache and logs'}
      'Code cache' {'Cache and logs'}
      'Desktop logs' {'Cache and logs'}
      default {
       if($Kind -eq 'home' -and $first -in 'cache','log'){'Cache and logs'}else{'Databases and app data (.codex)'}
      }
     }
     $totals[$label]+=$n
    }
    elseif($keepExtra){
     if($summary){$state.Kept+=$n}
    }
    elseif($Kind -eq 'home' -or $match){
     $reason=if($Kind -eq 'home' -and $sub -match '\.(sqlite|db)($|-)' -and $sub.Replace('\','/') -cnotin $profiles.Keys){
      'Unrecognized database file. This version cannot safely reset it.'
     }else{'Path does not match the allowed reset targets. File kept.'}
     Add-ScanIssue $f.FullName $reason -Unsafe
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
 if($Mode -in 'reset','simulate'){Show-Phase 1 'Scan local storage'}
 if($summary){
  $versions="$(Get-DesktopLabel)   |   $(Get-CliLabel)"
  Show-Line ('  {0,-15}{1,51}' -f 'CODEX CLEANER',$versions) Cyan
 }
 if($Interactive -and !$Plain -and ![Console]::IsOutputRedirected){[Console]::Write('  Scanning local files...')}
 if($summary){
  foreach($folder in "$env:USERPROFILE\.cache\codex-runtimes","$env:LOCALAPPDATA\OpenAI\Codex"){
   $state.Kept+=Measure-KeptFolder $folder
  }
 }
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
$blockers=@(if($Mode -notin 'dry-run','simulate'){Get-CodexProcess})
$open=$blockers.Count -gt 0
if($open -and $Mode -eq 'reset'){
 Show-CodexProcesses $blockers
 throw 'Close Codex first. No files removed.'
}
$sum=0L;$max=1L;$ready=0L
foreach($k in $usage.Keys){$sum+=$usage[$k];$max=[math]::Max($max,[long]$usage[$k]);$ready+=[long]$eligible[$k]}
if($reset){
 if($Interactive -and !$Plain -and ![Console]::IsOutputRedirected){[Console]::Write([char]13+(' '*68)+[char]13)}
 $dry=$Mode -eq 'dry-run'
 if(!$dry){
  if($Mode -eq 'reset' -and ($state.Incomplete -or $state.Unsafe)){throw (Get-ScanReport 'Incomplete scan. No changes allowed.')}
  Show-Line "  Found $($plan.Count) local files for review." Green
  if(!(Read-Continue)){Show-Line '  Cancelled.';return}
  Show-Phase 2 'Review local data'
 }
 $stateTargets=$dbTargets+$jsonTargets
 if(!$summary -and !$custom -and !$open){
  foreach($task in (Read-LocalTasks)){Add-ResetTask $task}
  if($Mode -eq 'reset'){
   if($Interactive){Show-Line '  Checking files before reset...' Cyan}
   Assert-Plan
   $null=Assert-Profile '-' verify
  }else{
   foreach($name in 'sqlite/codex.db','sqlite/codex-dev.db','state_5.sqlite'){
    $path=Join-Path $base $name
    if(!$dbTargets.ContainsKey($path)){continue}
    try{
     Initialize-WindowsSQLite
     $live=[IO.File]::Exists("$path-wal")
     if($live -and (!(Test-Physical "$path-wal") -or !(Test-Physical "$path-shm"))){throw 'Unavailable WAL'}
     $db=[CodexCleaner.WindowsSQLiteV3]::new($path,$false,$live)
     try{Read-ResetMetadata $db $name}finally{$db.Dispose()}
    }catch{Show-Line "  Preview cannot read all local metadata in $name." Yellow}
   }
  }
  if($tasks.Count){
   $examples=@(Get-ResetTaskExamples)
   $display=New-CatalogDisplay (@($examples.Automation)+@($examples.Chat))
   # Conhost repaints existing text when the font changes. Keep it until the choice is made.
   try{
    Show-ResetTasks $examples $display
    if(!$dry){
     Show-Line '  [K] Keep all automations and their linked chats' White
     Show-Line '  [D] Delete all automations and their linked chats' Yellow
     Show-Line '  [V] View these names in a separate window' Cyan
     $choice=Read-TaskChoice $examples
     if($choice -notin '','k','d'){Show-Line '  Cancelled.';return}
     $deleteTasks=$choice -eq 'd'
    }
   }finally{if($display){$display.Dispose()}}
   if($deleteTasks){$linked.Clear()}else{Protect-TaskFiles}
  }
 }
 $bytes=$state.WalBytes;$backupBytes=$state.WalBytes;$hasAuth=$false
 foreach($f in $plan){
  $bytes+=$f.Length
  if($f.Name -eq 'auth.json'){$hasAuth=$true}else{$backupBytes+=$f.Length}
 }
 if($summary){
  Show-SpaceSummary ($sum+$state.Kept) $bytes
  return
 }
 if($dry){Show-Line '  FULL RESET   /   PREVIEW' Cyan;Show-Line $divider DarkGray}
 Show-ResetBreakdown $bytes
 if($plan.Count){
  Show-Line $divider DarkGray
  Show-Line '  Clears local history. Keeps project names, settings and tables.' White
  if($tasks.Count){
   if($deleteTasks){Show-Line '  Delete all automations, linked chats and run history.' Yellow}
   else{Show-Line '  Keep automations and linked chats. Clear run history.' Cyan}
  }
  Show-Line '  Move projects out of Documents\Codex chat folders before reset.' Yellow
  Show-Line '  Files in work and outputs may be deleted.' Yellow
  if($hasAuth){
   Show-Line '  Your sign-in file (auth.json) is deleted without a backup.' Yellow
  }
 }

 if($state.Unsafe -or $state.Incomplete){Show-Line (Get-ScanReport '  [!] Incomplete scan. Reset blocked.') Yellow}

 $trees=@()
 if(!$dry){
  if(!(Read-Continue)){Show-Line '  Cancelled.';return}
  Show-Phase 3 'Review Git worktrees'
 }
 if(!$custom){$trees=@(Get-CodexWorktrees)}
 $eligibleTrees=@($trees | Where-Object Eligible)
 $selectedTrees=@()
 $removableTrees=@($trees | Where-Object CanRemove)
 $allTrees=$false
 if(!$dry -and $Interactive -and $trees.Count -gt 6){
  $nav=@{Cancel=$false}
  while($true){
   Show-Line "  $($trees.Count) entries    $($eligibleTrees.Count) remove by default    $($trees.Count-$eligibleTrees.Count) keep" White
   Show-Line '  Default removes uploaded copies with no local changes.' Gray
   Show-Line '  Upload status is based on the last Git update.' Gray
   Show-Line "  Protected even with All: $($trees.Count-$removableTrees.Count)" Gray
   $key=Read-CleanerChoice '  [Enter] Continue    [V] View list    [Q] Cancel'
   if($null -ne $key -and $key -eq ''){break}
   if($key -ne 'v'){Show-Line '  Cancelled.';return}
   Show-TreePages $trees $nav
   if($nav.Cancel){Show-Line '  Cancelled.';return}
   Show-Phase 3 'Review Git worktrees'
  }
 }
 elseif($dry -or $removableTrees.Count){Show-TreeReport $trees}
 else{
  if($custom){Show-Line '  Custom storage skipped.' Yellow}
  else{Show-Line '  No removable worktrees.' White}
  if($trees.Count){
   foreach($tree in ($trees | Select-Object -First 3)){
    $name=$tree.Path.Substring((Join-Path $base 'worktrees').Length+1)
    Show-Line "  Keeping $name - $(Get-TreeReason $tree)." Gray
   }
   if($trees.Count -gt 3){Show-Line "  Keeping $($trees.Count-3) more. Run worktrees for details." Gray}
  }
  if(!(Read-Continue)){Show-Line '  Cancelled.';return}
 }
 if($removableTrees.Count -and !$dry){
  Show-Line $divider DarkGray
  Show-Line "  [Enter] Remove $($eligibleTrees.Count) by default" Cyan
  Show-Line "  [A]     Remove all $($removableTrees.Count) eligible folders" Yellow
  Show-Line '  [K]     Keep all' White
  $answer=Read-CleanerChoice '  Choose or [Q] Cancel'
  if($null -eq $answer){return}
  if($answer -in '','d','y','yes'){$selectedTrees=$eligibleTrees}
  elseif($answer -eq 'a'){
   Show-Line "  REMOVE ALL  /  $($removableTrees.Count) folders" Yellow
   Show-Line '  You may lose local changes and files you have not uploaded.' Yellow
   if((Read-CleanerChoice '  Type ALL to continue or press Enter to cancel') -cne 'ALL'){Show-Line '  Cancelled.';return}
   $allTrees=$true
   $selectedTrees=$removableTrees
  }elseif($answer -notin 'k','n','no'){Show-Line '  Cancelled.';return}
 }
 foreach($tree in $selectedTrees){$bytes+=$tree.Size}

 if($dry){
  $i=0
  foreach($f in $plan){$i++;$label=if($stateTargets.ContainsKey($f.FullName)){'DRY RUN | Clear history'}else{'DRY RUN | Remove'};Show-Step $label $i $plan.Count $f.FullName}
  Show-Line '  Preview complete. No files changed. No backup created.' Green
  return
 }
 if(!$plan.Count -and !$selectedTrees.Count){return}
 if($state.Skipped){Show-Line "  Skipped links or unreadable entries: $($state.Skipped)" Yellow}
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
if($state.Incomplete){Show-Line (Get-ScanReport '  Reference check incomplete. All pasted images excluded.') Yellow}
elseif($state.Unsafe){Show-Line (Get-ScanReport '  Incomplete scan. Cleanup blocked.') Yellow}
elseif($Clipboard){Show-Line '  Local name check only. Other image references may exist.' Yellow}
if($open){
 if($Mode -in 'scan','list'){Show-Line '  Codex appears open. Cleanup is locked.' Yellow}
 else{Show-CodexProcesses $blockers}
}
if($state.Skipped){Show-Line "  Skipped links or unreadable entries: $($state.Skipped)" Yellow}
if($Top){
 Show-Line '  Largest chat files  /  read only' Cyan
 foreach($f in ($largest | Sort-Object Length -Descending | Select-Object -First 5)){Show-Line ("  {0,10}  {1}" -f (Format-Size $f.Length),$f.FullName)}
}
if($Mode -eq 'scan'){Show-TreeReport @(Get-CodexWorktrees);return}
if($Clipboard){Show-Line '  Pasted images may be referenced by old chats. Review them first.' Yellow}
if($Mode -ne 'auto'){foreach($f in $plan){Show-Line ("  {0,10}  {1}" -f (Format-Size $f.Length),$f.FullName)}}
if($Mode -eq 'list' -or !$plan.Count){return}
}
if($open){throw 'Close Codex first. No files removed.'}
if($reset){Show-Phase 4 'Backup'}
if($simulate -and (Test-Open)){
 # Live files change during a preview. The real reset rebuilds and checks its own plan.
 Show-Line '  Close Codex and its CLI before a real reset.' Yellow
}elseif($simulate){
  Show-Line '  Checking files before reset...' Cyan
  try{
   Assert-Plan
   $null=Assert-Profile '-' simulate $true
   if($state.PendingWal){Show-Line '  Full WAL verification runs only during real reset.' Yellow}
  }
  catch{Show-Line "  [!] Real reset blocked. $($_.Exception.Message)" Yellow}
}elseif(!$reset){
 Assert-Plan
 $null=Assert-Profile '-' verify
}
if($Mode -in 'clean','reset','simulate'){
 $backupItems=@($plan | Where-Object {$_.Name -notmatch $protectedFilePattern})
 $backup=$false
 if($reset -and !$backupItems.Count){Show-Line '  No local files eligible for backup.'}
 if($backupItems.Count){
  if($reset){Show-Line ("  {0} files eligible for backup  /  {1}" -f $backupItems.Count,(Format-Size $backupBytes)) White}
  if($reset){Show-Line '  Backups are unencrypted and use disk space.' Gray}else{Show-BackupInfo}
  $answer=Read-CleanerChoice '  Back up files first? [Y/n]    [Q] Cancel'
  if($answer -notin '','y','yes','n','no'){Show-Line '  Cancelled.';return}
  $backup=$answer -notin 'n','no'
 }
 if($reset -and !$backupItems.Count -and !(Read-Continue)){Show-Line '  Cancelled.';return}
 if(!$reset -and !$backup -and $plan.Count){Show-Line '  No backup. You cannot undo this removal with Codex Cleaner.' Yellow}
 $word=if($reset){'RESET'}else{'DELETE'}
 $action=if($backup){'Back up first, then reset'}else{'Permanently delete'}
 if(!$reset -and $backup){$action='Back up first, then delete'}
 if($reset){
  Show-Phase 5 'Review and confirm'
  $row='  {0,-17} {1,-21} {2,-11} {3,14}'
  $treeBytes=0L
  foreach($tree in $selectedTrees){$treeBytes+=$tree.Size}
  Show-Line ($row -f 'ITEM','ACTION','BACKUP','SIZE') Cyan
  Show-Line $divider DarkGray
  if($plan.Count){
   $backupLabel=if(!$backup){'No'}elseif($hasAuth){'Partial'}else{'Yes'}
   Show-Line ($row -f 'Local data',"Reset $($plan.Count) files",$backupLabel,(Format-Size ($bytes-$treeBytes))) White
  }
  if($tasks.Count){
   $taskLabel=if($deleteTasks){'Delete'}else{'Keep'}
   $taskBackup=if(!$deleteTasks){'-'}elseif($backup){'Yes'}else{'No'}
   Show-Line ($row -f 'Tasks and chats',$taskLabel,$taskBackup,'-') White
  }
  if($trees.Count){
   $treeBackup=if($selectedTrees.Count){'No'}else{'-'}
   $treeAction="Remove $($selectedTrees.Count), keep $($trees.Count-$selectedTrees.Count)"
   Show-Line ($row -f 'Worktrees',$treeAction,$treeBackup,(Format-Size $treeBytes)) White
  }
  Show-Line $divider DarkGray
  Show-Line ('  {0,-51} {1,14}' -f 'Total selected',(Format-Size $bytes)) Cyan
  if($selectedTrees.Count){
   Show-Line ''
   Show-Line '  FOLDERS TO REMOVE' Cyan
   Show-Line $divider DarkGray
   $root=Join-Path $base 'worktrees'
   foreach($tree in ($selectedTrees | Select-Object -First 6)){
    $name=$tree.Path.Substring($root.Length+1)
    Show-Line ('  {0,-51} {1,14}' -f $name,(Format-Size $tree.Size)) White
   }
   if($selectedTrees.Count -gt 6){Show-Line "  + $($selectedTrees.Count-6) more folders" Gray}
  }
  if($selectedTrees.Count){Show-Line $divider DarkGray}
  Show-Line ''
  if(!$backup -and $plan.Count){Show-Line '  Without a backup, you cannot undo the reset.' Yellow}
  if($hasAuth -and $backup){Show-Line '  Sign-in details are deleted without backup.' Yellow}
  elseif($hasAuth){Show-Line '  You may need to sign in again.' Gray}
  if($allTrees){Show-Line '  Changes saved only on this computer may be lost.' Yellow}
  if($simulate){Show-Line '  Preview only. No files will change.' Cyan}
  else{Show-Line '  This will change your files.' Yellow}
 }
 $prompt=if($reset){'  Type RESET to continue or press Enter to cancel'}else{"  ${action}? Type $word"}
 if((Read-CleanerChoice $prompt) -cne $word){Show-Line '  Cancelled.';return}
 if($simulate){Show-ResetSimulation;return}
 if(Test-Open){throw 'Close Codex first.'}
 Assert-Plan
 if($reset){
  $null=Assert-Profile '-' settle
  foreach($dbPath in $settled.Keys){$dbTargets[$dbPath].Refresh()}
  Assert-Plan
 }else{$null=Assert-Profile}
 $working=0L
 if($reset -and $stateTargets.Count){
  $working=Get-ResetWorkingBytes
  if(!$backup){Assert-Space $working $stateTargets.Count 'Reset working space'}
 }
 if($backup){
  Save-Snapshot $backupItems $reset $working $stateTargets.Count
  $null=Assert-Profile $script:lastBackup final
  Assert-Plan
 }
}
if(Test-Open){throw 'Codex is running. Cancelled.'}
if($reset -and $stateTargets.Count){
 Reset-LocalState
 if(Test-Open){throw 'Codex reopened. Stopping before file removal.'}
}
# Only collect ancestors of removed chat files. Never recurse over unseen entries.
$chatFolders=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$removed=0;$bytes=0L
foreach($f in $plan){
 try{
  if($reset -and ($stateTargets.ContainsKey($f.FullName) -or ($f.FullName.StartsWith($databasePrefix,[StringComparison]::OrdinalIgnoreCase) -and $f.Name -match '\.(sqlite|db)($|-)'))){continue}
  $now=[IO.FileInfo]::new($f.FullName)
  if(!$now.Exists -or $now.LastWriteTimeUtc -ne $f.LastWriteTimeUtc -or $now.CreationTimeUtc -ne $f.CreationTimeUtc -or $now.Length -ne $f.Length){continue}
  if(!$reset -and $f.Name -match '^[0-9a-f]{16}_[01]$'){
   $stem=$f.FullName.Substring(0,$f.FullName.Length-1)
   $peer=if($f.Name.EndsWith('_0')){'1'}else{'0'}
   if([IO.File]::Exists($stem+$peer) -or [IO.File]::Exists($stem+'s')){continue}
  }
  if(!(Test-Target $f.FullName $reset -Existing)){continue}
  [IO.File]::Delete($f.FullName)
  $bytes+=$f.Length;$removed++
  if($reset -and $f.FullName.StartsWith($chatRoot+'\',[StringComparison]::OrdinalIgnoreCase)){
   $folder=$f.DirectoryName
   $depth=$folder.Substring($chatRoot.Length+1).Split('\').Length
   while($depth -gt 3 -and $chatFolders.Add($folder)){
    $folder=[IO.Path]::GetDirectoryName($folder)
    $depth--
   }
  }
  if($reset -and $deleteTasks -and $f.FullName.StartsWith($databasePrefix,[StringComparison]::OrdinalIgnoreCase) -and $f.FullName.Substring($databasePrefix.Length) -match $taskPattern){
   $folder=$f.DirectoryName
   if((Test-Physical $folder) -and ![IO.Directory]::GetFileSystemEntries($folder).Length){
    [IO.Directory]::Delete($folder,$false)
   }
  }
  Show-Step Removed $removed ($plan.Count-$stateTargets.Count) $f.FullName
 }catch{Write-Warning $_.Exception.Message}
}
foreach($folder in ($chatFolders | Sort-Object Length -Descending)){
 try{
  if((Test-Physical $folder) -and (Test-Target ($folder+'\probe') $true)){
   [IO.Directory]::Delete($folder,$false)
  }
 }catch [IO.IOException]{
  # A protected file, link or new entry keeps its enclosing directory.
 }catch{Write-Warning $_.Exception.Message}
}
if($stateTargets.Count){Show-Line "  Cleared history in $($stateTargets.Count) files. Kept projects and settings." Green}
Show-Line "  Removed $removed files / $(Format-Size $bytes). Skipped $($plan.Count-$removed-$stateTargets.Count)." Green
if(($removed+$stateTargets.Count) -ne $plan.Count){exit 2}
if($Mode -in 'clean','reset' -and $backup){Show-BackupResult $script:lastBackup}
if($Mode -eq 'reset'){
 $failed=0
 foreach($tree in $selectedTrees){
  try{Remove-ReviewedTree $tree $allTrees;if(!$Interactive -or $selectedTrees.Count -le 6){Show-Line "  Removed worktree: $($tree.Path)" Green}}
  catch{$failed++;Show-Line "  Worktree removal not confirmed: $($tree.Path) / $($_.Exception.Message)" Yellow}
 }
 if($Interactive -and $selectedTrees.Count -gt 6){Show-Line "  Removed $($selectedTrees.Count-$failed) worktrees."}
 if($failed){throw "Could not confirm $failed worktree removal(s)."}
}
