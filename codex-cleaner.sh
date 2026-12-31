#!/usr/bin/env bash
# Codex Cleaner | Bash 3.2+ | macOS & Linux
# A subshell per pass keeps the menu usable with bash -c and no script on disk.
codex_cleaner() (
set -o pipefail
export LC_ALL=C
die(){ printf '  %s\n' "$*" >&2; exit 1; }
read_choice(){
 local target=$1 line='  ------------------------------------------------------------------'
 shift
 printf '%s\n' "$line"
 printf "$@"
 read -r "$target" || exit 0
 printf '\n%s\n\n' "$line"
}
help_text(){
cat <<'EOF'
  CODEX CLEANER  /  macOS + Linux
  bash codex-cleaner.sh [menu|inside|scan|list|clean|auto|paths|reset|restore|dry-run|check] [--days 30] [--clipboard] [--top] [--plain]
  menu    Preview full reset and offer backup or restore
  inside  How does Codex store your data? A read-only tour
  scan    Storage report only
  list    All eligible paths, no changes
  clean   Show paths and ask for DELETE before permanent removal
  auto    Cache and desktop logs only, requires 30+ days
  paths        Show storage locations
  dry-run      Simulate local reset, no writes
  check        Diagnose storage on private copies of local databases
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
case $1 in menu|inside|scan|list|clean|auto|paths|reset|restore|dry-run|check) mode=$1;shift;; esac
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
# Match local schema names to the observed two-turn CLI example.
inside_databases(){
 local root=${CODEX_SQLITE_HOME:-$home_path} file found=0
 if command -v python3 >/dev/null && python3 -I - "$home_path" "$root" "${1:-schema}" "${2:-}" 2>/dev/null <<'PY'
import os, re, sqlite3, sys
from pathlib import Path
from contextlib import closing
home, root = map(Path, sys.argv[1:3])
config = home / "config.toml"
if not os.environ.get("CODEX_SQLITE_HOME") and not config.is_symlink():
    try:
        import tomllib
        with config.open("rb") as f:
            setting = tomllib.load(f).get("sqlite_home")
        if isinstance(setting, str) and setting:
            root = home / Path(setting).expanduser()
    except (ImportError, OSError, ValueError):
        pass
if len(sys.argv)>3 and sys.argv[3] in ("longest","details","all"):
    details=sys.argv[3]!="longest"
    full=sys.argv[3]=="all"
    import datetime, unicodedata
    def clean(value):
        return "".join(c if not unicodedata.category(c).startswith("C") else " " for c in str(value))
    files = {}
    for path in root.glob("*.sqlite"):
        match = re.fullmatch(r"(state|thread_history|logs|goals|queue|memories|turn_metadata)_([0-9]{1,8})\.sqlite", path.name)
        if match and int(match[2]) > files.get(match[1],(-1,None))[0]:
            files[match[1]] = (int(match[2]),path)
    def query(kind,sql,args=()):
        path = files[kind][1].absolute()
        if path.resolve()!=path or not path.is_file():
            raise OSError()
        wal,shm = Path(str(path)+"-wal"),Path(str(path)+"-shm")
        if wal.is_symlink() or shm.is_symlink() or (wal.exists() and not shm.is_file()):
            raise OSError()
        uri = path.as_uri()+"?mode=ro"+("" if wal.exists() else "&immutable=1")
        with closing(sqlite3.connect(uri,uri=True,timeout=1)) as db:
            db.execute("PRAGMA trusted_schema=OFF")
            return db.execute(sql,args).fetchall()
    errors = (OSError,ValueError,KeyError,sqlite3.Error)
    selected=sys.argv[4] if len(sys.argv)>4 else ""
    try:
        counts = dict(query("thread_history","SELECT thread_id AS id,count(*) AS n FROM thread_items WHERE item_type='userMessage' GROUP BY thread_id"))
        chats = query("state","SELECT id,updated_at,rollout_path,cwd FROM threads WHERE archived=0 AND coalesce(source,'') NOT LIKE '%subagent%'")
        rows = [r for r in chats if (not selected or r[0]==selected) and counts.get(r[0]) and re.fullmatch(r"[a-fA-F0-9-]{36}",r[0])]
    except errors:
        print("  Cannot compare chats. Check the state and history databases.")
        sys.exit()
    if not rows:
        print("  No indexed chat with user messages found.")
        sys.exit()
    chat,updated,path,cwd = min(rows,key=lambda r:(-counts[r[0]],-r[1],r[0]))
    divider="  "+"-"*66
    if not details: print(chat)
    print("  Your biggest chat  /  By messages you sent")
    if details:
        print("  Updated ", datetime.datetime.fromtimestamp(updated),"   Your messages ",counts[chat])
        print("  Chat ID ",chat)
        print("  Folder  ",clean(cwd))
    else:
        import json
        name=""
        try: name=clean(query("state","SELECT name FROM threads WHERE id=?",(chat,))[0][0] or "").strip()
        except errors+(IndexError,): pass
        idx=home/"session_index.jsonl"
        if not name and idx.is_file() and idx.resolve()==idx:
            try:
                with idx.open(encoding="utf-8") as f:
                    for line in f:
                        if chat not in line: continue
                        try: row=json.loads(line)
                        except ValueError: continue
                        if isinstance(row,dict) and row.get("id")==chat and row.get("thread_name"):
                            name=clean(row["thread_name"]).strip()
            except errors: pass
        print("  "+(name or "Untitled chat"))
        print("  Last updated ",datetime.datetime.fromtimestamp(updated))
        print(divider,"  Conversation",sep="\n")
        print("    %-23s %s"%("Messages you sent",counts[chat]))
        try:
            totals=dict(query("thread_history","SELECT item_type,count(*) FROM thread_items WHERE thread_id=? GROUP BY item_type",(chat,)))
            print("    %-23s %s"%("Messages from Codex",totals.get("agentMessage",0)))
            try: turns=query("thread_history","SELECT count(*) FROM thread_turns WHERE thread_id=?",(chat,))[0][0]
            except errors: turns="Unavailable"
            print("    %-23s %s"%("Turns",turns))
            print(divider,"  What Codex did",sep="\n")
            actions={"commandExecution":"Commands run","fileChange":"File change events","webSearch":"Web searches","imageGeneration":"Image generations","imageView":"Images viewed","mcpToolCall":"MCP tool calls","subAgentActivity":"Subagent events"}
            for k,label in actions.items():
                if totals.get(k): print("    %-23s %s"%(label,totals[k]))
            if not actions.keys() & totals.keys(): print("    No matching actions recorded.")
        except errors: print("    Activity unavailable.")
    print(divider,"  Chat file",sep="\n")
    if details: print("  "+clean(path))
    file = Path(path or "")
    try:
        if (home/"sessions").absolute() in file.parents and file.resolve()==file and file.is_file() and re.fullmatch(r"rollout-.*-"+chat+r"\.jsonl(\.zst)?",file.name):
            print("  Size  %.2f MB" % (file.stat().st_size/1000000))
        else:
            print("  File missing or not verified.")
    except OSError:
        print("  File unavailable.")
    if not details: sys.exit()
    print(divider,"  SQLite records for this chat","  "+clean(root),sep="\n")
    def count(kind,label,sql):
        if kind not in files: return
        print("  "+files[kind][1].name)
        try: n=query(kind,sql,(chat,))[0][0]
        except errors: n="Unavailable"
        print("    %-23s %s"%(label,n))
    count("state","Attachment records","SELECT count(*) AS n FROM thread_attachments WHERE thread_id=?")
    count("thread_history","Turns","SELECT count(*) AS n FROM thread_turns WHERE thread_id=?")
    labels={"userMessage":"Your messages","agentMessage":"Codex messages","commandExecution":"Commands","imageGeneration":"Image generations"}
    try:
        for kind,n in query("thread_history","SELECT item_type AS kind,count(*) AS n FROM thread_items WHERE thread_id=? GROUP BY item_type ORDER BY n DESC",(chat,)):
            print("    %-23s %s"%(labels.get(kind,clean(kind)),n))
    except errors:
        print("    History unavailable.")
    count("logs","Log entries","SELECT count(*) AS n FROM logs WHERE thread_id=?")
    print(divider,"  Images in chat history",sep="\n")
    try:
        media=[r[0] for r in query("thread_history","SELECT CASE WHEN j.type='object' AND json_extract(j.value,'$.type')='localImage' THEN json_extract(j.value,'$.path') ELSE '[embedded image]' END AS path FROM thread_items i,json_each(i.item_json,'$.content') j WHERE i.thread_id=? AND i.item_type='userMessage' AND j.type='object' AND (json_extract(j.value,'$.type')='localImage' OR (json_extract(j.value,'$.type')='image' AND json_extract(j.value,'$.url') LIKE 'data:image/%')) UNION ALL SELECT json_extract(item_json,'$.savedPath') FROM thread_items WHERE thread_id=? AND item_type='imageGeneration' AND json_extract(item_json,'$.savedPath') IS NOT NULL",(chat,chat))]
        paths=list(dict.fromkeys(p for p in media if p and p!="[embedded image]"))
        print("  Embedded ",media.count("[embedded image]"),"    File paths ",len(paths))
        if full:
            for p in paths: print("    "+clean(p))
    except errors:
        print("  Image details unavailable.")
    print(divider,"  Git workspace today",sep="\n")
    import subprocess
    def git(*args):
        env={k:v for k,v in os.environ.items() if not k.startswith("GIT_")}
        env.update(GIT_OPTIONAL_LOCKS="0",GIT_NO_LAZY_FETCH="1")
        return subprocess.check_output(["git","-c","core.fsmonitor=false",*args],cwd=cwd,env=env,stderr=subprocess.DEVNULL,timeout=10).decode(errors="replace").rstrip("\n")
    try:
        if not cwd or not Path(cwd).is_absolute() or Path(cwd).resolve()!=Path(cwd): raise ValueError()
        top=git("rev-parse","--show-toplevel")
        trees=[r[9:].split("\0")[0] for r in git("worktree","list","--porcelain","-z").split("\0\0") if r.startswith("worktree ")]
        if not trees: raise ValueError()
        print("  Main checkout ",clean(trees[0]))
        if trees[0]!=top: print("  Linked worktree ",clean(top))
        branch=git("rev-parse","--abbrev-ref","HEAD")
        print("  ",clean(branch) if branch!="HEAD" else "No branch",clean(git("rev-parse","--short","HEAD")))
        for other in trees:
            if other!=top and home/"worktrees" in Path(other).parents: print("  Same repo only ",clean(other))
    except (OSError,ValueError,subprocess.SubprocessError):
        print("  No Git checkout verified for this folder.")
    print(divider,"  Other links to this chat",sep="\n")
    for label,sql in {"Recorded file changes":"SELECT DISTINCT json_extract(j.value,'$.path') AS path FROM thread_items i,json_each(i.item_json,'$.changes') j WHERE i.thread_id=? AND i.item_type='fileChange'","Viewed images":"SELECT DISTINCT json_extract(item_json,'$.path') AS path FROM thread_items WHERE thread_id=? AND item_type='imageView'","Command folders":"SELECT DISTINCT json_extract(item_json,'$.cwd') AS path FROM thread_items WHERE thread_id=? AND item_type='commandExecution'","Related agents":"SELECT DISTINCT json_extract(item_json,'$.agentThreadId') AS path FROM thread_items WHERE thread_id=? AND item_type='subAgentActivity'"}.items():
        try:
            entries=[r[0] for r in query("thread_history",sql,(chat,)) if r[0]]
            print("    %-23s %s"%(label,len(entries)))
            if full:
                for p in entries: print("      "+clean(p))
        except errors: print("    "+label+" unavailable")
    if not full: sys.exit()
    targets=[home/d/chat for d in ("generated_images","plans","attachments")]
    targets.append(home/"thread-writer-locks"/(chat+".lock"))
    targets.extend((home/"visualizations").glob("????/??/??/"+chat))
    for target in targets:
        if target.exists() and target.resolve()==target: print("    "+clean(target))
    desktop=home/"sqlite"/"codex.db"
    if desktop.is_file(): files["desktop"]=(0,desktop)
    for kind,(_,dbpath) in files.items():
        try:
            for t,c in query(kind,"SELECT m.name,p.name FROM sqlite_master m JOIN pragma_table_info(m.name) p WHERE m.type='table' AND p.name IN ('thread_id','parent_thread_id','child_thread_id','target_thread_id','session_id','attached_thread_parent_id')"):
                if not re.fullmatch("[a-z_0-9]+",t) or t in ("logs","thread_turns","thread_items","thread_attachments"): continue
                n=query(kind,"SELECT count(*) FROM [%s] WHERE [%s]=?"%(t,c),(chat,))[0][0]
                if n: print("    %s / %s.%s  %d"%(dbpath.name,t,c,n))
        except errors:
            print("    Additional links unavailable in "+dbpath.name)
    out=Path(cwd or "")/"outputs"
    if out.parent.parent.parent==Path.home()/"Documents/Codex" and re.fullmatch(r"\d{4}-\d\d-\d\d",out.parent.parent.name) and out.resolve()==out and out.is_dir():
        print(divider,"  Workspace files  "+clean(out),sep="\n")
        for p in sorted(out.iterdir()):
            if not p.is_symlink() and p.is_file(): print("    "+clean(p.name))
    sys.exit()
notes = {
    "threads": "1 chat ID, title, dates and file path",
    "thread_attachments": "No separate row for receipt.png",
    "thread_turns": "2 requests with times and status",
    "thread_items": "2 questions and 2 replies",
}
print("  ", root, sep="")
found = False
for file in sorted(root.glob("*.sqlite")):
    if not re.fullmatch(r"(state|thread_history)_[0-9]+\.sqlite", file.name):
        continue
    if root.is_symlink() or file.is_symlink() or not file.is_file():
        continue
    found = True
    print("    +-- " + file.name)
    try:
        uri = file.absolute().as_uri() + "?mode=ro&immutable=1"
        with closing(sqlite3.connect(uri, uri=True)) as db:
            tables = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    except (OSError, sqlite3.Error):
        tables = set()
    if not tables.intersection(notes):
        print("      No matching tables visible.")
    for name, note in notes.items():
        if name in tables:
            print("        %-20s %s" % (name, note))
if not found:
    print("    No matching chat databases found here.")
PY
 then return;fi
 if [[ $1 == longest || $1 == details || $1 == all ]];then printf '  Chat inspection unavailable. Python 3 with SQLite is required.\n';return;fi
 printf '  %s\n' "$root"
 for file in "$root"/*.sqlite;do
  [[ -f $file && ! -L $file && ${file##*/} =~ ^(state|thread_history)_[0-9]+\.sqlite$ ]] || continue
  printf '    %s\n' "${file##*/}"
  found=1
 done
 if ((found));then printf '    Python 3 is needed to list tables.\n'
 else printf '    No matching chat databases found here.\n';fi
}

# fd 3 keeps keyboard input separate from the page template.
tour_delay(){
 local key
 if IFS= read -r -t 0 -u 3;then
  IFS= read -r -u 3 key || key=q
  animate=0
  pending=$key
  return
 fi
 sleep "$1"
}
inside_tour(){
 local platform home_path tmp_path page=1 paging=0 animate=0
 local row text tint i choice pending
 case $(uname -s) in
  Darwin) platform=macOS;;
  Linux) platform=Linux;;
  *) die 'Use codex-cleaner.ps1 inside on Windows.';;
 esac
 home_path=${CODEX_HOME:-$HOME/.codex}
 tmp_path=${TMPDIR:-/tmp}
 if [[ -t 0 && -t 1 ]];then paging=1; [[ -n $a ]] && animate=1;fi
 while ((page<=2));do
  if ((paging)) && [[ $TERM != dumb ]];then printf '\033[2J\033[H';fi
  if ((!paging && page>1));then printf '\n';fi
  printf '%s  %-47s %s%s\n' "$b" 'How does Codex store your data?' "$platform" "$z"
  local section=1
  pending=
  if ((paging)) && [[ -n $a ]];then animate=1;fi
  while IFS= read -r row;do
   if [[ $row == '===' ]];then ((section++));continue;fi
   ((section==page)) || continue
   case $row in
    -) printf '  ------------------------------------------------------------------\n';continue;;
    '#'* ) tint=$a;;
    '+'* ) tint=$b;;
    '!'* ) tint=$a;;
    '>'* ) tint=$g;;
    *) tint=;;
   esac
   text=${row:1}
   case $text in
    @SESSION@) text="${home_path%/}/sessions/$(date +%Y/%m/%d)/rollout-*.jsonl";;
    @TEMP@) text="${tmp_path%/}/codex-clipboard-*.png";;
    @OUTPUT@) text="${PWD%/}/outputs/comparison.txt";;
    @DATABASES@) inside_databases;continue;;
   esac
   printf '  %s' "$tint"
   if ((animate)) && [[ ${row:0:1} == [#\!\>] ]];then
    if [[ $row == '>CODEX'* ]];then tour_delay 0.32;fi
    for ((i=0;i<${#text};i+=3));do
     if ((!animate));then printf '%s' "${text:i}";break;fi
     printf '%s' "${text:i:3}"
     tour_delay 0.025
    done
   else
    printf '%s' "$text"
    if ((animate));then tour_delay 0.045;fi
   fi
   printf '%s\n' "$z"
  done 3<&0 <<'TOUR'
-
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
===
-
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
TOUR
  if ((paging));then
   if [[ -n $pending ]];then choice=$pending
   elif ((page==1));then
    read_choice choice '  [Enter] Where did it go?   [Q] Exit > '
   else
    read_choice choice '  [L] Chat overview   [P] Previous   [Enter] Finish   [Q] Exit > '
   fi
   case $choice in
    q|Q) return 0;;
    l|L)
     if ((page==2));then
      if [[ $TERM != dumb ]];then printf '\033[2J\033[H';fi
      local overview selected
      overview=$(inside_databases longest)
      selected=${overview%%$'\n'*}
      while :;do
       if [[ ! $selected =~ ^[a-fA-F0-9-]{36}$ ]];then
        printf '%s\n' "$overview"
        read_choice choice '  [Enter] Back   [Q] Exit > '
        break
       fi
       printf '%s\n' "${overview#*$'\n'}"
       read_choice choice '  [D] Full details   [Enter] Back   [Q] Exit > '
       [[ $choice == [dD] ]] || break
       if [[ $TERM != dumb ]];then printf '\033[2J\033[H';fi
       inside_databases details "$selected"
       read_choice choice '  [A] All paths   [Enter] Overview   [Q] Exit > '
       if [[ $choice == [aA] ]];then
        if [[ $TERM != dumb ]];then printf '\033[2J\033[H';fi
        inside_databases all "$selected"
        read_choice choice '  [Enter] Overview   [Q] Exit > '
       fi
       [[ $choice == [qQ] ]] && return 0
       if [[ $TERM != dumb ]];then printf '\033[2J\033[H';fi
      done
      [[ $choice == [qQ] ]] && return 0
     fi
     continue;;
    p|P) ((page>1)) && ((page--));continue;;
    '') ;;
    *) continue;;
   esac
  fi
  ((page++))
 done
 return 0
}
if [[ $mode == inside ]];then inside_tour;exit $?;fi

running(){
 local procs
 procs=$(ps -A -o comm=) || return 0
 [[ -n $procs ]] || return 0
 grep -Eiq '(^|/)(codex|codex-desktop|codex-app|codex-app-server?|codex helper.*|codex [(]aperitif[^)]*[)])$' <<< "$procs"
 [[ $? != 1 ]]
}
if [[ $mode == menu ]]; then
 args=(--interactive)
 ((plain)) && args+=(--plain)
 while :; do
  [[ $TERM == dumb ]] || printf '\033[2J\033[H'
  printf '%s  CODEX CLEANER                                   FULL RESET PREVIEW%s\n' "$a" "$z"
  if [[ -t 1 && $plain == 0 ]];then
   (while :; do for frame in '/' '-' '\' '|';do printf '\r  %s Checking storage...' "$frame"; sleep 0.1;done;done) &
   spin=$!
   status=$(codex_cleaner check --interactive 2>&1)
   kill "$spin" 2>/dev/null; wait "$spin" 2>/dev/null
   printf '\r                                \r'
  else status=$(codex_cleaner check --interactive --plain 2>&1);fi
  printf '%s\n' "$status"
  preview_ok=0
  if codex_cleaner dry-run "${args[@]}";then preview_ok=1;fi
  while :;do
   if ((preview_ok));then printf '\n%s  [1] Review full reset    [2] Restore backup%s\n' "$b" "$z"
   else printf '\n  [2] Restore backup\n';fi
   printf '  [I] How does Codex store your data?\n'
   read_choice choice '  [R] Refresh   [Q] Quit   > '
   case $choice in
    q|Q) exit 0;;
    r|R) break;;
    i|I) inside_tour;break;;
    1) ((preview_ok)) || continue; view=reset;;
    2) view=restore;;
    *) continue;;
   esac
   if running;then
    printf '%s  Codex may still be open. Close it and its CLI, then retry.%s\n' "$y" "$z"
    continue
   fi
   [[ $TERM == dumb ]] || printf '\033[2J\033[H'
   # Build a fresh plan for confirmation. Never reuse the preview.
   codex_cleaner "$view" "${args[@]}"
   read_choice choice '  [Enter] Back   [Q] Quit > '
   [[ $choice == q || $choice == Q ]] && exit 0
   break
  done
 done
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
# Stream NUL-delimited path/metadata pairs. An empty stamp uses the original
# per-file stat. Only a complete traversal emits the final SCAN_OK record.
scan_files(){
 local root=$1 kind=$2 p pattern
 if ! command -v python3 >/dev/null; then
  case $kind in
   reset) find "$root" -xdev -name .git -prune -o -type f -print0;;
   *) case $kind in
       cache) pattern='*_[01]';;
       logs) pattern='codex-desktop-*.log';;
       top) pattern='*.jsonl';;
      esac
      find "$root" -type f -name "$pattern" -print0;;
  esac | while IFS= read -r -d '' p; do printf '%s\0\0' "$p"; done
 else
  python3 -I - "$root" "$kind" <<'PY'
import os, signal, stat, sys

# The reader can disappear on Ctrl+C. Exit immediately instead of treating
# each failed write as a filesystem error and retrying in the next directory.
signal.signal(signal.SIGPIPE, signal.SIG_DFL)
signal.signal(signal.SIGINT, signal.SIG_DFL)
root, kind = sys.argv[1:]
device = os.lstat(root).st_dev
out = sys.stdout.buffer
pending = [root]
complete = True
while pending:
    directory = pending.pop()
    try:
        with os.scandir(directory) as entries:
            for entry in entries:
                name = entry.name
                if kind == "reset" and name == ".git":
                    continue
                try:
                    if entry.is_dir(follow_symlinks=False):
                        if kind != "reset" or entry.stat(follow_symlinks=False).st_dev == device:
                            pending.append(entry.path)
                        continue
                    if kind == "cache" and not name.endswith(("_0", "_1")):
                        continue
                    if kind == "logs" and not (name.startswith("codex-desktop-") and name.endswith(".log")):
                        continue
                    if kind == "top" and not name.endswith(".jsonl"):
                        continue
                    info = entry.stat(follow_symlinks=False)
                except OSError as error:
                    print(error, file=sys.stderr)
                    complete = False
                    continue
                if stat.S_ISREG(info.st_mode):
                    fields = (info.st_size, info.st_mtime_ns // 10**9, info.st_ino,
                              info.st_dev, info.st_uid, info.st_nlink, info.st_ctime_ns // 10**9)
                    out.write(os.fsencode(entry.path) + b"\0" + " ".join(map(str, fields)).encode() + b"\0")
    except OSError as error:
        print(error, file=sys.stderr)
        complete = False
sys.exit(0 if complete else 1)
PY
 fi && printf 'SCAN_OK\0\0'
}
vault="$HOME/.codex-cleaner-backups"
chats="$HOME/Documents/Codex"
groups=(sessions archived_sessions automations cache sqlite dictation-history)
chat_re='^[0-9]{4}-[0-9]{2}-[0-9]{2}/[^./[:space:]]+/(work|outputs)/.+'
session_re='^(sessions/[0-9]{4}/[0-9]{2}/[0-9]{2}|archived_sessions)/rollout-[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}-[0-9]{2}-[0-9]{2}-[a-f0-9-]{36}[.]jsonl([.]zst)?$'
script_path=$0
[[ $script_path == /* ]] || script_path="$PWD/$script_path"
launch_dir=$(pwd -P) || die 'Cannot verify working directory.'
script_dir=$(cd -P -- "${script_path%/*}" && pwd -P) || die 'Cannot verify script path.'
root_re='^([.]codex-global-state[.]json([.]bak)?|auth[.]json|models_cache[.]json|history[.]jsonl|session_index[.]jsonl([.]lock)?|transcription-history[.]jsonl|realtime-voice-continuity[.]json|version[.]json|([.]codex-global-state|[a-z_]+_[0-9]+)[.]sqlite)$'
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
# Also ignore protected records when reading backups from older versions.
protected_file(){
 local name=${1##*/} pattern='^(cap_sid|installation_id|[.]?(auth|credentials|oauth|tokens?|access_token|refresh_token|id_token|api_key)([.].+)?)$'
 local restore_case=0 result=1
 if ! shopt -q nocasematch;then shopt -s nocasematch;restore_case=1;fi
 if [[ $name =~ $pattern ]];then result=0;fi
 if ((restore_case));then shopt -u nocasematch;fi
 return "$result"
}
allowed(){
 local f=$1 scope=$2 parent rel
 [[ ${f##*/} != config.toml ]] || return 1
 if protected_file "$f" && [[ $scope != 1 || $f != "$base/auth.json" ]];then return 1;fi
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
  [[ $rel =~ ^automations/[^/]+/automation[.]toml$ || $rel =~ $root_re || $rel =~ $session_re || $rel =~ ^sqlite/codex(-dev)?[.]db$ || $rel == log/codex-tui.log ||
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
 local scope=$1 src=$2 phase=${3:-final} p
 [[ $EUID -ne 0 && -d $HOME && -O $HOME ]] && physical "$HOME" || die 'Cannot verify user home.'
 for p in "$web" "$logs";do
  physical "$p" && [[ ! -e $p || ( -d $p && -O $p ) ]] || die "Unsafe storage path: $p"
 done
 local audit=0 busy=0
 if [[ $mode == check && $interactive == 0 ]]; then audit=1; fi
 if running; then
  ((audit)) || die 'Preview is available. Close Codex or check process access before changes.'
  busy=1
  echo '  Codex may be open. Read-only diagnosis only. Changes blocked.' >&2
 fi
 ((scope)) || return 0
 ! custom_state && physical "$base" && [[ -d $base && -O $base ]] || die 'Cannot verify default Codex home.'
 physical "$chats" && physical "$base/automations" && physical "$base/sqlite" && physical "$base/config.toml" || die 'Linked chat, config or database directory.'
 local needs_db=0
 for p in "$base"/*.sqlite* "$base"/.*.sqlite* "$base"/*.db* "$base"/.*.db* "$base/sqlite";do
  if [[ -e $p || -L $p ]];then needs_db=1;fi
 done
 if [[ -n $src ]] && grep -Eq '[.](sqlite|db)$' "$src/manifest";then needs_db=1;fi
 if ((!needs_db)); then
  [[ $phase != commit || -z $db_plan ]] || die 'Database files disappeared.'
  return "$busy"
 fi
 command -v python3 >/dev/null || die 'Cannot verify databases without Python 3 and sqlite3.'
 python3 -I - "$base" "$src" "$audit" "$phase" "$db_plan" <<'PY' || die 'Storage not ready for changes.'
import hashlib, json, os, shutil, sqlite3, stat, sys, tempfile
from pathlib import Path
base, source = Path(sys.argv[1]), sys.argv[2]
# user_version and exact schema fingerprints. Keep older layouts alongside macOS variants.
profile = {
 '.codex-global-state.sqlite':[1,'6fc4902af8bbfded4face7659bff9e4e189d3ae8c0fa5ae608d5c12383cf7365'],
 'goals_1.sqlite':[0,'758b9c2afe51277993c8637035f4c1e016084d0b674eac3a94bdb231a56619a6',
    'ca710dd6660a784fdbdff946cd82a8d527b82494555c78aa7aa66471b7c3430e'],
 'logs_2.sqlite':[0,'b14713a82a9bd823d76ddc8d954a25243cf440cf729e6e02318babaaeaccec50',
    'e65670d09f5fafea13796169267347d128ce1f52c6a8c84929074adc7e850757'],
 'memories_1.sqlite':[0,'06dfc540f9afe74e7e9f7d465d96856e4c2c6f06f44cef390b1275a3aa114583',
    'cd3af4003175b68dadfc027d2c3d50e25b868d9936b1fb204bc3501d1ad4f484'],
 'queue_1.sqlite':[0,'ea94752cdafcba36bde567df1efe92049576ce073e74d5f71bf052ead0659947',
    '9b81d32189f3e18c08eeddb0b1498ad49cd4fd7fc36d7c3d1f81279a78246660'],
 'state_5.sqlite':[0,'7764f4a982fdbb5979d2b64a3962b8258093d9ef11114f1b552a6a3fb815d04f',
    '4100fc59647e8b722f5806e0e54450eb313daa91012885c69c02bd397fd092ba'],
 'thread_history_1.sqlite':[0,'dc42d74ac9c21dd9570d14683aad761967113bc18eccb771a604ee811a4dbd9c',
    'a916c56daa0f7282e20a10a77d7ee026b79d2b39b5e595a18e095e8ebe77375e'],
 'turn_metadata_1.sqlite':[4096,'8cf027890472354f9b9b95f08a5931be8c9cc936bb769b4a1b6a8bbb2bdfac72'],
 'sqlite/codex-dev.db':[34,'2e9f1605e1c3b05bcd9889117ec1d7cdc2e83044ae25f0a4b3e145e091de26c2'],
 'sqlite/codex.db':[34,'e98f793a14f2022ae5e7ab1aa3cdb88ec9d936fc56bdb04018485e375de47814','9fbd0885fce7017cf84d3c2fad3034105a2fefab1263dd8cf1be8590e2997270',
    '819cd14eae59f217cb5383d3b24b39ba3ae7d4d1dceb6769c03d663f02b03fbf']
}
audit = sys.argv[3] == "1"
phase, planned = sys.argv[4:6]
def stamp(file):
    info = file.lstat()
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or info.st_uid != os.getuid():
        raise ValueError("Unsafe database or sidecar")
    return info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns

def inspect(file, name, snapshot=False):
    stamp(file)
    if name not in profile:
        raise ValueError("Unknown database")
    # During inspection only private copies may rebuild a WAL index.
    flags = '?mode=rw' if snapshot else '?mode=ro&immutable=1'
    db = sqlite3.connect(file.as_uri() + flags, uri=True)
    try:
        db.execute("PRAGMA trusted_schema=OFF")
        if snapshot and Path(str(file)+'-wal').exists() and Path(str(file)+'-wal').stat().st_size > 32:
            # SQLite silently ignores some malformed WALs. Require a committed
            # frame on the private copy before trusting a nonempty log.
            busy, frames, applied = db.execute("PRAGMA wal_checkpoint(PASSIVE)").fetchone()
            if busy or frames <= 0 or applied != frames:
                raise ValueError("Cannot verify committed WAL frames")
        db.execute("PRAGMA query_only=ON")
        db.row_factory = sqlite3.Row
        rows = [dict(r) for r in db.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name")]
        digest = hashlib.sha256(json.dumps(rows,ensure_ascii=False,separators=(',',':')).encode()).hexdigest()
        expected = profile[name]
        if db.execute("PRAGMA quick_check").fetchone()[0] != "ok":
            raise ValueError("SQLite quick_check failed")
        if db.execute("PRAGMA user_version").fetchone()[0] != expected[0] or digest not in expected[1:]:
            raise ValueError("Unsupported schema (SQLite quick_check passed)")
        if audit:
            print("  Verified:", name, flush=True)
    finally:
        db.close()

def diagnose(file, name, wal):
    # A live snapshot is diagnostic only. Never use it to authorize changes.
    parts = [file] + ([wal] if wal else [])
    before = [stamp(part) for part in parts]
    with tempfile.TemporaryDirectory() as tmp:
        target = Path(tmp)/file.name
        for part, expected in zip(parts, before):
            with os.fdopen(os.open(part, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), 'rb') as src:
                info = os.fstat(src.fileno())
                if (info.st_dev, info.st_ino) != expected[:2]:
                    raise ValueError("File replaced during diagnosis")
                with (Path(tmp)/part.name).open('xb') as dst:
                    shutil.copyfileobj(src, dst)
        if before != [stamp(part) for part in parts]:
            raise ValueError("Database changed during diagnosis, retry after closing Codex")
        inspect(target, name, snapshot=True)

def unlocked(path):
    # SQLite readers hold a shared lock in this range, including WAL readers.
    import fcntl
    fd = os.open(path, os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK)
    try:
        fcntl.lockf(fd, fcntl.LOCK_EX | fcntl.LOCK_NB, 512, 0x40000000)
    except BlockingIOError:
        raise ValueError("Database busy. Close Codex and other database clients.")
    finally:
        os.close(fd)

def checkpoint_macos(path):
    # Apple SQLite persists the WAL and SHM by default. Use SQLite's own
    # final-close cleanup, never unlink or restore a sidecar ourselves.
    import ctypes as c, _sqlite3
    lib = c.CDLL(_sqlite3.__file__)
    def api(name, *args):
        fn = getattr(lib, 'sqlite3_' + name)
        fn.argtypes = args
        fn.restype = c.c_int
        return fn
    ptr, string, integer = c.c_void_p, c.c_char_p, c.c_int
    connect = api('open_v2', string, c.POINTER(ptr), integer, string)
    execute = api('exec', ptr, string, ptr, ptr, ptr)
    control = api('file_control', ptr, string, integer, ptr)
    flush = api('wal_checkpoint_v2', ptr, string, integer, ptr, ptr)
    close = api('close', ptr)
    db = ptr()
    def check(rc):
        if rc:
            raise ValueError("SQLite checkpoint failed (code %d). Close all database clients." % rc)
    try:
        # READWRITE | NOFOLLOW, without CREATE
        check(connect(os.fsencode(path), c.byref(db), 0x01000002, None))
        check(execute(db, b'PRAGMA trusted_schema=OFF; BEGIN EXCLUSIVE; COMMIT;', None, None, None))
        check(control(db, b'main', 10, c.byref(integer(0))))  # SQLITE_FCNTL_PERSIST_WAL
        check(flush(db, b'main', 3, None, None))  # SQLITE_CHECKPOINT_TRUNCATE
    finally:
        if db:
            check(close(db))

def checkpoint(path):
    if sys.platform == 'darwin':
        checkpoint_macos(path)
    else:
        from contextlib import closing
        with closing(sqlite3.connect(path.as_uri()+'?mode=rw', uri=True, timeout=0)) as db:
            db.execute('PRAGMA trusted_schema=OFF')
            db.execute('BEGIN EXCLUSIVE')
            db.commit()
            if db.execute('PRAGMA wal_checkpoint(TRUNCATE)').fetchone()[0]:
                raise ValueError("Database busy during checkpoint")
    if any(os.path.lexists(str(path)+suffix) for suffix in ('-wal','-shm','-journal')):
        raise ValueError("SQLite sidecars still in use")

def validate_pair(file, wal, shm):
    with file.open('rb') as src:
        header = src.read(20)
    if header[18:20] != b'\x02\x02':
        raise ValueError("Sidecar for a non-WAL database")
    if shm and shm.stat().st_size % 32768:
        raise ValueError("Invalid SHM size")
    if wal and wal.stat().st_size:
        with wal.open('rb') as src:
            data = src.read(32)
        page = int.from_bytes(header[16:18], 'big')
        page = 65536 if page == 1 else page
        if (len(data) != 32 or int.from_bytes(data[:4], 'big') not in (0x377f0682, 0x377f0683)
                or int.from_bytes(data[8:12], 'big') != page
                or (wal.stat().st_size - 32) % (page + 24)):
            raise ValueError("Invalid or truncated WAL")

files = {f.name:f for f in base.iterdir()
         if ('.sqlite' in f.name or '.db' in f.name) and f.name != '.sqlite-maintenance.lock'}
if (base/'sqlite').exists():
    files.update(('sqlite/'+f.name, f) for f in (base/'sqlite').iterdir())
blocked = False
sidecars = set()
for name, file in sorted(files.items()):
    if name in profile:
        continue
    parent, _, suffix = name.rpartition('-')
    if parent not in profile or suffix not in ('wal','shm','journal'):
        sys.exit("Unknown database: " + ascii(name))
    try:
        stamp(file)
    except (ValueError, OSError) as error:
        sys.exit(name + ": " + str(error))
    if parent not in files:
        sys.exit("Orphan SQLite sidecar: " + name)
    if suffix == 'journal':
        sys.exit("SQLite rollback journal present. Do not remove it: " + name)
    sidecars.add(parent)
if sidecars:
    print("  SQLite WAL/SHM files present for: " + ", ".join(sorted(sidecars)), file=sys.stderr)
    if phase == 'final':
        sys.exit("Database reopened during cleanup. Nothing further will be changed.")
    if phase != 'commit':
        print("  SQLite will checkpoint after confirmation. Do not delete sidecars manually.", file=sys.stderr)
try:
    initial = {name: stamp(f) for name, f in files.items()}
except (OSError, ValueError) as error:
    sys.exit(str(error))
token = hashlib.sha256(json.dumps(initial, sort_keys=True).encode()).hexdigest()
if phase == 'commit' and token != planned:
    sys.exit("Database files changed since review. Please retry.")
for name in sorted(files.keys() & profile.keys()):
    try:
        if not audit:
            unlocked(files[name])
        if name in sidecars:
            validate_pair(files[name], files.get(name+'-wal'), files.get(name+'-shm'))
        if audit or name in sidecars:
            diagnose(files[name], name, files.get(name+'-wal'))
        else:
            inspect(files[name], name)
    except (ValueError, OSError, sqlite3.Error) as error:
        print("  " + name + ": " + str(error), file=sys.stderr)
        blocked = True
if blocked:
    sys.exit(1)
if source:
    for i, line in enumerate((Path(source)/'manifest').read_text().splitlines()[1:]):
        path = line.split('\t',1)[1]
        if path.startswith(str(base)+'/') and path.endswith(('.db','.sqlite')):
            try:
                inspect(Path(source)/(str(i)+'.bin'),str(Path(path).relative_to(base)))
            except (ValueError, OSError, sqlite3.Error) as error:
                sys.exit("Invalid backup database: " + str(error))
if phase in ('plan','commit'):
    if any(stamp(files[name]) != original for name, original in initial.items()):
        sys.exit("Database changed during verification. Please retry.")
if phase == 'plan':
    print(token)
elif phase == 'commit':
    for name in sorted(sidecars):
        try:
            path = files[name]
            for suffix in ('', '-wal', '-shm', '-journal'):
                part = Path(str(path)+suffix)
                if (stamp(part) if os.path.lexists(part) else None) != initial.get(name+suffix):
                    raise ValueError("Files changed before checkpoint")
            unlocked(path)
            checkpoint(path)
            inspect(path, name)
            print(name)
        except (ImportError, AttributeError, ValueError, OSError, sqlite3.Error) as error:
            sys.exit(name + ": " + str(error))

PY
 return "$busy"
}
size(){ awk -v n="$1" 'BEGIN{split("B KB MB GB TB",u);i=1;while(n>=1000&&i<5){n/=1000;i++}printf "%.2f %s",n,u[i]}'; }
overview(){
 local folder kb free total=0
 for folder in "$base/sessions" "$base/archived_sessions" "$web" "$chats" "$logs" "$vault" "$base/sqlite" "$base"/*.sqlite* "$base"/.*.sqlite* "$tmp"/codex-clipboard-*.png;do
  [[ -e $folder ]] && physical "$folder" || continue
  [[ $folder != "$tmp/"* || -f $folder ]] || continue
  kb=$(du -skx "$folder" 2>/dev/null | awk 'NR==1{print $1}') && [[ $kb =~ ^[0-9]+$ ]] && ((total+=kb))
 done
 free=$(df -Pk "$HOME" | awk 'END{printf "%.2f GB free",$4*1024/1e9}') || free='Free space unknown'
 printf '  %-40s %25s\n' "$(size "$((total*1024))") in scanned folders" "$free"
}
if [[ $mode == check ]];then
 ((interactive)) && overview
 verify_storage 1 "" check || exit 1
 ((interactive)) || echo '  Storage verified.'
 exit 0
fi
db_plan=''
if [[ $mode == reset ]]; then
 db_plan=$(verify_storage 1 "" plan) || exit 1
elif [[ $mode == clean || $mode == auto ]]; then verify_storage 0; fi

# Refresh only the stamps of databases SQLite itself just checkpointed.
commit_databases(){
 local changed name j details
 changed=$(verify_storage 1 "$1" commit) || exit 1
 [[ -n $changed ]] || return 0
 while IFS= read -r name; do
  details=$(meta "$base/$name") || die 'Checkpointed database unavailable.'
  if [[ $mode == restore ]]; then
   for j in "${!targets[@]}"; do
    if [[ ${targets[j]} == "$base/$name" ]]; then current[j]=$details; fi
   done
  else
   for j in "${!paths[@]}"; do
    if [[ ${paths[j]} == "$base/$name" ]]; then stamps[j]=$details; fi
   done
  fi
 done <<< "$changed"
 verify_storage 1 "$1"
}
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
}
# Keep the same allowlist for both backends. Paths accepted by allowed()
# cannot contain tabs or newlines. Only a finished stream can seal a backup.
stream_plan(){
 local op=$1 i f
 for ((i=0;i<count;i++));do
  f=${paths[i]}
  if [[ $op == backup ]];then
   [[ $f == "$base/auth.json" ]] && continue
   protected_file "$f" && return 1
  elif [[ ${rewrite[i]} == 1 ]];then continue
  fi
  if ! allowed "$f" "$reset";then
   [[ $op == backup ]] && return 1
   continue
  fi
  printf '%s\t%s\n' "${stamps[i]}" "$f" || return 1
 done
 printf 'END\n'
}
# One interpreter per pass, including large dependency trees. Never recursively
# remove directories. Recheck live parents because the producer can run ahead.
batch_files(){
 stream_plan "$1" | python3 -I - "$1" "$2" "$3" "$reset" "$HOME" 3<&0 <<'PY'
import os, re, shutil, stat, sys
op, dest, total, reset, home = sys.argv[1:]
home = os.fsencode(home)
backup = op == 'backup'
done = size = 0

def verify(path, stamp):
    check_parents(os.path.dirname(path))
    return check_file(os.lstat(path), stamp)

def check_file(s, stamp):
    current = (s.st_size, s.st_mtime_ns // 10**9, s.st_ino, s.st_dev,
               s.st_uid, s.st_nlink, s.st_ctime_ns // 10**9)
    if (not stat.S_ISREG(s.st_mode) or s.st_uid != os.geteuid()
            or s.st_nlink != 1 or current != stamp):
        raise OSError('Source changed')
    return s.st_size

def check_parents(parent):
    check_repo = True
    while parent != b'/':
        if not stat.S_ISDIR(os.lstat(parent).st_mode):
            raise OSError('Linked or missing parent')
        if parent == home:
            check_repo = False
        if check_repo:
            if (any(os.path.lexists(parent + name) for name in (b'/.git', b'/.hg', b'/.svn'))
                    or (os.path.isfile(parent+b'/HEAD') and os.path.isdir(parent+b'/objects')
                        and os.path.isdir(parent+b'/refs'))):
                raise OSError('Repository detected')
        parent = os.path.dirname(parent)

# scandir emits siblings together. Pin one directory for the batch and
# unlink only reviewed names relative to that descriptor.
chat_prefix = home + b'/Documents/Codex/'
folders = {}
current_dir = handle = None

def remove_chat_file(path, stamp):
    global current_dir, handle
    parent, name = os.path.split(path)
    if parent != current_dir:
        if handle is not None:
            os.close(handle)
            current_dir = handle = None
        check_parents(parent)
        handle = os.open(parent, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        current_dir = parent
    length = check_file(os.stat(name, dir_fd=handle, follow_symlinks=False), stamp)
    os.unlink(name, dir_fd=handle)
    if parent not in folders:
        # Leave the date, chat and work/outputs roots in place.
        parts = parent[len(chat_prefix):].split(b'/')
        if len(parts) > 3 and parts[2] in (b'work', b'outputs'):
            folders[parent] = os.fstat(handle)
            for depth in range(len(parts)-1, 3, -1):
                folder = chat_prefix + b'/'.join(parts[:depth])
                if folder in folders:
                    break
                try:
                    folders[folder] = os.lstat(folder)
                except OSError:
                    break
    return length

def finish_folders():
    if handle is not None:
        os.close(handle)
    for folder in sorted(folders, key=len, reverse=True):
        try:
            check_parents(folder)
            before = folders[folder]
            if before.st_uid == os.geteuid() and os.path.samestat(before, os.lstat(folder)):
                os.rmdir(folder)  # Fails closed on protected, skipped or new entries.
        except OSError:
            pass

with os.fdopen(3, 'rb') as records:
    if backup:
        manifest = open(os.path.join(dest, 'pending'), 'ab')
    for line in records:
        if line == b'END\n':
            break
        fields, path = line[:-1].split(b'\t')
        stamp = tuple(map(int, fields.split()))
        try:
            if backup:
                length = verify(path, stamp)
                target = os.path.join(dest, str(done)+'.bin')
                shutil.copy2(path, target)
                if os.lstat(target).st_size != verify(path, stamp):
                    raise OSError('Backup size changed')
                manifest.write(b'%d\t%s\n' % (length, path))
            elif reset == '1' and path.startswith(chat_prefix):
                length = remove_chat_file(path, stamp)
            else:
                length = verify(path, stamp)
                if reset == '0' and re.fullmatch(b'[a-f0-9]{16}_[01]', os.path.basename(path)):
                    peer = b'1' if path.endswith(b'0') else b'0'
                    if any(os.path.lexists(path[:-1]+x) for x in (peer, b's')):
                        continue
                os.unlink(path)
        except OSError as error:
            if backup:
                sys.exit('Backup failed: %s. No files removed.' % error)
            continue
        size += length
        done += 1
        if done == 1 or done % 500 == 0 or done == int(total):
            print('  [%s %d/%s]' % ('Backup' if backup else 'Removed', done, total),
                  file=sys.stderr, flush=True)
    else:
        sys.exit('Incomplete file plan.')
    if backup:
        manifest.close()
        if done != int(total):
            sys.exit('Incomplete backup.')
    else:
        finish_folders()
        print(done, size)
PY
}
snapshot(){
 local dir i f before copy details total=0 dest=$HOME
 ((${#backup_paths[@]})) || return 0
 physical "$vault" || die 'Invalid backup path.'
 for ((i=0;i<count;i++));do
  [[ ${paths[i]} == "$base/auth.json" ]] || ((total+=${stamps[i]%% *}))
 done
 [[ -d $vault ]] && dest=$vault
 check_space "$dest" "$total" "${#backup_paths[@]}"
 umask 077
 mkdir -p "$vault" && [[ -O $vault ]] && chmod 700 "$vault" || die 'Backup directory unavailable.'
 dir=$(mktemp -d "$vault/$(date +%Y%m%d-%H%M%S)-XXXXXXXX") || die 'Cannot start backup.'
 printf '  Copying and checking sizes of %s files in %s\n' "${#backup_paths[@]}" "$dir"
 printf 'v2 %s\n' "$reset" > "$dir/pending" || die 'Cannot write backup.'
 if command -v python3 >/dev/null;then
  batch_files backup "$dir" "${#backup_paths[@]}" || die 'Backup incomplete. No files removed.'
 else
  i=0
  for f in "${backup_paths[@]}"; do
   allowed "$f" "$reset" && [[ -f $f && -O $f ]] || die "Unsafe source: $f"
   copy="$dir/$i.bin"
   before=$(meta "$f") || die 'Source unavailable.'
   cp -p "$f" "$copy" || die 'Copy failed. No files removed.'
   details=$(meta "$copy") && [[ ${details%% *} == "${before%% *}" && $(meta "$f") == "$before" ]] || die 'Backup size or source changed.'
   printf '%s\t%s\n' "${details%% *}" "$f" >> "$dir/pending" || die 'Manifest failed.'
   ((i++))
   printf '  [Backup %s/%s] %q\n' "$i" "${#backup_paths[@]}" "$f"
  done
 fi
 mv "$dir/pending" "$dir/manifest" || die 'Could not commit backup.'
 printf '  Backup saved: %s\n' "$dir"
}
restore_snapshot(){
 local sources=() slot=0 src legacy=0
 local sets=() targets=() checks=() current=() dir f hash i=0 pick stage
 local parent details dev j volumes=() folders=() sizes=() counts=()
 physical "$vault" && [[ -d $vault && -O $vault ]] || die 'No backup directory.'
 for dir in "$vault"/*; do
  [[ ${dir##*/} =~ ^[0-9]{8}-[0-9]{6}-[a-zA-Z0-9]{8}$ && -f $dir/manifest ]] && physical "$dir/manifest" || continue
  sets+=("$dir"); printf '  [%s] %s\n' "${#sets[@]}" "${dir##*/}"
 done
 ((${#sets[@]})) || die 'No complete backups.'
 read_choice pick '  Backup number (Enter cancels) > '
 [[ $pick =~ ^[1-9][0-9]{0,5}$ ]] && ((pick<=${#sets[@]})) || exit 0
 dir=${sets[pick-1]}
 paths=()
 {
  read -r reset
  if [[ $reset == "v2 "* ]];then reset=${reset#v2 }
  else
   legacy=1
   physical "$dir/manifest.sha256" && [[ -s $dir/manifest.sha256 && $(digest "$dir/manifest") == "$(cat "$dir/manifest.sha256")" ]] || die 'Incomplete or damaged backup.'
  fi
  [[ $reset == 0 || $reset == 1 ]] || die 'Invalid backup.'
  while IFS=$'\t' read -r hash f; do
   src="$dir/$slot.bin"; ((slot++))
   if protected_file "$f";then continue;fi
   allowed "$f" "$reset" && [[ -f $src ]] && physical "$src" || die "Invalid backup path: $f"
   if ((legacy));then
    [[ $hash =~ ^[0-9a-f]{64}$ && $(digest "$src") == "$hash" ]] || die "Damaged backup: $f"
   fi
   sources[i]=$src
   parent=${f%/*}
   while [[ -n $parent && ! -d $parent ]];do parent=${parent%/*};done
   [[ -n $parent ]] && details=$(meta "$parent") || die 'Cannot locate target volume.'
   read -r _ _ _ dev _ <<< "$details"
   for ((j=0;j<${#volumes[@]};j++));do [[ ${volumes[j]} == "$dev" ]] && break;done
   volumes[j]=$dev;folders[j]=$parent
   details=$(meta "$src") || die 'Cannot measure restore files.'
   ((legacy)) || [[ ${details%% *} == "$hash" ]] || die "Wrong backup size: $f"
   ((sizes[j]+=${details%% *},counts[j]++))
   if [[ -e $f ]]; then
    [[ -f $f && -O $f ]] || die "Unsafe destination: $f"
    paths+=("$f")
    current[i]=$(meta "$f") || die "Cannot verify $f"
   fi
   targets+=("$f");checks+=("$details");((i++))
  done
 } < "$dir/manifest"
 ((i)) || { echo '  No files to restore.';exit 0; }
 db_plan=$(verify_storage "$reset" "$dir" plan) || exit 1
 printf '  Checked %s files / %q\n' "$i" "$dir"
 printf '  RESTORE will overwrite %s existing files without a backup.\n' "${#paths[@]}"
 echo '  Other files stay in place. If interrupted, restore can be partial.'
 read_choice answer '  Type RESTORE to continue or V to view destination paths > '
 if [[ $answer == v || $answer == V ]];then
  for ((j=0;j<${#targets[@]};j++));do
   if [[ -n ${current[j]} ]];then printf '  [Replace] %q\n' "${targets[j]}"
   else printf '  [Create] %q\n' "${targets[j]}";fi
  done
  read_choice answer '  Type RESTORE > '
 fi
 [[ $answer == RESTORE ]] || exit 0
 for ((j=0;j<${#volumes[@]};j++));do
  check_space "${folders[j]}" "${sizes[j]}" "${counts[j]}"
 done
 if ((reset)); then commit_databases "$dir"; else verify_storage 0 "$dir"; fi
 running && die 'Close Codex first.'
 trap 'if [[ -n $stage && -f $stage && ! -L $stage ]];then command rm -f -- "$stage";fi' EXIT
 for ((i=0;i<${#targets[@]};i++)); do
  f=${targets[i]}
  allowed "$f" "$reset" && mkdir -p "${f%/*}" || die 'Unsafe destination.'
  stage=$(mktemp "${f%/*}/.codex-restore.XXXXXXXX") || die 'Could not stage restore.'
  physical "${sources[i]}" && [[ $(meta "${sources[i]}") == "${checks[i]}" ]] || die 'Backup changed.'
  cp -p "${sources[i]}" "$stage" && details=$(meta "$stage") && [[ ${details%% *} == "${checks[i]%% *}" && $(meta "${sources[i]}") == "${checks[i]}" ]] || die "Staging failed: $f"
  allowed "$f" "$reset" || die 'Destination changed.'
  if [[ -n ${current[i]} ]];then
   [[ -f $f && $(meta "$f") == "${current[i]}" ]] && mv -f "$stage" "$f" || die "Changed destination: $f"
  else
   [[ ! -e $f ]] && mv -n "$stage" "$f" && [[ ! -e $stage ]] || die "New destination: $f"
  fi
  stage=''
  printf '  [Restored %s/%s] %q\n' "$((i+1))" "${#targets[@]}" "$f"
 done
 trap - EXIT
 printf '  Restored %s files.\n' "$i"
}
if [[ $mode == paths ]]; then
 for p in "$base" "${CODEX_SQLITE_HOME:-$base}" "$base/log" "$web" "$logs" "$tmp" "$chats" "$vault"; do
  status='missing or linked'; [[ -d $p ]] && physical "$p" && status=found
  [[ $p == "$tmp" ]] && p="$tmp/codex-clipboard-<UUID>.png"
  printf '  [%s] %s\n' "$status" "$p"
 done
 printf '  CLI and desktop may share Codex home. Only Codex clipboard images in Temp are in scope.\n'
 custom_state && printf '  Custom storage settings detected. Check config.toml.\n'
 exit 0
fi
if [[ $mode == restore ]]; then
 running && die 'Close Codex first.'
 restore_snapshot
 exit 0
fi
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
# Only inspect task metadata after verify_storage has accepted the local databases.
task_plan(){
 python3 -I - "$base" <<'PY'
import json, os, random, re, shutil, sqlite3, sys, tempfile, unicodedata
from pathlib import Path
from contextlib import closing, contextmanager
base = Path(sys.argv[1])
@contextmanager
def task_db(file):
    # Include committed WAL frames in automation decisions without opening
    # the original databases with write access before confirmation.
    with tempfile.TemporaryDirectory() as tmp:
        target = Path(tmp)/file.name
        for part in (file, Path(str(file)+'-wal')):
            if part.exists():
                shutil.copyfile(part, Path(tmp)/part.name, follow_symlinks=False)
                if (Path(tmp)/part.name).is_symlink():
                    sys.exit("Linked task database")
        with closing(sqlite3.connect(target.as_uri()+'?mode=rw', uri=True)) as db:
            db.execute('PRAGMA trusted_schema=OFF')
            db.execute('PRAGMA query_only=ON')
            yield db
tasks, linked, titles, folders = {}, set(), {}, {}
def add(key, name, target):
    if not key:
        sys.exit("Missing automation ID")
    tasks[key] = (name or key, target)
    if target:
        if not re.fullmatch('[a-fA-F0-9-]{36}', target):
            sys.exit("Unsupported chat ID")
        linked.add(target)
def safe(s):
    return ''.join(c if unicodedata.category(c) not in ('Cc','Cf') else ' ' for c in s)
root = base/'automations'
if root.exists():
    for folder in root.iterdir():
        if folder.is_symlink():
            sys.exit("Linked automation directory")
        f = folder/'automation.toml'
        if f.is_symlink():
            sys.exit("Linked task file")
        if not f.exists():
            continue
        if not f.is_file() or f.stat().st_nlink != 1 or f.stat().st_uid != os.getuid():
            sys.exit("Unsafe task definition")
        text = f.read_text(encoding="utf-8-sig")
        if sys.version_info >= (3,11):
            import tomllib
            data = tomllib.loads(text)
        else:
            data = {}
            for line in text.splitlines():
                m = re.match(r"""^\s*(id|name|target_thread_id)\s*=\s*(["'])(.*?)\2\s*(?:#.*)?$""",line)
                if m:
                    data[m[1]] = m[3]
        add(data.get('id',folder.name),data.get('name'),data.get('target_thread_id'))
for file in (base/'sqlite/codex.db',base/'sqlite/codex-dev.db'):
    if file.exists():
        with task_db(file) as db:
            for row in db.execute('SELECT id,name,target_thread_id FROM automations'):
                add(*row)
if not tasks:
    sys.exit(0)
idx = base/'session_index.jsonl'
if linked and idx.is_file() and not idx.is_symlink():
    with idx.open(encoding='utf-8-sig') as lines:
        for line in lines:
            if line.strip():
                row = json.loads(line)
                if row.get('id') in linked:
                    titles[row['id']] = row.get('thread_name')
state = base/'state_5.sqlite'
if linked and state.exists():
    with task_db(state) as db:
        for key,name,cwd in db.execute('SELECT id,name,cwd FROM threads'):
            if key in linked:
                titles[key] = name or titles.get(key)
                if cwd and safe(cwd)==cwd:
                    folders[key] = cwd.rstrip('/')
print('  Local automations:',len(tasks),file=sys.stderr)
for name,target in random.sample(list(tasks.values()), min(3,len(tasks))):
    print('    -',safe(name),file=sys.stderr)
    if target:
        print('      Chat:',safe(titles.get(target) or 'ID '+target[:8]),file=sys.stderr)
print('tasks')
for key in linked:
    print('id '+key)
    if key in folders:
        print('cwd '+folders[key])
PY
}
# Stage selective replacements. Other chats, run history and queued work are reset.
keep_chat_state(){
 python3 -I - "$1" "${linked_ids[@]}" <<'PY'
import json, os, shutil, sqlite3, sys, tempfile
from pathlib import Path
from contextlib import closing
src, ids = Path(sys.argv[1]), sys.argv[2:]
before = src.lstat()
if src.is_symlink() or before.st_nlink!=1 or before.st_uid!=os.getuid():
    sys.exit("Unsafe chat state")
fd, name = tempfile.mkstemp(dir=src.parent)
os.close(fd)
tmp = Path(name)
try:
    if src.name == 'session_index.jsonl':
        with src.open(encoding='utf-8-sig') as lines, tmp.open('w',encoding='utf8') as out:
            for line in lines:
                if line.strip() and json.loads(line).get('id') in ids:
                    out.write(line)
    else:
        shutil.copyfile(src,tmp)
        with closing(sqlite3.connect(tmp)) as db:
            db.execute("PRAGMA locking_mode=EXCLUSIVE")
            db.execute("PRAGMA trusted_schema=OFF")
            mode = db.execute("PRAGMA journal_mode").fetchone()[0]
            if mode not in ('wal','delete'):
                sys.exit("Unsupported journal mode")
            db.execute('PRAGMA journal_mode=delete')
            db.execute('PRAGMA foreign_keys=ON')
            db.execute('BEGIN IMMEDIATE')
            db.execute('PRAGMA defer_foreign_keys=ON')
            db.execute('CREATE TEMP TABLE kept(id TEXT PRIMARY KEY)')
            db.executemany('INSERT INTO kept VALUES(?)',[(i,) for i in ids])
            keep = {'_sqlx_migrations','codex_schema_migrations','projects','project_roots','automations',
                    'local_app_server_feature_enablement','thread_sections','remote_control_enrollments'}
            filters = {t:'thread_id IN (SELECT id FROM kept)' for t in
                       ('thread_dynamic_tools','thread_attachments','thread_read_receipts','thread_turns','guardian_review_feedback',
                        'thread_items','thread_history_projection_state','thread_realtime_items','local_thread_catalog','thread_timeline_ledger')}
            filters.update(thread_spawn_edges='parent_thread_id IN (SELECT id FROM kept) AND child_thread_id IN (SELECT id FROM kept)',
                           threads='id IN (SELECT id FROM kept)',turns='rollout IN (SELECT id FROM kept)',
                           facts='turn IN (SELECT id FROM turns WHERE rollout IN (SELECT id FROM kept))')
            for (table,) in db.execute("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name").fetchall():
                if table in keep or table.startswith('sqlite_'):
                    continue
                db.execute('DELETE FROM "' + table.replace('"','""') + '" WHERE NOT coalesce(('+filters.get(table,'0')+'),0)')
            db.commit()
            db.execute('VACUUM')
            if db.execute('PRAGMA integrity_check').fetchone()!=('ok',) or db.execute('PRAGMA foreign_key_check').fetchone():
                sys.exit('Database check failed')
        # Set WAL only after the last read. macOS can leave a persistent
        # -shm beside the staged database if we query it after this switch.
        if mode == 'wal':
            with closing(sqlite3.connect(tmp)) as db:
                if db.execute('PRAGMA journal_mode=wal').fetchone()!=('wal',):
                    sys.exit('Could not restore WAL mode')
    after = src.lstat()
    if (before.st_ino,before.st_size,before.st_mtime_ns)!=(after.st_ino,after.st_size,after.st_mtime_ns):
        sys.exit("Chat state changed")
    os.replace(tmp,src)
finally:
    if tmp.exists():
        tmp.unlink()
PY
}
keep_tasks=0; linked_ids=(); linked_dirs=(); rewrite=()
if ((reset)); then
 skip_home=0
 if custom_state;then
  [[ $mode == dry-run ]] || die 'Reset requires default Codex home, SQLite and log paths.'
  skip_home=1; echo '  Partial estimate. Custom Codex storage excluded.'
 fi
 if [[ $mode != dry-run ]]; then running && die 'Close the Codex app and CLI before reset.'; fi
 if [[ $mode == reset ]];then printf '%s  FULL RESET   /   REVIEW CHANGES%s\n' "$a" "$z"
 elif ((!interactive));then printf '%s  FULL RESET   /   PREVIEW%s\n' "$a" "$z";fi
 if [[ $mode == reset && ( -d $base/automations || -f $base/sqlite/codex.db || -f $base/sqlite/codex-dev.db ) ]];then
  info=$(task_plan) || die 'Could not verify local automations.'
  if [[ -n $info ]];then
   echo '  [K] Keep all automations and linked chats   [D] Delete all'
   read_choice answer '  Automations [K/d]    [Q] Cancel > '
   case "$answer" in
    k|K|'') keep_tasks=1
     while IFS= read -r entry;do
      case $entry in
       'id '*) linked_ids+=("${entry#id }");;
       'cwd '*) linked_dirs+=("${entry#cwd }");;
      esac
     done <<< "$info"
     echo '  Keeping automations and linked chats. Clearing run history.';;
    d|D) echo '  Deleting automations, linked chats and run history.';;
    *) echo '  Cancelled.';exit 0;;
   esac
  fi
 fi
 labels=('Chats and archives' 'Chat work and outputs' 'Pasted images (Temp)' 'Cache and logs' 'Databases and app data')
 totals=(0 0 0 0 0)
 has_auth=0
 [[ -t 1 && $plain == 0 ]] && printf '  Scanning local files...'
 reset_file(){
  local path=$1 details=${2:-} bytes mt ino dev uid links ct
  [[ -f $path && ! -L $path && -O $path ]] || return
  allowed "$path" 1 || return
  if [[ -z $details ]] && ! details=$(meta "$path");then
   [[ $mode == dry-run ]] || die "Could not read $path"
   printf '  Skipped unreadable file: %q\n' "$path";return
  fi
  read -r bytes mt ino dev uid links ct <<< "$details"
  ((links==1 && uid==EUID)) || return
  if ((keep_tasks));then
   local id folder
   case "$path" in
    "$base/automations/"*) return;;
    "$base/sessions/"*|"$base/archived_sessions/"*)
     for id in "${linked_ids[@]}";do [[ $path == *-"$id".jsonl || $path == *-"$id".jsonl.zst ]] && return;done;;
    "$chats/"*)
     for folder in "${linked_dirs[@]}";do [[ $path == "$folder/"* ]] && return;done;;
    "$base/sqlite/codex.db"|"$base/sqlite/codex-dev.db") rewrite[count]=1;;
    "$base/state_5.sqlite"|"$base/thread_history_1.sqlite"|"$base/turn_metadata_1.sqlite"|"$base/session_index.jsonl")
     ((${#linked_ids[@]})) && rewrite[count]=1;;
   esac
  fi
  paths[count]=$path; stamps[count]=$details
  local category=4
  case "$path" in
   "$base/sessions/"*|"$base/archived_sessions/"*) category=0;;
   "$chats/"*) category=1;;
   "$tmp"/codex-clipboard-*.png) category=2;;
   "$web/"*|"$logs/"*|"$base/cache/"*|"$base/log/"*) category=3;;
   "$base/auth.json") has_auth=1;;
  esac
  ((totals[category]+=bytes))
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
  while IFS= read -r -d '' p && IFS= read -r -d '' stamp; do
   if [[ $p == SCAN_OK ]];then scanned=1;break;fi
   if [[ $root == "$base/sessions" || $root == "$base/archived_sessions" ]] && [[ $mode == reset ]] && ! allowed "$p" 1;then die 'Unrecognized session file.';fi
   reset_file "$p" "$stamp"
  done < <(scan_files "$root" reset)
  if ((!scanned));then
   [[ $mode == dry-run ]] || die "Incomplete scan: $root"
   printf '  Partial estimate. Could not read all of %q\n' "$root"
  fi
 done
 [[ -t 1 && $plain == 0 ]] && printf '\r                                        \r'
 line='  ------------------------------------------------------------------'
 printf '%s%s%s\n' "$d" "$line" "$z"
 printf '%s  %-37s%29s%s\n' "$b" 'WHAT RESET WOULD DELETE' "$count files   $(size "$eligible")" "$z"
 for n in "${totals[@]}";do ((n>max)) && max=$n;done
 for i in $(for ((j=0;j<${#labels[@]};j++));do echo "${totals[j]} $j";done | sort -rn | awk '{print $2}');do
  n=${totals[i]}; ((n)) || continue
  bar=''
  for ((j=0;j<16;j++));do if ((j*max<16*n));then bar=$bar$fill;else bar=$bar$empty;fi;done
  printf '  %-23s  %s%s%s  %23s\n' "${labels[i]}" "$a" "$bar" "$z" "$(size "$n")"
 done
 printf '%s%s%s\n%s  ESTIMATED SPACE FREED%s\n' "$d" "$line" "$z" "$a" "$z"
 printf '  %-42s%24s\n' 'With backup on this drive' 'About 0 B' 'Without backup' "Up to $(size "$eligible")"
 printf '%s%s%s\n' "$d" "$line" "$z"
 if ((keep_tasks));then
  printf '%s  Removes other local chats. Linked chat data stays.\n' "$y"
 else
  printf '%s  Removes local chats and project links from the sidebar.\n' "$y"
 fi
 printf '  Deletes past chat work and outputs in Documents/Codex.%s\n' "$z"
 ((has_auth)) && printf '%s  Deletes auth.json without backup. You may need to sign in again.%s\n' "$y" "$z"
 echo '  Keeps Git repos, config.toml, MCP settings, skills, plugins and cloud data.'
 if [[ $mode == dry-run ]];then
  if ((interactive));then
   printf '%s  Preview only. No files changed.%s\n' "$g" "$z"
  else
   for ((i=0;i<count;i++)); do
    printf '  [DRY RUN %d/%d] Remove %q\n' "$((i+1))" "$count" "${paths[i]}"
   done
   echo '  Preview complete. No files changed. No backup created.'
  fi
  exit 0
 fi
 echo '  Nothing changes until you type RESET.'
 ((count)) || { echo '  Nothing to reset.'; exit 0; }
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
  protected_file "$f" && continue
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
 local path=$1 details=${2:-} bytes mt ino dev uid links ct
 [[ -f $path && ! -L $path && -O $path ]] || return
 [[ -n $details ]] || details=$(meta "$path") || return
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
 scanned=0
 while IFS= read -r -d '' p && IFS= read -r -d '' stamp; do
  if [[ $p == SCAN_OK ]]; then scanned=1; break; fi
  rel=${p#"$web"/}
  idx=$webrow; [[ $rel == *"Code Cache/"* ]] && idx=$coderow
  [[ $rel =~ $cache_re ]] && candidate "$p" "$stamp"
 done < <(scan_files "$web" cache)
 ((scanned)) || ((skipped++))
fi
idx=$coderow
totals[otherrow]=$((totals[otherrow]-totals[webrow]-totals[coderow]))
((totals[otherrow]>=0)) || totals[otherrow]=0
row 'Desktop logs'; logrow=$idx; measure "$logs"
if [[ -d $logs ]] && physical "$logs"; then
 scanned=0
 while IFS= read -r -d '' p && IFS= read -r -d '' stamp; do
  if [[ $p == SCAN_OK ]]; then scanned=1; break; fi
  rel=${p#"$logs"/}
  [[ $rel =~ ^([0-9]{4}/[0-9]{2}/[0-9]{2}/)?codex-desktop-[a-zA-Z0-9-]+\.log$ ]] && candidate "$p" "$stamp"
 done < <(scan_files "$logs" logs)
 ((scanned)) || ((skipped++))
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
  while IFS= read -r -d '' p && IFS= read -r -d '' stamp; do
   [[ $p != SCAN_OK ]] || break
   details=$stamp; [[ -n $details ]] || details=$(meta "$p") || continue
   printf '%s %q\n' "${details%% *}" "$p"
  done < <(scan_files "$root" top)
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
running && die 'Close Codex first.'
if [[ $mode == clean || $mode == reset ]]; then
 backup_paths=()
 for f in "${paths[@]}";do [[ $f == "$base/auth.json" ]] || backup_paths+=("$f");done
 answer=n
 if ((${#backup_paths[@]}));then
  backup_info
  read_choice answer '  Back up %s files? [Y/n]    [Q] Cancel > ' "${#backup_paths[@]}"
 fi
 case $answer in
  Y|y|yes|YES|'') backup=1; action='Back up first, then delete';;
  n|N|no|NO) backup=0; action='Permanently delete';echo '  No backup. This removal cannot be undone.';;
  *) echo '  Cancelled.'; exit 0;;
 esac
 word=DELETE; ((reset)) && word=RESET
 ((backup && count>${#backup_paths[@]})) && echo '  Backup excludes auth.json.'
 if ((keep_tasks));then
  read_choice answer '  Reset with linked chats kept? Type %s > ' "$word"
 else
  read_choice answer '  %s %s files? Type %s > ' "$action" "$count" "$word"
 fi
 [[ $answer == "$word" ]] || { echo '  Cancelled.'; exit 0; }
 if ((reset)); then commit_databases; else verify_storage 0; fi
 if ((backup));then snapshot;fi
fi
verify_storage "$reset"
running && die 'Close Codex first.'
updated=0
for i in "${!rewrite[@]}";do
 p=${paths[i]}
 allowed "$p" 1 && [[ $(meta "$p") == "${stamps[i]}" ]] || die 'Chat state changed.'
 running && die 'Close Codex first.'
 keep_chat_state "$p" || die 'Could not retain automations and linked chats.'
 ((updated++))
done
((updated)) && printf '  Updated %s files to keep scheduled chats.\n' "$updated"
removed=0; bytes=0
if command -v python3 >/dev/null;then
 result=$(batch_files remove '' "$((count-updated))") || die 'Removal interrupted. Some files may already have been removed.'
 read -r removed bytes <<< "$result"
else
 # Without Python, try empty-only removal once per group of siblings.
 prune_chat_folder(){
  local folder=$1 rel
  ((reset)) && [[ $folder == "$chats/"* ]] || return 0
  while [[ $folder == "$chats/"* ]];do
   rel=${folder#"$chats"/}
   [[ $rel =~ $chat_re && -O $folder ]] && allowed "$folder/probe" 1 || break
   rmdir "$folder" 2>/dev/null || break
   folder=${folder%/*}
  done
 }
 last_folder=''
 for ((i=0;i<count;i++)); do
  [[ ${rewrite[i]} == 1 ]] && continue
  p=${paths[i]}
  allowed "$p" "$reset" && [[ -f $p && -O $p ]] || continue
  details=$(meta "$p") || continue
  [[ $details == "${stamps[i]}" ]] || continue
  if ((!reset)) && [[ ${p##*/} =~ ^[a-f0-9]{16}_[01]$ ]] && paired "$p"; then continue; fi
  if command rm -f -- "$p"; then
   ((removed++)); ((bytes+=${details%% *}))
   printf '  [Removed %d/%d] %q\n' "$removed" "$count" "$p"
   if [[ ${p%/*} != "$last_folder" ]];then
    prune_chat_folder "$last_folder"
    last_folder=${p%/*}
   fi
  fi
 done
 prune_chat_folder "$last_folder"
fi
printf '  Removed %s files / %s. Skipped %s.\n' "$removed" "$(size "$bytes")" "$((count-removed-updated))"
((removed+updated == count)) || exit 2
exit 0
)
codex_cleaner "$@"
