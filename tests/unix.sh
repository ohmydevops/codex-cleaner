set -e
cd "$(dirname "$0")/.."
script="$PWD/codex-cleaner.sh"
mkdir -p .fixtures
HOME=$(mktemp -d "$PWD/.fixtures/test unix.XXXXXXXX")
export HOME
export TMPDIR="$HOME/Temp" CODEX_HOME="$HOME/.codex" XDG_STATE_HOME="$HOME/.local/state" XDG_CONFIG_HOME="$HOME/.config"
for mock_platform in "$(uname -s)"; do
 if [[ $mock_platform == Linux ]]; then root="$XDG_CONFIG_HOME/Codex"; logs="$XDG_STATE_HOME/codex/logs"; else root="$HOME/Library/Application Support/Codex"; logs="$HOME/Library/Logs/com.openai.codex";fi
 cache="$root/web/Codex/Default/Code Cache/js"
 mkdir -p "$cache" "$logs" "$TMPDIR" "$CODEX_HOME/sessions" "$CODEX_HOME/worktrees"
 a="$cache/a1b2c3d4a1b2c3d4_0"; b="$logs/codex-desktop-abc.log"
 c="$TMPDIR/codex-clipboard-11111111-2222-3333-4444-555555555555.png"
 chat="$CODEX_HOME/sessions/abc.jsonl"; project="$CODEX_HOME/worktrees/project"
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
 bash "$script" dry-run | grep 'Actual change 0 B'
 for mode in auto clean reset restore check; do
  if bash "$script" "$mode" </dev/null; then exit 13; fi
 done
 [[ -f $a && -f $chat && ! -d $HOME/.codex-cleaner-backups ]]
 # Exercise the legacy routines on isolated fixtures only.
 sed '/^case \$mode in check|auto|reset|restore|clean)/d' "$script" > "$HOME/fixture.sh"
 script="$HOME/fixture.sh"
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
 cfg="$CODEX_HOME/config.toml"; db="$CODEX_HOME/state_5.sqlite"
 mkdir -p "$CODEX_HOME/skills/mine" "$HOME/Documents/Codex/my-project"
 echo saved > "$cfg"; echo saved > "$db"
 echo keep > "$CODEX_HOME/skills/mine/SKILL.md"
 echo keep > "$HOME/Documents/Codex/my-project/main.py"
 sleep 1
 bash "$script" reset <<< $'y\nRESET'
 [[ ! -e $chat && ! -e $db && -f $cfg && -f $project && -f $CODEX_HOME/skills/mine/SKILL.md && -f $HOME/Documents/Codex/my-project/main.py ]]
 [[ $(cat "$cfg") == saved ]]
 echo newconfig > "$cfg"
 echo changed > "$db"; echo changed > "$db-wal"
 bash "$script" restore <<< $'2\nRESTORE'
 [[ $(cat "$cfg") == newconfig && $(cat "$db") == saved && -f $chat && ! -e $db-wal ]]
 echo "PASS: $mock_platform fixtures"
done
