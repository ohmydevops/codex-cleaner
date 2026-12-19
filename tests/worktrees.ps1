$ErrorActionPreference='Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$root=Join-Path $PWD ('.fixtures\trees '+[guid]::NewGuid())
$env:USERPROFILE=$root;$env:CODEX_HOME="$root\.codex";$env:TEMP="$root\local\Temp";$env:LOCALAPPDATA="$root\local";$env:APPDATA="$root\roaming"
$repo="$root\main"
$trees="$env:CODEX_HOME\worktrees"
$null=New-Item -ItemType Directory -Path $repo,$env:TEMP,$env:APPDATA -Force
function RunGit {
 & git.exe -C $repo @args
 if($LASTEXITCODE){throw "git failed: $args"}
}
RunGit init -q -b main
RunGit config user.email test@example.org
RunGit config user.name Tester
RunGit config commit.gpgsign false
Set-Content "$repo\.gitignore" '.env' -Encoding ascii
RunGit add .gitignore
RunGit commit -qm init
RunGit remote add origin "$root\local.git"
RunGit update-ref refs/remotes/origin/main HEAD
foreach($name in 'safe','dirty','modified','local','locked','missing'){
 RunGit worktree add -q -b $name "$trees\$name\app" origin/main
}
Set-Content "$trees\safe\app\.env" 'ignored'
Set-Content "$trees\dirty\app\new" 'untracked'
Set-Content "$trees\modified\app\.gitignore" changed
RunGit -C "$trees\local\app" commit --allow-empty -qm local
RunGit worktree lock "$trees\locked\app"
RunGit worktree add -q --detach "$trees\detached"
RunGit -C "$trees\detached" commit --allow-empty -qm unique
RunGit worktree add -q --detach "$trees\published"
RunGit worktree add -q --detach "$trees\changed"
Set-Content "$trees\changed\.gitignore" changed
RunGit branch --unset-upstream safe
# The published commit is an ancestor, not the tip of the remote branch.
RunGit commit --allow-empty -qm newer
RunGit update-ref refs/remotes/origin/main HEAD
Move-Item -LiteralPath "$trees\missing\app" -Destination "$root\missing"
function Get-Process {}
function Read-Host($Prompt){
 if($Prompt -like '  Choose or *'){return $global:decision}
 if($Prompt -like '*Type ALL*'){return $global:confirmAll}
 if($Prompt -like '*Type RESET*'){return 'RESET'}
 if($Prompt -like '*Back up*'){return 'n'}
 throw "Unexpected prompt $Prompt"
}
$source=[IO.File]::ReadAllText((Resolve-Path codex-cleaner.ps1).Path)
$tool=[scriptblock]::Create(($source -replace '(?s) if\(\$env:USERPROFILE -ne .*? foreach\(\$path in \$web,\$logs\)', ' foreach($path in $web,$logs)'))
$report=(& $tool worktrees -Plain | Out-String)
$report
foreach($label in 'FOLDER','SIZE','DEFAULT','WHY','Local changes','Upload not confirmed','Locked','Work may be lost','Missing or broken folder'){
 if(!$report.Contains($label)){throw "Missing $label"}
}
if($report -cmatch 'Detached HEAD|Branch:|Dangling|Dirty|Untracked|remote refs'){throw 'Technical terms in review'}
if($report -notmatch 'published[^\r\n]+REMOVE\s+No local changes, uploaded'){throw 'Detached ancestor not selected'}
if($report -notmatch 'changed[^\r\n]+KEEP\s+Local changes'){throw 'Dirty detached checkout at risk'}
if($report -notmatch 'detached[^\r\n]+KEEP\s+Work may be lost'){throw 'Local commit at risk'}
$global:decision=''
$preview=(& $tool simulate -Plain | Out-String)
$review=($preview -split 'Review and confirm')[-1] -split 'Preview only' | Select-Object -First 1
if($review -notmatch 'ITEM\s+ACTION\s+BACKUP\s+SIZE' -or $review -notmatch 'Worktrees\s+Remove 2, keep' -or
   $review -notmatch 'FOLDERS TO REMOVE' -or !$review.Contains('safe\app') -or $review.Contains($trees)){throw 'Invalid reset summary'}
foreach($n in 1..5){
 if($preview -notmatch "(?m)^\r?\n  STEP \[$n/5\].*\r?\n  -{66}"){throw "Missing section $n"}
}
if($preview -notmatch 'DRY RUN [|] Remove worktree 2/2' -or $preview -notmatch '\[5/5\]'){throw 'Missing preview'}
if(!(Test-Path "$trees\safe\app") -or !(Test-Path "$trees\published")){throw 'Simulation removed checkout'}
$global:decision='k'
& $tool reset -Plain
if(!(Test-Path "$trees\safe\app") -or !(Test-Path "$trees\published")){throw 'Keep failed'}
$global:decision=''
& $tool reset -Plain
if((Test-Path "$trees\safe\app") -or (Test-Path "$trees\published")){throw 'Default removal failed'}
foreach($name in 'dirty\app','modified\app','local\app','locked\app','detached','changed'){
 if(!(Test-Path "$trees\$name\.git")){throw "Unexpected removal: $name"}
}
RunGit show-ref --verify --quiet refs/heads/safe
# No default candidates remain. All must still be offered and independently confirmed.
$global:decision='a'
$global:confirmAll=''
& $tool reset -Plain
if(!(Test-Path "$trees\changed\.git")){throw 'All cancellation failed'}
$global:confirmAll='ALL'
& $tool reset -Plain
foreach($name in 'dirty\app','modified\app','local\app','detached','changed'){
 if(Test-Path "$trees\$name"){throw "All did not remove $name"}
}
if(!(Test-Path "$trees\locked\app\.git")){throw 'Locked tree removed'}
'PASS'
