set -e
cd "$(dirname "$0")/.."
script="$PWD/codex-cleaner.sh"
mkdir -p .fixtures
python3 tests/check-unix.py
python3 tests/wal-unix.py
HOME=$(mktemp -d "$PWD/.fixtures/test unix.XXXXXXXX")
export HOME
export TMPDIR="$HOME/Temp" CODEX_HOME="$HOME/.codex" XDG_STATE_HOME="$HOME/.local/state" XDG_CONFIG_HOME="$HOME/.config"
mkdir -p "$HOME/tour db"
python3 -c 'import sqlite3,sys; sqlite3.connect(sys.argv[1]).execute("CREATE TABLE thread_items(id TEXT)")' "$HOME/tour db/thread_history_77.sqlite"
tour=$(CODEX_SQLITE_HOME="$HOME/tour db" bash "$script" inside --plain)
[[ $tour == *'How does Codex store your data?'*'receipt.png'*'https://example.com/menu'*'So where did it all go?'*"$CODEX_HOME/sessions/"*"$TMPDIR/codex-clipboard-"*"$HOME/tour db"*'thread_history_77.sqlite'*'thread_items'*'outputs/comparison.txt'* ]]
[[ $tour != *'@TEMP@'* && $tour != *'state_5.sqlite'* ]]
for mock_platform in "$(uname -s)"; do
 if [[ $mock_platform == Linux ]]; then root="$XDG_CONFIG_HOME/Codex"; logs="$XDG_STATE_HOME/codex/logs"; else root="$HOME/Library/Application Support/Codex"; logs="$HOME/Library/Logs/com.openai.codex";fi
 cache="$root/web/Codex/Default/Code Cache/js"
 mkdir -p "$cache" "$logs" "$TMPDIR" "$CODEX_HOME/sessions" "$CODEX_HOME/worktrees"
 a="$cache/a1b2c3d4a1b2c3d4_0"; b="$logs/codex-desktop-abc.log"
 c="$TMPDIR/codex-clipboard-11111111-2222-3333-4444-555555555555.png"
 mkdir -p "$CODEX_HOME/sessions/2026/01/02"
 chat="$CODEX_HOME/sessions/2026/01/02/rollout-2026-01-02T00-00-00-11111111-2222-3333-4444-555555555555.jsonl"; project="$CODEX_HOME/worktrees/project"
 fresh="$cache/1111111111111111_0"
 linked="$TMPDIR/codex-clipboard-55555555-2222-3333-4444-555555555555.png"
 pair="$cache/1111111111111111_1"
 mkdir -p "$root/Cache/Cache_Data"
 web="$root/Cache/Cache_Data/cccccccccccccccc_0"
 for f in "$a" "$b" "$c" "$chat" "$project" "$fresh" "$linked" "$pair" "$web";do echo abc > "$f";done
 echo "$linked" > "$chat"
 touch -t 202001011200 "$linked" "$pair" "$web"
 touch -t 202001011200 "$a" "$b" "$c" "$chat" "$project"
 bash "$script" list --top --plain
 bash -c "$(cat "$script")" codex-cleaner scan --plain | grep '3 files'
 bash "$script" list --no-web --no-logs --plain | grep 'a1b2c3d4a1b2c3d4_0'
 bash "$script" scan --no-web --no-logs --no-code | grep 'eligible    0 files'
 bash "$script" dry-run | grep 'Preview complete. No files changed'
 # Compare file sets independently of directory enumeration order.
 fallback=$(sed '/^scan_files(){/,/^}/s/if ! command -v python3 .*; then/if true; then/' "$script")
 ln -s "$a" "$cache/eeeeeeeeeeeeeeee_0"
 ln "$a" "$cache/ffffffffffffffff_0"
 printf 'data' > "$cache/"$'odd\nname_0'
 fast=$(bash "$script" dry-run --plain | sed -n 's/^.*] Remove //p' | sort)
 slow=$(bash -c "$fallback" cleaner dry-run --plain | sed -n 's/^.*] Remove //p' | sort)
 [[ -n $fast && $fast == "$slow" && $fast != *a1b2c3d4a1b2c3d4_0* && $fast != *eeeeeeeeeeeeeeee_0* ]]
 rm "$cache/eeeeeeeeeeeeeeee_0" "$cache/ffffffffffffffff_0" "$cache/"$'odd\nname_0'
 # An interrupted scanner must not report a complete preview.
 partial=$(bash -c "python3(){ return 1; }; $(cat "$script")" cleaner dry-run --plain)
 [[ $partial == *'Partial estimate. Could not read all of'* ]]
 CODEX_SQLITE_HOME="$HOME/custom" bash "$script" dry-run | grep 'Partial estimate'
 bash "$script" check --interactive | grep 'in scanned folders'
 bash "$script" paths | grep -F 'codex-clipboard-<UUID>.png'
 # Bypass only the terminal check so CI can supply the menu choices.
 menu=$(sed '/^if .*mode == menu .*mode=scan/d' "$script")
 result=$(bash -c "$menu" cleaner menu --plain <<< 'q')
 [[ $result == *'Pasted images (Temp)'*'ESTIMATED SPACE FREED'*'MCP settings'*'Preview only'*'[1] Review full reset'*'[2] Restore backup'* ]]
 [[ $result != *'REVIEW CHANGES'* && $result != *'[3]'* && $result != *'] Remove '* ]]
 result=$(bash -c "$menu" cleaner menu --plain <<< $'3\n\nr\nq')
 [[ $result == *'FULL RESET PREVIEW'*'FULL RESET PREVIEW'* && $result != *'Toggle'* && $result != *'REVIEW CHANGES'* ]]
 result=$(bash -c "$menu" cleaner menu --plain <<< $'1\nq\nq')
 [[ $result == *'Preview only'*'REVIEW CHANGES'*'Cancelled'* ]]
 result=$(bash -c "$menu" cleaner menu --plain <<< $'1\nn\n\nq')
 [[ $result == *'cannot be undone'*'Cancelled'* ]]
 result=$(bash -c "ps(){ echo codex; }; $menu" cleaner menu --plain <<< $'1\nq')
 [[ $result == *'Preview only'*'still be open'* && $result != *'REVIEW CHANGES'* ]]
 [[ -f $chat && ! -e $HOME/.codex-cleaner-backups ]]
 bash "$script" check
 echo unrecognized > "$CODEX_HOME/unknown.sqlite"
 for mode in reset check; do
  if bash "$script" "$mode" </dev/null; then exit 13; fi
 done
 mv "$CODEX_HOME/unknown.sqlite" "$HOME/bad.sqlite"
 [[ -f $a && -f $chat && ! -d $HOME/.codex-cleaner-backups ]]
 bash "$script" clean --clipboard <<< cancel | grep Cancelled
 [[ -f $a && -f $b && -f $c ]]
 if bash "$script" auto --clipboard 2>/dev/null;then exit 12;fi
 bash "$script" auto --no-web
 [[ -f $web ]]
 [[ ! -e $a && ! -e $b && -f $c && -f $chat && -f $project && -f $fresh ]]
 bash "$script" clean --clipboard <<< $'y\nDELETE' | grep Removed
 [[ -f $linked && -f $pair && ! -e $web ]]
 [[ ! -e $c && -f $chat && -f $project && -f $fresh ]]
 bash "$script" restore <<< $'1\nRESTORE'
 [[ -f $c && -f $web ]]
 cfg="$CODEX_HOME/config.toml"; db="$CODEX_HOME/history.jsonl"
 auth="$CODEX_HOME/auth.json"
 echo test-login > "$auth"
 protected=(auth.json.lock auth.lock cap_sid installation_id auth.json.bak)
 for name in "${protected[@]}";do echo "protected-$name" > "$CODEX_HOME/$name";done
 check_login_files(){
  for name in "${protected[@]}";do [[ $(cat "$CODEX_HOME/$name") == "protected-$name" ]] || exit 16;done
 }
 old="$HOME/Documents/Codex/2026-01-02/new-chat"
 mkdir -p "$old/work/repo/.git" "$old/outputs"
 echo output > "$old/outputs/final.pdf"
 modules="$old/work/node_modules/example package"
 clean="$old/outputs/node_modules"
 mkdir -p "$modules" "$clean/pkg/lib"
 echo first > "$clean/pkg/lib/one.js"
 echo second > "$clean/pkg/two.js"
 for ((i=1;i<=120;i++)); do echo "module $i" > "$modules/$i.js"; done
 echo protected-nested > "$modules/auth.json"
 ln -s "$old/work/repo/app.js" "$modules/link"
 echo work > "$old/work/a"
 echo keep > "$old/work/repo/app.js"
 mkdir -p "$CODEX_HOME/skills/mine" "$HOME/Documents/Codex/my-project"
 echo saved > "$cfg"; echo saved > "$db"
 echo keep > "$CODEX_HOME/skills/mine/SKILL.md"
 echo keep > "$HOME/Documents/Codex/my-project/main.py"
 task="$CODEX_HOME/automations/check/automation.toml"
 mkdir -p "${task%/*}"
 printf '%s\n' 'name = "Check access"' 'target_thread_id = "11111111-2222-3333-4444-555555555555"' 'prompt = "secret"' > "$task"
 bash "$script" reset <<< $'q' | grep Cancelled
 [[ -f $task && -f $chat ]]
 sleep 1
 result=$(bash "$script" reset <<< $'D\ny\nRESET' 2>&1)
 [[ $(grep -c '\[Removed ' <<< "$result") -le 3 ]]
 [[ ! -e $clean && -d $old/outputs ]]
 [[ -L $modules/link && $(cat "$modules/auth.json") == protected-nested ]]
 for ((i=1;i<=120;i++)); do [[ ! -e $modules/$i.js ]]; done
 [[ ! -e $auth ]]
 check_login_files
 if grep -Eq 'auth\.json|auth\.lock|cap_sid|installation_id' "$HOME"/.codex-cleaner-backups/*/manifest || grep -Eq 'test-login|protected-' "$HOME"/.codex-cleaner-backups/*/*.bin;then exit 15;fi
 [[ ! -e $task && ! -e $chat && ! -e $db && -f $cfg && -f $project && -f $CODEX_HOME/skills/mine/SKILL.md && -f $HOME/Documents/Codex/my-project/main.py ]]
 [[ $(cat "$cfg") == saved ]]
 echo newconfig > "$cfg"
 [[ ! -e $old/work/a && ! -e $old/outputs/final.pdf && -e $old/work/repo/app.js ]]
 echo changed > "$db"
 echo new-login > "$auth"
 bash "$script" restore <<< $'2\nV\nRESTORE' | grep -F '[Replace]'
 [[ $(cat "$auth") == new-login ]]
 check_login_files
 [[ $(cat "$cfg") == newconfig && $(cat "$db") == saved && -f $chat && -e $old/work/a && -e $old/outputs/final.pdf ]]
 for ((i=1;i<=120;i++)); do [[ $(cat "$modules/$i.js") == "module $i" ]]; done
 [[ $(cat "$clean/pkg/lib/one.js") == first && $(cat "$clean/pkg/two.js") == second ]]
 [[ -f $task ]]
 echo '{"id":"11111111-2222-3333-4444-555555555555","thread_name":"My chat"}' > "$CODEX_HOME/session_index.jsonl"
 echo '{"id":"other","thread_name":"Other"}' >> "$CODEX_HOME/session_index.jsonl"
 bash "$script" reset <<< $'K\nN\nRESET'
 [[ -f $task && -f $chat && $(wc -l < "$CODEX_HOME/session_index.jsonl") -eq 1 ]]
 [[ ! -e $auth ]]
 check_login_files
 [[ ! -e $old/work/a && -e $old/work/repo/app.js ]]
 echo "PASS: $mock_platform fixtures"
done
