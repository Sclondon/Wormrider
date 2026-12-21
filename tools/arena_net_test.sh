#!/bin/bash
# The online arena, tested with two copies of the game on a local server, and a third with no server.
#   tools/arena_net_test.sh <path to scareathon-v3/server> [out dir] [--game]
# Needs node, and `npm ci` done in that server folder. Prints each copy's checks. --game runs the real main.tscn
# instead of the stand-in Main (tests/net/stub_main.gd).
GODOT="${GODOT:-C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe}"
SERVER_DIR="${1:?path to scareathon-v3/server}"
OUT="${2:-${TMPDIR:-/tmp}/wormrider-net-test}"
GAME="$3"
PORT=3117
cd "$(dirname "$0")/.."
mkdir -p "$OUT"
node tools/dev_relay.mjs "$SERVER_DIR" $PORT > "$OUT/relay.log" 2>&1 &
RELAY=$!
sleep 2
run() {
	local role=$1
	shift
	timeout 40 "$GODOT" --headless --path . --audio-driver Dummy --max-fps 60 -s res://tests/arena_net_test.gd -- --role=$role "$@" $GAME > "$OUT/$role.log" 2>&1
}
run a --server=http://127.0.0.1:$PORT &
A=$!
sleep 2.5
run b --server=http://127.0.0.1:$PORT &
B=$!
run c --server=http://127.0.0.1:9 &
C=$!
wait $A $B $C
kill $RELAY 2> /dev/null
for r in a b c; do grep -h "PASS\|FAIL\|SCRIPT ERROR\|ERROR:" "$OUT/$r.log" | awk '!seen[$0]++'; done
grep -v "Wormrider arena on" "$OUT/relay.log"
