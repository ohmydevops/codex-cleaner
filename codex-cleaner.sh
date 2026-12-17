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
if [[ $mode == menu ]]; then
 view=home
 while :; do
  [[ $TERM == dumb ]] || printf '\033[2J\033[H'
  if [[ $view == home ]]; then
   printf '%s  CODEX CLEANER   /   Local data%s\n\n' "$a" "$z"
   printf '%s  READ ONLY   /   No verified macOS or Linux profile%s\n' "$y" "$z"
   printf '  [1] Disk report    [2] Dry run    [3] More options    [Q] Quit\n  Choose > '
   read -r choice || break
   case $choice in 1) view=scan;;2) view=dry-run;;3) view=panel;;q|Q) break;;esac
   continue
  fi
  args=(--days "$days"); ((clip)) && args+=(--clipboard); ((top)) && args+=(--top); ((plain)) && args+=(--plain)
  ((web_on)) || args+=(--no-web)
  ((code_on)) || args+=(--no-code)
  ((logs_on)) || args+=(--no-logs)
  [[ $view == scan ]] && args+=(--top)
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
    printf '  [1] Disk usage and largest local chats\n  [2] Storage paths\n  [3] Restore a local backup\n'
    printf '%s  [4] Reset local data (includes chats and sign-in)%s\n\n' "$y" "$z"
    printf '  Choose or press Enter to go back > ';read -r more || exit
    case $more in 1) view=scan;;2) view=paths;;3) view=restore;;4) view=reset;; esac;;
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
echo '  READ ONLY | No verified macOS/Linux version and storage profile.'
echo '  Supported writes require Windows MSIX 26.1212.5555.0, CLI 0.165.0, SQLite v1.'
case $mode in check|auto|reset|restore|clean) die 'LOCKED. No changes allowed.';; esac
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
running(){
 local procs
 procs=$(ps -A -o comm=) || return 0
 [[ -n $procs ]] || return 0
 grep -Eiq '(^|/)(codex|codex-desktop|codex-app|codex helper.*)$' <<< "$procs"
}
meta(){
 if [[ $os == Darwin ]]; then stat -f '%z %m %i %d %u %l %c' "$1"
 else stat -c '%s %Y %i %d %u %h %Z' -- "$1"; fi
}
vault="$HOME/.codex-cleaner-backups"
groups=(sessions archived_sessions cache sqlite dictation-history memories)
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
 [[ $f == /* && $f != *[[:cntrl:]]* && $f != *'/./'* && $f != *'//'* && $f != *'/.git/'* && $f != *'/worktrees/'* ]] || return 1
 physical "$f" || return 1
 parent=${f%/*}
 while [[ -n $parent && $parent != "$HOME" ]]; do
  [[ ! -e $parent/.git && ! -L $parent/.git ]] || return 1
  parent=${parent%/*}
 done
 if [[ $f == "$web/"* ]]; then
  rel=${f#"$web"/}
  [[ $rel =~ $cache_re || ( $scope == 1 && $rel =~ ^(web/Codex/)?(Default/|Cache/|Code\ Cache/|GPUCache/|Local\ State$|Preferences$|Cookies$|Cookies-journal$|Session\ Storage/|Local\ Storage/|IndexedDB/|Network/) ) ]]
 elif [[ $f == "$logs/"* ]]; then [[ ${f#"$logs"/} =~ $log_re ]]
 elif [[ ${f%/*} == "$tmp" && -n $tmp ]]; then [[ ${f##*/} =~ $png_re ]]
 elif [[ $scope == 1 && $base == "$HOME/.codex" && $f == "$base/"* ]]; then
  rel=${f#"$base"/}
  [[ $rel =~ $root_re || $rel =~ ^(sessions|archived_sessions|cache|sqlite|dictation-history|memories)/ || $rel == log/codex-tui.log ]]
 else return 1;fi
}
digest(){
 local v
 if [[ $os == Darwin ]]; then v=$(shasum -a 256 < "$1") || return 1
 else v=$(sha256sum < "$1") || return 1;fi
 printf '%s' "${v%% *}"
}
snapshot(){
 local dir i f hash copy
 ((${#paths[@]})) || return 0
 physical "$vault" || die 'Invalid backup path.'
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
 done
 mv "$dir/pending" "$dir/manifest" || die 'Could not commit backup.'
 printf '  Verified backup: %s\n' "$dir"
}
restore_snapshot(){
 local sets=() targets=() checks=() extra=() dir f hash i=0 pick q suffix
 physical "$vault" && [[ -d $vault && -O $vault ]] || die 'No backup directory.'
 for dir in "$vault"/*; do
  [[ ${dir##*/} =~ ^[0-9]{8}-[0-9]{6}-[a-zA-Z0-9]{8}$ && -f $dir/manifest ]] && physical "$dir/manifest" || continue
  sets+=("$dir"); printf '  [%s] %s\n' "${#sets[@]}" "${dir##*/}"
 done
 ((${#sets[@]})) || die 'No complete backups.'
 printf '  Backup number (Enter cancels) > '; read -r pick
 [[ $pick =~ ^[1-9][0-9]{0,5}$ ]] && ((pick<=${#sets[@]})) || exit 0
 dir=${sets[pick-1]}
 paths=()
 {
  read -r reset
  [[ $reset == 0 || $reset == 1 ]] || die 'Invalid backup.'
  while IFS=$'\t' read -r hash f; do
   allowed "$f" "$reset" && [[ $hash =~ ^[0-9a-f]{64}$ && -f $dir/$i.bin ]] && physical "$dir/$i.bin" && [[ $(digest "$dir/$i.bin") == "$hash" ]] || die "Invalid path or damaged backup: $f"
   if [[ -e $f ]]; then
    [[ -f $f && -O $f ]] || die "Unsafe destination: $f"
    paths+=("$f")
   fi
   targets+=("$f");checks+=("$hash");((i++))
  done
 } < "$dir/manifest"
 ((i)) || die 'Empty backup.'
 if ((reset)); then
  custom_state && die 'Custom database paths detected. Restore manually.'
  for f in "${targets[@]}"; do
   [[ $f == *.sqlite || $f == *.db ]] || continue
   for suffix in -wal -shm -journal; do
    q="$f$suffix"
    [[ -f $q ]] || continue
    grep -Fqx -e "$q" < <(printf '%s\n' "${targets[@]}") && continue
    paths+=("$q");extra+=("$q")
   done
  done
 fi
 printf '  Restore %s files to original paths. Back up %s current files first.\n  Type RESTORE > ' "$i" "${#paths[@]}"
 read -r answer; [[ $answer == RESTORE ]] || exit 0
 running && die 'Close Codex first.'
 snapshot
 running && die 'Close Codex first.'
 for q in "${extra[@]}"; do command rm -- "$q" || die 'Sidecar removal failed.'; done
 for ((i=0;i<${#targets[@]};i++)); do
  f=${targets[i]}
  allowed "$f" "$reset" && mkdir -p "${f%/*}" || die 'Unsafe destination.'
  if [[ -e $f ]]; then command rm -- "$f" || die 'Replacement failed.';fi
  cp -p "$dir/$i.bin" "$f" && [[ $(digest "$f") == "${checks[i]}" ]] || die "Restore incomplete: $f"
 done
 printf '  Restored and verified %s files.\n' "$i"
}
if [[ $mode == paths ]]; then
 for p in "$base" "${CODEX_SQLITE_HOME:-$base}" "$base/log" "$web" "$logs" "$tmp" "$vault"; do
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
 custom_state && die 'Reset requires default Codex home, SQLite and log paths.'
 if [[ $mode != dry-run ]]; then running && die 'Close the Codex app and CLI before reset.'; fi
 printf '%s  FULL LOCAL RESET | all ages, including CLI and desktop data\n%s' "$y" "$z"
 printf '  Removes CLI and desktop chats, archives, databases, auth.json,\n  browser state, CLI and desktop logs and Codex clipboard PNGs.\n'
 echo '  Always keeps config.toml.'
 printf '  Keeps projects, worktrees, skills, plugins and personal outputs.\n'
 reset_file(){
  local path=$1 details bytes mt ino dev uid links ct
  [[ -f $path && ! -L $path && -O $path ]] || return
  allowed "$path" 1 || return
  details=$(meta "$path") || die "Could not read $path"
  read -r bytes mt ino dev uid links ct <<< "$details"
  ((links==1 && uid==EUID)) || return
  paths[count]=$path; stamps[count]=$details
  ((count++)); ((eligible+=bytes))
 }
 for root in "$base" "$web" "$logs" "$tmp";do printf '  %q\n' "$root";done
 for p in "$base"/* "$base"/.codex-global-state* "$base/log/codex-tui.log" "$tmp"/codex-clipboard-*.png; do reset_file "$p"; done
 for root in "${groups[@]}" "$web" "$logs";do
  [[ $root == /* ]] || root="$base/$root"
  [[ -d $root ]] && physical "$root" || continue
  while IFS= read -r -d '' p; do reset_file "$p";done < <(find "$root" -name .git -prune -o -type f -print0)
 done
 printf '  %s files / %s\n' "$count" "$(size "$eligible")"
 if [[ $mode == dry-run ]]; then
  for ((i=0;i<count;i++)); do printf '  [DRY RUN %d/%d] Would remove %q\n' "$((i+1))" "$count" "${paths[i]}"; done
  echo '  Simulation complete. Actual change 0 B. No backup created.'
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
 printf '  Backups contain private data and use local disk space.\n  Back up every file before removal? [Y/n] (Q cancels) > '
 read -r answer || exit 0
 case $answer in
  Y|y|yes|YES|'') backup=1; action='Back up and remove';;
  n|N|no|NO) backup=0; action='Permanently remove without backup';;
  *) echo '  Cancelled.'; exit 0;;
 esac
 word=DELETE; ((reset)) && word=RESET
 printf '  %s %s files? Type %s > ' "$action" "$count" "$word"
 read -r answer
 [[ $answer == "$word" ]] || { echo '  Cancelled.'; exit 0; }
 running && die 'Close Codex first.'
 ((backup)) && snapshot
fi
running && die 'Codex is running. Cancelled.'
removed=0; bytes=0
for ((i=0;i<count;i++)); do
 p=${paths[i]}
 allowed "$p" "$reset" && [[ -f $p && -O $p ]] || continue
 details=$(meta "$p") || continue
 [[ $details == "${stamps[i]}" ]] || continue
 if ((!reset)) && [[ ${p##*/} =~ ^[a-f0-9]{16}_[01]$ ]] && paired "$p"; then continue; fi
 if command rm -f -- "$p"; then ((removed++)); ((bytes+=${details%% *})); fi
done
printf '  Removed %s files / %s. Skipped %s.\n' "$removed" "$(size "$bytes")" "$((count-removed))"
((removed == count)) || exit 2
exit 0
)
codex_cleaner "$@"
