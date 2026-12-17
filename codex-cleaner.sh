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
  bash codex-cleaner.sh [menu|scan|list|clean|auto] [--days 30] [--clipboard] [--top] [--plain]
  menu    Interactive dashboard (default in a terminal)
  scan    Storage report only
  list    All eligible paths, no changes
  clean   Show paths and ask for DELETE before permanent removal
  auto    Cache and desktop logs only, requires 30+ days
  --no-web     Skip browser cache
  --no-code    Skip compiled browser code cache
  --no-logs    Skip desktop logs
  --clipboard  Check old pasted PNGs for local references before manual review
  --top        Show five largest local sessions
  --plain      Disable color
EOF
}
mode=menu; web_on=1; code_on=1; logs_on=1; days=30; clip=0; top=0; plain=0
case $1 in menu|scan|list|clean|auto) mode=$1;shift;; esac
valid_days(){ [[ $1 =~ ^[1-9][0-9]{0,3}$ ]] && (( $1 <= 3650 )); }
while (( $# )); do
 case "$1" in
  help|-h|--help) help_text; exit;;
  --days) shift; valid_days "$1" || die 'Expected 1-3650 days'; days=$1;;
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
 box(){ if (( $1 )); then printf '[x]'; else printf '[ ]'; fi; }
 view=scan
 while :; do
  [[ $TERM == dumb ]] || printf '\033[2J\033[H'
  args=(--days "$days"); ((clip)) && args+=(--clipboard); ((top)) && args+=(--top); ((plain)) && args+=(--plain)
  ((web_on)) || args+=(--no-web)
  ((code_on)) || args+=(--no-code)
  ((logs_on)) || args+=(--no-logs)
  codex_cleaner "$view" "${args[@]}"
  view=scan
  unit=days; ((days == 1)) && unit=day
  printf '\n%s  [1] Refresh       [2] Largest local chats  [3] Files older than %s %s\n  [4] Review files  [5] Clean manually       [Q] Quit%s\n' "$b" "$days" "$unit" "$z"
  printf '%s  6 %s Pasted images    7 %s Browser cache\n' "$a" "$(box "$clip")" "$(box "$web_on")"
  printf '  8 %s Code cache       9 %s Desktop logs%s\n' "$(box "$code_on")" "$(box "$logs_on")" "$z"
  printf '%s  [A] Select all four     [D] Restore defaults (30 days)%s\n  Choose > ' "$b" "$z"
  read -r choice || break
  case $choice in
   q|Q|'') break;; 2) top=$((1-top));;
   3)
    printf '%s  Enter 10 to consider only files older than 10 days for cleanup.%s\n' "$a" "$z"
    printf '  Changing this filter does not delete anything.\n'
    while :; do
     printf '  Days (1-3650, Enter keeps %s) > ' "$days"
     read -r age || exit 0
     [[ -z $age ]] && break
     if valid_days "$age"; then days=$age; break; fi
     printf '%s  Enter a whole number from 1 to 3650.%s\n' "$y" "$z"
    done;;
   4) view=list;; 5) view=clean;; 6) clip=$((1-clip));;
   7) web_on=$((1-web_on));; 8) code_on=$((1-code_on));; 9) logs_on=$((1-logs_on));;
   a|A) clip=1; web_on=1; code_on=1; logs_on=1;;
   d|D) days=30; clip=0; web_on=1; code_on=1; logs_on=1;;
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
 Darwin) web="$HOME/Library/Application Support/Codex"; logs="$HOME/Library/Logs/Codex";;
 Linux) web="${XDG_CONFIG_HOME:-$HOME/.config}/Codex"; logs="${XDG_STATE_HOME:-$HOME/.local/state}/codex/logs";;
 *) die 'Use codex-cleaner.ps1 on Windows.';;
esac
[[ $mode != auto && $mode != clean || $EUID -ne 0 ]] || die 'Run cleanup as a regular user.'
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
if [[ $mode == clean ]]; then
 printf '  Permanently remove %s files? Type DELETE > ' "$count"
 read -r answer
 [[ $answer == DELETE ]] || { echo '  Cancelled.'; exit 0; }
fi
running && die 'Codex is running. Cancelled.'
removed=0; bytes=0
for ((i=0;i<count;i++)); do
 p=${paths[i]}
 physical "$p" && [[ -f $p && -O $p ]] || continue
 details=$(meta "$p") || continue
 [[ $details == "${stamps[i]}" ]] || continue
 if [[ ${p##*/} =~ ^[a-f0-9]{16}_[01]$ ]] && paired "$p"; then continue; fi
 if command rm -f -- "$p"; then ((removed++)); ((bytes+=${details%% *})); fi
done
printf '  Removed %s files / %s. Skipped %s.\n' "$removed" "$(size "$bytes")" "$((count-removed))"
((removed == count)) || exit 2
exit 0
)
codex_cleaner "$@"
