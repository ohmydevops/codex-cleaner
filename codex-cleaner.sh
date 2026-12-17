#!/usr/bin/env bash
# Codex Cleaner | Bash 3.2+ | macOS & Linux
# A subshell per pass keeps the menu usable with bash -c and no script on disk.
codex_cleaner() (
set -o pipefail
export LC_ALL=C
die(){ printf '  %s\n' "$*" >&2; exit 1; }
help_text(){
cat <<'EOF'
  CODEX CLEANER  /  macOS + Linux
  bash codex-cleaner.sh [menu|scan|list|clean|auto|paths|reset|restore|dry-run|check] [--days 30] [--clipboard] [--top] [--plain]
  menu    Interactive dashboard (default in a terminal)
  scan    Storage report only
  list    All eligible paths, no changes
  clean   Show paths and ask for DELETE before permanent removal
  auto    Cache and desktop logs only, requires 30+ days
  paths        Show storage locations
  dry-run      Simulate local reset, no writes
  check        Show compatibility requirements
  reset        Reset local state, keeping config.toml
  restore      Verify a backup and restore its original paths
  --no-web     Skip browser cache
  --no-code    Skip compiled browser code cache
  --no-logs    Skip desktop logs
  --clipboard  Check old pasted PNGs for local references before manual review
  --top        Show five largest local sessions
  --plain      Disable color
EOF
}
interactive=0; mode=menu; web_on=1; code_on=1; logs_on=1; days=30; clip=0; top=0; plain=0
case $1 in menu|panel|scan|list|clean|auto|paths|reset|restore|dry-run|check) mode=$1;shift;; esac
valid_days(){ [[ $1 =~ ^[1-9][0-9]{0,3}$ ]] && (( $1 <= 3650 )); }
while (( $# )); do
 case "$1" in
  help|-h|--help) help_text; exit;;
  --days) shift; valid_days "$1" || die 'Expected 1-3650 days'; days=$1;;
  --interactive) interactive=1;;
  --no-web) web_on=0;; --no-code) code_on=0;; --no-logs) logs_on=0;;
  --clipboard) clip=1;; --top) top=1;; --plain) plain=1;;
  *) die "Unknown option: $1";;
 esac
 shift
done
if [[ $mode == auto ]] && (( clip || days < 30 )); then die 'Auto requires 30+ days and excludes clipboard files.'; fi
if [[ $mode == menu && ( ! -t 0 || ! -t 1 ) ]]; then mode=scan; fi
a= b= g= y= d= z=; fill='#'; empty='.'
if [[ -t 1 && -z $NO_COLOR && $plain == 0 && $TERM != dumb ]]; then
 a=$'\033[96m'; b=$'\033[1m'; g=$'\033[92m'; y=$'\033[93m'; d=$'\033[90m'; z=$'\033[0m'
 fill='▪'; empty='·'
fi
running(){
 local procs
 procs=$(ps -A -o comm=) || return 0
 [[ -n $procs ]] || return 0
 grep -Eiq '(^|/)(codex|codex-desktop|codex-app|codex-app-server?|codex helper.*)$' <<< "$procs"
 [[ $? != 1 ]]
}
if [[ $mode == menu ]]; then
 view=home
 while :; do
  [[ $TERM == dumb ]] || printf '\033[2J\033[H'
  if [[ $view == home ]]; then
   printf '%s  CODEX CLEANER   /   Local data%s\n\n' "$a" "$z"
   if [[ -t 1 && $plain == 0 ]];then
    printf '  | Checking storage and compatibility...'
    (while :; do for frame in '/' '-' '\' '|';do printf '\r  %s Checking storage and compatibility...' "$frame"; sleep 0.1;done;done) &
    spin=$!
    status=$(codex_cleaner check --interactive 2>&1)
    kill "$spin" 2>/dev/null; wait "$spin" 2>/dev/null
    printf '\r                                              \r'
   else status=$(codex_cleaner check --interactive --plain 2>&1);fi
   printf '%s\n' "$status"
   printf '\n%s  [1] Preview full reset      See what would be deleted%s\n' "$g" "$z"
   printf '  [2] Restore backup          Put files back where they were\n'
   printf '  [3] Selective cleanup       Choose caches, logs or images\n\n'
   printf '%s  Full reset deletes local chats, past work and chat outputs.\n' "$y"
   printf '  It deletes auth.json without a backup. You may need to log in.%s\n\n' "$z"
   printf '  [R] Refresh     [Q] Quit\n  Choose > '
   read -r choice || break
   case $choice in 1) view=reset;;2) view=restore;;3) view=panel;;q|Q) break;;esac
   continue
  fi
  args=(--days "$days"); ((clip)) && args+=(--clipboard); ((top)) && args+=(--top); ((plain)) && args+=(--plain)
  ((web_on)) || args+=(--no-web)
  ((code_on)) || args+=(--no-code)
  ((logs_on)) || args+=(--no-logs)
  [[ $view == scan ]] && args+=(--top)
  if [[ $view == reset ]];then
   view=home
   if ! codex_cleaner dry-run "${args[@]}" --interactive;then
    printf '  Press Enter to return > ';read -r _ || exit;continue
   fi
   printf '\n  Close Codex Desktop and the CLI before continuing.\n'
   while :;do
    printf '  [C] Recheck and review reset options    [Enter] Back > '
    read -r choice || exit
    [[ $choice == c || $choice == C ]] || break
    if ! running;then view=reset;break;fi
    printf '%s  Codex may still be open. Close it and try again.%s\n' "$y" "$z"
   done
   [[ $view == home ]] && continue
   # Closing Codex can change the files. Build a fresh plan for confirmation.
   [[ $TERM == dumb ]] || printf '\033[2J\033[H'
  fi
  codex_cleaner "$view" "${args[@]}" --interactive
  if [[ $view != panel ]]; then printf '  Press Enter to return > ';read -r _ || exit;view=home;continue;fi
  printf '\n  [T] Set days     [A] Select all     [D] Defaults\n'
  printf '%s  [V] View files   [C] Clean          [M] More     [Q] Back%s\n  Choose > ' "$a" "$z"
  read -r choice || break
  case $choice in
   q|Q) view=home;;
   1) web_on=$((1-web_on));; 2) code_on=$((1-code_on));;
   3) logs_on=$((1-logs_on));; 4) clip=$((1-clip));;
   a|A) clip=1; web_on=1; code_on=1; logs_on=1;;
   d|D) days=30; clip=0; web_on=1; code_on=1; logs_on=1;;
   v|V) view=list;; c|C) view=clean;;
   m|M)
    [[ $TERM == dumb ]] || printf '\033[2J\033[H'
    printf '%s  CODEX CLEANER   /   More%s\n\n' "$a" "$z"
    printf '  [1] Disk usage and largest local chats\n  [2] Storage paths\n\n'
    printf '  Choose or press Enter to go back > ';read -r more || exit
    case $more in 1) view=scan;;2) view=paths;; esac;;
   t|T)
    printf '%s  Enter 10 to include only files older than 10 days.%s\n' "$a" "$z"
    while :; do
     printf '  Days (1-3650, Enter keeps %s) > ' "$days"
     read -r age || exit 0
     [[ -z $age ]] && break
     if valid_days "$age"; then days=$age; break; fi
     printf '%s  Enter a whole number from 1 to 3650.%s\n' "$y" "$z"
    done;;
  esac
 done
 exit 0
fi
os=$(uname -s)
base=${CODEX_HOME:-$HOME/.codex}
tmp=${TMPDIR:-/tmp}; tmp=${tmp%/}
# macOS commonly exposes the temporary directory through /var -> /private/var.
if [[ $os == Darwin && $tmp == /var/folders/* && -d /private$tmp ]]; then tmp=/private$tmp; fi
case $os in
 Darwin) web="$HOME/Library/Application Support/Codex"; logs="$HOME/Library/Logs/com.openai.codex";;
 Linux) web="${XDG_CONFIG_HOME:-$HOME/.config}/Codex"; logs="${XDG_STATE_HOME:-$HOME/.local/state}/codex/logs";;
 *) die 'Use codex-cleaner.ps1 on Windows.';;
esac
[[ $mode != auto &&  $mode != clean && $mode != reset && $mode != restore || $EUID -ne 0 ]] || die 'Run cleanup as a regular user.'
[[ $HOME == /* && $HOME != / && $base == /* && $base != / ]] || die 'Invalid home directory.'
physical(){
 local p=$1
 [[ $p == /* && $p != *'/../'* && $p != */.. ]] || return 1
 while [[ -n $p ]]; do [[ ! -L $p ]] || return 1; p=${p%/*}; done
}
meta(){
 if [[ $os == Darwin ]]; then stat -f '%z %m %i %d %u %l %c' "$1"
 else stat -c '%s %Y %i %d %u %h %Z' -- "$1"; fi
}
vault="$HOME/.codex-cleaner-backups"
chats="$HOME/Documents/Codex"
groups=(sessions archived_sessions cache sqlite dictation-history)
chat_re='^[0-9]{4}-[0-9]{2}-[0-9]{2}/[^./[:space:]]+/(work|outputs)/.+'
session_re='^(sessions/[0-9]{4}/[0-9]{2}/[0-9]{2}|archived_sessions)/rollout-[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}-[0-9]{2}-[0-9]{2}-[a-f0-9-]{36}[.]jsonl([.]zst)?$'
script_path=$0
[[ $script_path == /* ]] || script_path="$PWD/$script_path"
launch_dir=$(pwd -P) || die 'Cannot verify working directory.'
script_dir=$(cd -P -- "${script_path%/*}" && pwd -P) || die 'Cannot verify script path.'
root_re='^([.]codex-global-state[.]json([.]bak)?|auth[.]json([.]lock)?|auth[.]lock|cap_sid|installation_id|models_cache[.]json|history[.]jsonl|session_index[.]jsonl([.]lock)?|transcription-history[.]jsonl|realtime-voice-continuity[.]json|version[.]json|([.]codex-global-state|[a-z_]+_[0-9]+)[.]sqlite(-(wal|shm|journal))?)$'
cache_re='^((web/Codex/)?Default/(Partitions/[a-zA-Z0-9%._-]+/)?)?(Cache/Cache_Data|Code Cache/(js|wasm))/[0-9a-f]{16}_[01]$'
log_re='^([0-9]{4}/[0-9]{2}/[0-9]{2}/)?codex-desktop-[a-zA-Z0-9-]+[.]log$'
png_re='^codex-clipboard-[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}[.]png$'
reset=0; [[ $mode == reset || $mode == dry-run ]] && reset=1
custom_state(){
 [[ $base != "$HOME/.codex" || -n $CODEX_SQLITE_HOME ]] && return 0
 if [[ -f $base/config.toml ]]; then
  grep -Eq '^[[:space:]]*(sqlite_home|log_dir)[[:space:]]*=' "$base/config.toml"
  [[ $? != 1 ]] && return 0
 fi
 return 1
}
allowed(){
 local f=$1 scope=$2 parent rel
 [[ ${f##*/} != config.toml ]] || return 1
 [[ ${f##*/} != [Aa][Uu][Tt][Hh].[Jj][Ss][Oo][Nn] || $f == "$base/auth.json" ]] || return 1
 [[ $f == /* && $f != *[[:cntrl:]]* && $f != *'/./'* && $f != *'//'* && $f != *'/.git/'* && $f != *'/worktrees/'* ]] || return 1
 physical "$f" || return 1
 parent=${f%/*}
 while [[ -n $parent && $parent != "$HOME" ]]; do
  [[ ! -e $parent/.git && ! -L $parent/.git && ! -e $parent/.hg && ! -e $parent/.svn ]] || return 1
  [[ ! -f $parent/HEAD || ! -d $parent/objects || ! -d $parent/refs ]] || return 1
  parent=${parent%/*}
 done
 if [[ $f == "$web/"* ]]; then
  rel=${f#"$web"/}
  [[ $rel =~ $cache_re ]]
 elif [[ $f == "$logs/"* ]]; then [[ ${f#"$logs"/} =~ $log_re ]]
 elif [[ ${f%/*} == "$tmp" && -n $tmp ]]; then [[ ${f##*/} =~ $png_re ]]
 elif [[ $scope == 1 && $base == "$HOME/.codex" && $f == "$base/"* ]]; then
  rel=${f#"$base"/}
  [[ $rel =~ $root_re || $rel =~ $session_re || $rel =~ ^sqlite/codex(-dev)?[.]db$ || $rel == log/codex-tui.log ||
     $rel =~ ^cache/(codex_apps_server_info|codex_apps_tools|codex_app_directory|computer-use|remote_plugin_catalog)/[a-f0-9]{16,64}[.]json$ ||
     $rel =~ ^dictation-history/[a-f0-9]{64}/(metadata[.]json|[0-9]{10}[.]chunk)$ ]]
 elif [[ $scope == 1 && $f == "$chats/"* ]]; then
  rel=${f#"$chats"/}
  [[ $rel =~ $chat_re ]] || return 1
  local rest=${rel#*/} date=${rel%%/*}
  local folder="$chats/$date/${rest%%/*}"
  [[ $launch_dir/ != "$folder/"* && $script_dir/ != "$folder/"* ]]
 else return 1;fi
}
digest(){
 local v
 if [[ $os == Darwin ]]; then v=$(shasum -a 256 < "$1") || return 1
 else v=$(sha256sum < "$1") || return 1;fi
 printf '%s' "${v%% *}"
}
verify_storage(){
 local scope=$1 src=$2 p
 [[ $EUID -ne 0 && -d $HOME && -O $HOME ]] && physical "$HOME" || die 'Cannot verify user home.'
 for p in "$web" "$logs";do
  physical "$p" && [[ ! -e $p || ( -d $p && -O $p ) ]] || die "Unsafe storage path: $p"
 done
 running && die 'Preview is available. Close Codex or check process access before changes.'
 ((scope)) || return 0
 ! custom_state && physical "$base" && [[ -d $base && -O $base ]] || die 'Cannot verify default Codex home.'
 physical "$chats" && physical "$base/sqlite" && physical "$base/config.toml" || die 'Linked chat, config or database directory.'
 local needs_db=0
 for p in "$base"/*.sqlite* "$base"/.*.sqlite* "$base"/*.db* "$base"/.*.db* "$base/sqlite";do
  if [[ -e $p || -L $p ]];then needs_db=1;fi
 done
 if [[ -n $src ]] && grep -Eq '[.](sqlite|db)$' "$src/manifest";then needs_db=1;fi
 ((needs_db)) || return 0
 command -v python3 >/dev/null || die 'Cannot verify databases without Python 3 and sqlite3.'
 python3 -I - "$base" "$src" <<'PY' || die 'Database verification failed.'
import hashlib, json, os, sqlite3, sys
from pathlib import Path
base, source = Path(sys.argv[1]), sys.argv[2]
profile = {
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
def inspect(file, name):
    if name not in profile or file.is_symlink() or not file.is_file() or file.stat().st_nlink != 1 or file.stat().st_uid != os.getuid():
        sys.exit("Unknown database, link or SQLite sidecar: " + name)
    db = sqlite3.connect(file.as_uri() + '?mode=ro&immutable=1', uri=True)
    try:
        db.execute("PRAGMA trusted_schema=OFF")
        db.row_factory = sqlite3.Row
        rows = [dict(r) for r in db.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name")]
        digest = hashlib.sha256(json.dumps(rows,ensure_ascii=False,separators=(',',':')).encode()).hexdigest()
        if [db.execute("PRAGMA user_version").fetchone()[0],digest] != profile[name] or db.execute("PRAGMA quick_check").fetchone()[0] != "ok":
            sys.exit("Unexpected or damaged database: " + name)
    finally:
        db.close()
for f in base.iterdir():
    if ('.sqlite' in f.name or '.db' in f.name) and f.name != '.sqlite-maintenance.lock':
        inspect(f, f.name)
if (base/'sqlite').exists():
    for f in (base/'sqlite').iterdir():
        inspect(f, 'sqlite/'+f.name)
if source:
    for i, line in enumerate((Path(source)/'manifest').read_text().splitlines()[1:]):
        path = line.split('\t',1)[1]
        if path.startswith(str(base)+'/') and path.endswith(('.db','.sqlite')):
            inspect(Path(source)/(str(i)+'.bin'),str(Path(path).relative_to(base)))
PY
}
overview(){
 local folders=("$base/sessions" "$base/archived_sessions" "$web" "$chats" "$logs" "$vault")
 local names=('Chats' 'Archives' 'Browser data' 'Documents/Codex' 'Desktop logs' 'Local backups')
 local sizes=() max=1 i j n kb free bar total=0
 for ((i=0;i<${#folders[@]};i++));do
  n=0
  if [[ -d ${folders[i]} ]] && physical "${folders[i]}";then
   kb=$(du -skx "${folders[i]}" 2>/dev/null | awk 'NR==1{print $1}') && [[ $kb =~ ^[0-9]+$ ]] && n=$kb
  fi
  sizes[i]=$n; ((total+=n)); ((n>max)) && max=$n
 done
 free=$(df -Pk "$HOME" | awk 'END{printf "%.2f GB free",$4*1024/1e9}')
 printf '  ----------------------------------------------------------------\n'
 printf '  %-40s %23s\n' "$(awk -v k="$total" 'BEGIN{printf "%.2f GB used by these folders",k*1024/1e9}')" "$free"
 printf '  ----------------------------------------------------------------\n'
 for ((i=0;i<${#folders[@]};i++));do
  n=${sizes[i]};bar=''
  for ((j=0;j<24;j++));do if ((j*max<24*n));then bar=$bar'#';else bar=$bar'.';fi;done
  printf '  %-22s  %s  %14s\n' "${names[i]}" "$bar" "$(awk -v k="$n" 'BEGIN{printf "%.2f MB",k*1024/1e6}')"
 done
 printf '\n  Choose [1] to see how much space a reset could free.\n  ----------------------------------------------------------------\n'
}
if [[ $mode == check ]];then
 ((interactive)) && overview
 verify_storage 1
 echo '  Storage checked. We will check again before making changes.'
 exit 0
fi
if [[ $mode == reset || $mode == clean || $mode == auto ]];then verify_storage "$reset";fi
check_space(){
 local dest=$1 bytes=$2 count=$3 free reserve required
 free=$(df -Pk "$dest" | awk 'END{print $4}') || die 'Cannot measure free space.'
 [[ $free =~ ^[0-9]+$ ]] || die 'Cannot measure free space.'
 reserve=$(((bytes+19)/20)); ((reserve>=67108864)) || reserve=67108864
 required=$((bytes+count*65536+reserve)); free=$((free*1024))
 printf '  Required with reserve: %s bytes, available: %s bytes\n' "$required" "$free"
 ((free>=required)) || die "Need $((required-free)) more bytes. Nothing changed."
}
backup_info(){
 printf '  Backup folder / %q\n' "$vault"
 echo '  Uncompressed, unencrypted copies. Keep this folder private.'
 echo '  SHA-256 checks each copy. Use [2] to restore original paths.'
}
snapshot(){
 local paths=("$@")
 local dir i f hash copy details total=0 dest=$HOME
 ((${#paths[@]})) || return 0
 physical "$vault" || die 'Invalid backup path.'
 for f in "${paths[@]}";do
  [[ $f != "$base/auth.json" ]] || die 'Cannot back up auth.json.'
  details=$(meta "$f") || die 'Cannot determine backup size.'
  ((total+=${details%% *}))
 done
 [[ -d $vault ]] && dest=$vault
 check_space "$dest" "$total" "${#paths[@]}"
 umask 077
 mkdir -p "$vault" && [[ -O $vault ]] && chmod 700 "$vault" || die 'Backup directory unavailable.'
 dir=$(mktemp -d "$vault/$(date +%Y%m%d-%H%M%S)-XXXXXXXX") || die 'Cannot start backup.'
 printf '  Copying and verifying %s files in %s\n' "${#paths[@]}" "$dir"
 printf '%s\n' "$reset" > "$dir/pending" || die 'Cannot write backup.'
 i=0
 for f in "${paths[@]}"; do
  allowed "$f" "$reset" && [[ -f $f && -O $f ]] || die "Unsafe source: $f"
  copy="$dir/$i.bin"
  cp -p "$f" "$copy" || die 'Copy failed. No files removed.'
  hash=$(digest "$copy") && [[ -n $hash && $hash == "$(digest "$f")" ]] || die 'Backup verification failed. Nothing removed.'
  printf '%s\t%s\n' "$hash" "$f" >> "$dir/pending" || die 'Manifest failed.'
  ((i++))
  printf '  [Backup %s/%s] %q\n' "$i" "${#paths[@]}" "$f"
 done
 digest "$dir/pending" > "$dir/manifest.sha256" || die 'Cannot checksum backup.'
 mv "$dir/pending" "$dir/manifest" || die 'Could not commit backup.'
 printf '  Verified backup: %s\n' "$dir"
}
restore_snapshot(){
 local sources=() slot=0 src
 local sets=() targets=() checks=() current=() dir f hash i=0 pick stage
 local parent details dev j volumes=() folders=() sizes=() counts=()
 physical "$vault" && [[ -d $vault && -O $vault ]] || die 'No backup directory.'
 for dir in "$vault"/*; do
  [[ ${dir##*/} =~ ^[0-9]{8}-[0-9]{6}-[a-zA-Z0-9]{8}$ && -f $dir/manifest ]] && physical "$dir/manifest" || continue
  sets+=("$dir"); printf '  [%s] %s\n' "${#sets[@]}" "${dir##*/}"
 done
 ((${#sets[@]})) || die 'No complete backups.'
 printf '  Backup number (Enter cancels) > '; read -r pick
 [[ $pick =~ ^[1-9][0-9]{0,5}$ ]] && ((pick<=${#sets[@]})) || exit 0
 dir=${sets[pick-1]}
 physical "$dir/manifest.sha256" && [[ -s $dir/manifest.sha256 && $(digest "$dir/manifest") == "$(cat "$dir/manifest.sha256")" ]] || die 'Incomplete or damaged backup.'
 paths=()
 {
  read -r reset
  [[ $reset == 0 || $reset == 1 ]] || die 'Invalid backup.'
  while IFS=$'\t' read -r hash f; do
   src="$dir/$slot.bin"; ((slot++))
   if [[ ${f##*/} == [Aa][Uu][Tt][Hh].[Jj][Ss][Oo][Nn] ]];then echo '  Skipping auth.json in older backup.';continue;fi
   allowed "$f" "$reset" && [[ $hash =~ ^[0-9a-f]{64}$ && -f $src ]] && physical "$src" && [[ $(digest "$src") == "$hash" ]] || die "Invalid path or damaged backup: $f"
   sources[i]=$src
   parent=${f%/*}
   while [[ -n $parent && ! -d $parent ]];do parent=${parent%/*};done
   [[ -n $parent ]] && details=$(meta "$parent") || die 'Cannot locate target volume.'
   read -r _ _ _ dev _ <<< "$details"
   for ((j=0;j<${#volumes[@]};j++));do [[ ${volumes[j]} == "$dev" ]] && break;done
   volumes[j]=$dev;folders[j]=$parent
   details=$(meta "$src") || die 'Cannot measure restore files.'
   ((sizes[j]+=${details%% *},counts[j]++))
   if [[ -e $f ]]; then
    [[ -f $f && -O $f ]] || die "Unsafe destination: $f"
    paths+=("$f")
    current[i]=$(digest "$f") || die "Cannot verify $f"
   fi
   targets+=("$f");checks+=("$hash");((i++))
  done
 } < "$dir/manifest"
 ((i)) || { echo '  No files to restore.';exit 0; }
 verify_storage "$reset" "$dir"
 printf '  Verified %s files / %q\n' "$i" "$dir"
 printf '  Restore %s files. %s current files will be replaced.\n' "$i" "${#paths[@]}"
 echo '  Other files stay in place. If interrupted, restore can be partial.'
 backup=0
 if ((${#paths[@]}));then
  backup_info
  printf '  Back up every file being replaced? [Y/n] (Q cancels) > '
  read -r answer || exit 0
  case $answer in
   y|Y|yes|YES|'') backup=1;;
   n|N|no|NO) echo '  No backup. Replaced files cannot be recovered.';;
   *) exit 0;;
  esac
 fi
 printf '  Type RESTORE to continue or V to view destination paths > '
 read -r answer || exit 0
 if [[ $answer == v || $answer == V ]];then
  for ((j=0;j<${#targets[@]};j++));do
   if [[ -n ${current[j]} ]];then printf '  [Replace] %q\n' "${targets[j]}"
   else printf '  [Create] %q\n' "${targets[j]}";fi
  done
  printf '  Type RESTORE > '
  read -r answer || exit 0
 fi
 [[ $answer == RESTORE ]] || exit 0
 verify_storage "$reset" "$dir"
 ((backup)) && snapshot "${paths[@]}"
 for ((j=0;j<${#volumes[@]};j++));do
  check_space "${folders[j]}" "${sizes[j]}" "${counts[j]}"
 done
 verify_storage "$reset" "$dir"
 running && die 'Close Codex first.'
 trap 'if [[ -n $stage && -f $stage && ! -L $stage ]];then command rm -f -- "$stage";fi' EXIT
 for ((i=0;i<${#targets[@]};i++)); do
  f=${targets[i]}
  allowed "$f" "$reset" && mkdir -p "${f%/*}" || die 'Unsafe destination.'
  stage=$(mktemp "${f%/*}/.codex-restore.XXXXXXXX") || die 'Could not stage restore.'
  cp -p "${sources[i]}" "$stage" && [[ $(digest "$stage") == "${checks[i]}" ]] || die "Staging failed: $f"
  allowed "$f" "$reset" || die 'Destination changed.'
  if [[ -n ${current[i]} ]];then
   [[ -f $f && $(digest "$f") == "${current[i]}" ]] && mv -f "$stage" "$f" || die "Changed destination: $f"
  else
   [[ ! -e $f ]] && mv -n "$stage" "$f" && [[ ! -e $stage ]] || die "New destination: $f"
  fi
  stage=''
  [[ $(digest "$f") == "${checks[i]}" ]] || die "Restore incomplete: $f"
  printf '  [Restored %s/%s] %q\n' "$((i+1))" "${#targets[@]}" "$f"
 done
 trap - EXIT
 printf '  Restored and verified %s files.\n' "$i"
}
if [[ $mode == paths ]]; then
 for p in "$base" "${CODEX_SQLITE_HOME:-$base}" "$base/log" "$web" "$logs" "$tmp" "$chats" "$vault"; do
  status='missing or linked'; [[ -d $p ]] && physical "$p" && status=found
  printf '  [%s] %s\n' "$status" "$p"
 done
 printf '  CLI and desktop may share Codex home. Temp only covers Codex clipboard PNGs.\n'
 custom_state && printf '  Custom storage settings detected. Check config.toml.\n'
 exit 0
fi
if [[ $mode == restore ]]; then
 running && die 'Close Codex first.'
 restore_snapshot
 exit 0
fi
size(){ awk -v n="$1" 'BEGIN{split("B KB MB GB TB",u);i=1;while(n>=1000&&i<5){n/=1000;i++}printf "%.2f %s",n,u[i]}'; }
# Aggregate summaries use filesystem blocks. Cleanup plans use logical bytes.
labels=(); totals=(); ready=(); paths=(); stamps=()
sum=0; max=1; eligible=0; count=0; skipped=0; idx=-1
cut=$(( $(date +%s) - 86400*days ))
row(){
 idx=$((idx+1)); labels[idx]=$1; totals[idx]=0; ready[idx]=0
}
measure(){
 local dir=$1 kb
 [[ -e $dir ]] || return
 physical "$dir" || { ((skipped++)); return; }
 kb=$(du -sk "$dir" | awk 'NR==1{print $1}') || { ((skipped++));return; }
 totals[idx]=$((totals[idx]+kb*1024))
}
if ((reset)); then
 skip_home=0
 if custom_state;then
  [[ $mode == dry-run ]] || die 'Reset requires default Codex home, SQLite and log paths.'
  skip_home=1; echo '  Partial estimate. Custom Codex storage excluded.'
 fi
 if [[ $mode != dry-run ]]; then running && die 'Close the Codex app and CLI before reset.'; fi
 tag='REVIEW CHANGES'
 [[ $mode == dry-run ]] && tag='PREVIEW'
 printf '%s  FULL LOCAL RESET   /   %s%s\n' "$a" "$tag" "$z"
 echo '  ------------------------------------------------------------------'
 if [[ $mode == dry-run ]];then echo '  Preview only. No files will change.'
 else echo '  Nothing changes until you type RESET.';fi
 echo '  Full reset ignores the age and category filters.'
 printf '\n%s  WHAT RESET DELETES%s\n' "$a" "$z"
 printf '    Chats, archives, databases, browser cache, logs and pasted images\n'
 reset_file(){
  local path=$1 details bytes mt ino dev uid links ct
  [[ -f $path && ! -L $path && -O $path ]] || return
  allowed "$path" 1 || return
  if ! details=$(meta "$path");then
   [[ $mode == dry-run ]] || die "Could not read $path"
   printf '  Skipped unreadable file: %q\n' "$path";return
  fi
  read -r bytes mt ino dev uid links ct <<< "$details"
  ((links==1 && uid==EUID)) || return
  paths[count]=$path; stamps[count]=$details
  ((count++)); ((eligible+=bytes))
  if [[ -t 1 && $plain == 0 ]] && ((count%100==0));then printf '\r  Scanning local files... %s' "$count";fi
 }
 if ((!skip_home));then
  for p in "$base"/* "$base"/.codex-global-state* "$base/log/codex-tui.log"; do reset_file "$p"; done
 else groups=();fi
 for p in "$tmp"/codex-clipboard-*.png;do reset_file "$p";done
 for root in "${groups[@]}" "$web" "$logs" "$chats";do
  [[ $root == /* ]] || root="$base/$root"
  [[ -d $root ]] && physical "$root" || continue
  scanned=0
  while IFS= read -r -d '' p; do
   if [[ $p == SCAN_OK ]];then scanned=1;break;fi
   if [[ $root == "$base/sessions" || $root == "$base/archived_sessions" ]] && [[ $mode == reset ]] && ! allowed "$p" 1;then die 'Unrecognized session file.';fi
   reset_file "$p"
  done < <(find "$root" -xdev -name .git -prune -o -type f -print0 && printf 'SCAN_OK\0')
  if ((!scanned));then
   [[ $mode == dry-run ]] || die "Incomplete scan: $root"
   printf '  Partial estimate. Could not read all of %q\n' "$root"
  fi
 done
 [[ -t 1 && $plain == 0 ]] && printf '\r                                        \r'
 printf '    %s files / %s\n' "$count" "$(size "$eligible")"
 printf '\n%s  HOW MUCH SPACE YOU COULD FREE%s\n' "$a" "$z"
 printf '    %-40s %18s\n' 'With backup on this drive' 'About 0 B' 'Without backup' "Up to $(size "$eligible")"
 printf '\n%s  BEFORE YOU RESET%s\n' "$y" "$z"
 echo '    You lose local chats and sidebar links. Cloud data stays.'
 echo '    Reset deletes past chat work and outputs in Documents/Codex.'
 printf '%s    Reset deletes auth.json without a backup. You may need to log in.%s\n' "$y" "$z"
 printf '\n%s  WHAT STAYS%s\n' "$g" "$z"
 echo '    Other project folders, Git repos, worktrees and config.toml'
 echo '    Skills, plugins, generated_images and installed tools'
 echo '  ------------------------------------------------------------------'
 if [[ $mode == dry-run ]]; then
  for ((i=0;i<count;i++)); do
   if ((interactive)) && [[ -t 1 ]];then
    if ((i%100==0 || i+1==count));then printf '\r  Checking files  %d/%d' "$((i+1))" "$count";fi
   else
    printf '  [DRY RUN %d/%d] Would remove %q\n' "$((i+1))" "$count" "${paths[i]}"
   fi
  done
  if ((interactive && count)) && [[ -t 1 ]];then printf '\n';fi
  echo '  Preview complete. No files changed. No backup created.'
  exit 0
 fi
 ((count)) || exit 0
else
blocked=0; incomplete=0; refs=''
# Collect only clipboard filenames. A read error disables the entire image group.
scan_references(){
 local root f links
 [[ -d $base ]] && physical "$base" || return 1
 for root in "$base/sessions" "$base/archived_sessions" "$base/sqlite"; do
  [[ ! -L $root ]] || return 1
  [[ -e $root ]] || continue
  [[ -d $root && -r $root && -x $root ]] || return 1
  links=$(find "$root" -type l -print) || return 1
  [[ -z $links ]] || return 1
  compressed=$(find "$root" -type f -name '*.zst' -print) || return 1
  [[ -z $compressed ]] || return 1
  find "$root" -type f -exec sh -c '
   grep -ahEio "codex-clipboard-[a-f0-9-]{36}[.]png" "$@" || [ "$?" = 1 ]
  ' grep {} + || return 1
 done
 for f in "$base"/*.json "$base"/*.jsonl "$base"/.*.json "$base"/*.sqlite* "$base"/.*.sqlite* "$base"/*.db*; do
  [[ ! -L $f ]] || return 1
  [[ -f $f ]] || continue
  grep -ahEio 'codex-clipboard-[a-f0-9-]{36}[.]png' "$f" || [[ $? == 1 ]] || return 1
 done
 return 0
}
if ((clip)); then
 printf '  Checking pasted image names against local chat data...\n'
 custom_state && incomplete=1
 refs=$(scan_references | tr '[:upper:]' '[:lower:]' | sort -u) || incomplete=1
fi
paired(){
 local other=1
 [[ $1 == *_1 ]] && other=0
 [[ -e ${1%?}$other || -e ${1%?}s || -L ${1%?}$other || -L ${1%?}s ]]
}
candidate(){
 local path=$1 details bytes mt ino dev uid links ct
 [[ -f $path && ! -L $path && -O $path ]] || return
 details=$(meta "$path") || return
 read -r bytes mt ino dev uid links ct <<< "$details"
 if [[ ${labels[idx]} == 'Pasted images' ]]; then
  totals[idx]=$((totals[idx]+bytes))
  ((clip)) || return
 fi
 (( links == 1 && uid == EUID )) || return
 if ((idx==webrow || idx==coderow)); then
  totals[idx]=$((totals[idx]+bytes))
  if ((idx==webrow && !web_on || idx==coderow && !code_on)); then return; fi
  (( mt < cut )) || return
  if paired "$path"; then ((blocked++)); return; fi
 elif ((idx==logrow)); then
  ((logs_on && mt < cut)) || return
 else
  ((mt < cut)) || return
  local basename
  basename=$(printf '%s' "${path##*/}" | tr '[:upper:]' '[:lower:]')
  if ((incomplete)) || [[ $refs == *"$basename"* ]]; then ((blocked++)); return; fi
 fi
 paths[count]=$path; stamps[count]=$details
 ((count++)); ((eligible+=bytes)); ((ready[idx]+=bytes))
}
row 'Local Codex chats'; measure "$base/sessions"
row 'Archived local chats'; measure "$base/archived_sessions"
row 'Databases'
for p in "$base"/*.sqlite "$base"/*.sqlite-* "$base"/.*.sqlite*; do [[ -f $p ]] && measure "$p"; done
row 'Creative files'
for p in generated_images attachments visualizations plans; do measure "$base/$p"; done
row 'Git worktrees'; measure "$base/worktrees"
row 'Other selected data'
for p in plugins skills packages cache .sandbox-bin; do measure "$base/$p"; done
row 'Runtimes'; measure "$HOME/.cache/codex-runtimes"
row 'Other browser data'; otherrow=$idx; measure "$web"
row 'Browser cache'; webrow=$idx
row 'Code cache'; coderow=$idx
cache_re='^((web/Codex/)?Default/(Partitions/[a-zA-Z0-9%._-]+/)?)?(Cache/Cache_Data|Code Cache/(js|wasm))/[0-9a-f]{16}_[01]$'
if [[ -d $web ]] && physical "$web"; then
 while IFS= read -r -d '' p; do
  rel=${p#"$web"/}
  idx=$webrow; [[ $rel == *"Code Cache/"* ]] && idx=$coderow
  [[ $rel =~ $cache_re ]] && candidate "$p"
 done < <(find "$web" -type f -name '*_[01]' -print0)
fi
idx=$coderow
totals[otherrow]=$((totals[otherrow]-totals[webrow]-totals[coderow]))
((totals[otherrow]>=0)) || totals[otherrow]=0
row 'Desktop logs'; logrow=$idx; measure "$logs"
if [[ -d $logs ]] && physical "$logs"; then
 while IFS= read -r -d '' p; do
  rel=${p#"$logs"/}
  [[ $rel =~ ^([0-9]{4}/[0-9]{2}/[0-9]{2}/)?codex-desktop-[a-zA-Z0-9-]+\.log$ ]] && candidate "$p"
 done < <(find "$logs" -type f -name 'codex-desktop-*.log' -print0)
fi
row 'Pasted images'
if [[ $tmp == /* && -d $tmp ]] && physical "$tmp"; then
 for p in "$tmp"/codex-clipboard-*.png; do
  [[ ${p##*/} =~ ^codex-clipboard-[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}\.png$ ]] && candidate "$p"
 done
fi
if [[ $mode == panel || ( $interactive == 1 && ( $mode == list || $mode == clean ) ) ]]; then
 unit=days; ((days == 1)) && unit=day
 printf '%s  CODEX CLEANER                                     LOCAL%s\n\n' "$a" "$z"
 printf '%s  %s selected   /   %s files   /   Older than %s %s%s\n' "$b" "$(size "$eligible")" "$count" "$days" "$unit" "$z"
 printf '  -------------------------------------------------------\n  Toggle    Category                  Total    Selected\n'
 number=0
 for i in "$webrow" "$coderow" "$logrow" "$idx"; do
  ((number++)); mark=' '; tag=off; tone=$d
  if ((i==webrow && web_on || i==coderow && code_on || i==logrow && logs_on || i==idx && clip)); then
   mark=x; tag=$(size "${ready[i]}"); tone=$b
   ((ready[i])) && tone=$g
   if ((i==idx && incomplete)); then tag=skipped; tone=$y;fi
  fi
  printf '%s  [%s]  [%s]  %-20s  %10s  %10s%s\n' "$tone" "$number" "$mark" "${labels[i]}" "$(size "${totals[i]}")" "$tag" "$z"
 done
 printf '  -------------------------------------------------------\n'
 if running; then
  printf '%s  Close Codex and its CLI to enable cleanup.%s\n' "$y" "$z"
  [[ $mode == clean ]] && exit 1
 fi
 if ((incomplete)); then printf '%s  Image links could not be checked. All images kept.%s\n' "$y" "$z"
 elif ((clip)); then printf '%s  Some image references may be undetectable.%s\n' "$y" "$z"; fi
 [[ $mode == panel ]] && exit 0
 if ((!count)); then echo '  No files selected.';exit 0;fi
 if [[ $mode == list ]]; then
  for ((i=0;i<count;i++)); do
   if ((i && i%10==0)); then
    printf '  %s of %s | Enter for more, Q to stop > ' "$i" "$count"
    read -r more || exit
    [[ $more == q || $more == Q ]] && break
   fi
   printf '  %10s B  %q\n' "${stamps[i]%% *}" "${paths[i]}"
  done
  exit 0
 fi
else
for n in "${totals[@]}"; do ((sum+=n)); ((n>max)) && max=$n; done
line="  ----------------------------------------------------------------"
printf '\n%s  CODEX  /  CLEANER                            %18s%s\n' "$a" "$(printf %s "$mode" | tr '[:lower:]' '[:upper:]')" "$z"
printf '%s%s%s\n  %s%s scanned    %s eligible    %s files%s\n' "$d" "$line" "$z" "$b" "$(size "$sum")" "$(size "$eligible")" "$count" "$z"
unit=days; ((days == 1)) && unit=day
printf '%s  Only files older than %s %s qualify for cleanup.%s\n' "$a" "$days" "$unit" "$z"
printf '%s%s\n  CATEGORY                 RELATIVE SIZE         TOTAL     ELIGIBLE%s\n' "$d" "$line" "$z"
for i in $(for ((j=0;j<=idx;j++)); do echo "${totals[j]} $j"; done | sort -rn | awk '{print $2}'); do
 n=${totals[i]}; ((n || ready[i])) || continue
 tag=protected; tone=$d
 if ((ready[i])); then tag=$(size "${ready[i]}"); tone=$g
 elif ((i==webrow || i==coderow || i==logrow || i==idx)); then
  tag=off
  if ((i==webrow && web_on || i==coderow && code_on || i==logrow && logs_on || i==idx && clip)); then tag='0 B'; fi
 fi
 bar=''
 for ((j=0;j<16;j++)); do if ((j*max<16*n)); then bar=$bar$fill; else bar=$bar$empty; fi; done
 printf '  %-23s  %s%s%s  %10s  %s%11s%s\n' "${labels[i]}" "$a" "$bar" "$z" "$(size "$n")" "$tone" "$tag" "$z"
done
printf '%s%s%s\n' "$d" "$line" "$z"
printf '%s  Kept on disk: Codex chat history, archives and app settings.\n' "$a"
printf '  Project files stay intact, including uncommitted Git changes.%s\n' "$z"
printf '%s  No connection to ChatGPT or Codex Cloud.%s\n' "$d" "$z"
((blocked)) && printf '%s  Kept %s linked or unverified files.%s\n' "$y" "$blocked" "$z"
if ((incomplete)); then printf '%s  Reference check incomplete. All pasted images excluded.%s\n' "$y" "$z"
elif ((clip)); then printf '%s  Local name check only. Other image references may exist.%s\n' "$y" "$z"; fi
locked=0
if running; then locked=1; printf '%s  Codex open or process check unavailable. Cleanup locked.%s\n' "$y" "$z"; fi
((skipped)) && printf '  Skipped links or unreadable roots: %d\n' "$skipped"
if ((top)); then
 printf '%s  Largest chat files  /  read only%s\n' "$a" "$z"
 for root in "$base/sessions" "$base/archived_sessions"; do
  [[ -d $root ]] && physical "$root" || continue
  while IFS= read -r -d '' p; do
   details=$(meta "$p") || continue
   printf '%s %q\n' "${details%% *}" "$p"
  done < <(find "$root" -type f -name '*.jsonl' -print0)
 done | sort -rn | head -5 | while read -r n path; do printf '  %10s  %s\n' "$(size "$n")" "$path"; done
fi
if [[ $mode == scan ]]; then exit 0; fi
((clip)) && printf '%s  Pasted images may be referenced by old chats.%s\n' "$y" "$z"
if [[ $mode != list ]] && ((locked && count)); then die 'Close Codex first.'; fi
if [[ $mode != auto ]]; then
 for ((i=0;i<count;i++)); do printf '  %10s B  %q\n' "${stamps[i]%% *}" "${paths[i]}"; done
fi
if [[ $mode == list || $count == 0 ]]; then exit 0; fi
fi
fi
running && die 'Close Codex first.'
if [[ $mode == clean || $mode == reset ]]; then
 backup_paths=()
 for f in "${paths[@]}";do [[ $f == "$base/auth.json" ]] || backup_paths+=("$f");done
 answer=n
 if ((${#backup_paths[@]}));then
  backup_info
  printf '  Back up %s files? [Y/n]    [Q] Cancel > ' "${#backup_paths[@]}"
  read -r answer || exit 0
 fi
 case $answer in
  Y|y|yes|YES|'') backup=1; action="Back up ${#backup_paths[@]} and remove";;
  n|N|no|NO) backup=0; action='Permanently remove without backup';echo '  No backup. This removal cannot be undone.';;
  *) echo '  Cancelled.'; exit 0;;
 esac
 word=DELETE; ((reset)) && word=RESET
 ((count>${#backup_paths[@]})) && echo '  WARNING   auth.json will be deleted without backup.'
 printf '  %s %s files? Type %s > ' "$action" "$count" "$word"
 read -r answer
 [[ $answer == "$word" ]] || { echo '  Cancelled.'; exit 0; }
 verify_storage "$reset"
 if ((backup));then snapshot "${backup_paths[@]}";fi
fi
verify_storage "$reset"
running && die 'Close Codex first.'
removed=0; bytes=0
for ((i=0;i<count;i++)); do
 p=${paths[i]}
 allowed "$p" "$reset" && [[ -f $p && -O $p ]] || continue
 details=$(meta "$p") || continue
 [[ $details == "${stamps[i]}" ]] || continue
 if ((!reset)) && [[ ${p##*/} =~ ^[a-f0-9]{16}_[01]$ ]] && paired "$p"; then continue; fi
 if command rm -f -- "$p"; then ((removed++)); ((bytes+=${details%% *})); printf '  [Removed %d/%d] %q\n' "$removed" "$count" "$p";fi
done
printf '  Removed %s files / %s. Skipped %s.\n' "$removed" "$(size "$bytes")" "$((count-removed))"
((removed == count)) || exit 2
exit 0
)
codex_cleaner "$@"
