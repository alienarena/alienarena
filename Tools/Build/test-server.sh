#!/bin/bash
#
# Authored by Cheney - December 2026
#
# Starts a dedicated server, checks that it loads a map and answers a status
# request, then checks that it quits cleanly.
#
#   Tools/Build/test-server.sh [--game <folder>] <path to alienarena-ded> [map]
#
# --game tests a game folder, such as an unpacked release, instead of this one.
# The server is private, and runs in a temporary folder.

set -e

top=$(cd "$(dirname "$0")/../.." && pwd)
if [ "$1" = --game ]; then
	top=$(cd "$2" && pwd)
	shift 2
fi

server=$(readlink -f "$1")
map=${2:-dm-deathray}
port=${PORT:-27999}

if [ ! -f "$top/data1/maps/$map.bsp" ]; then
	echo "Map not found: $map" >&2
	exit 2
fi

work=$(mktemp -d)
pid=
cleanup() {
	if [ -n "$pid" ]; then
		kill "$pid" 2>/dev/null || true
	fi
	rm -rf "$work"
}
trap cleanup EXIT

fail() {
	echo "FAILED: $1" >&2
	echo "--- server output ---" >&2
	cat "$work/log" >&2 || true
	exit 1
}

ln -s "$top/data1" "$work/data1"
cp -r "$top/arena" "$work/arena"
mkdir "$work/home"
export HOME="$work/home" XDG_DATA_HOME="$work/home"
cd "$work"

# The server only runs in a terminal, so "script" provides one.
mkfifo input
script -q -e -f -c "$server +set sv_public 0 +set port $port +map $map" \
	/dev/null < input > log 2>&1 &
pid=$!
exec 4> input

ask_status() {
	exec 3<> "/dev/udp/127.0.0.1/$port"
	printf '\xff\xff\xff\xffstatus' >&3
	timeout 1 dd bs=8192 count=1 <&3 2>/dev/null | tr -d '\0' || true
	exec 3>&-
}

check_map() {
	ask_status 2>/dev/null | grep -a -q -F "\\mapname\\$map\\"
}

for try in $(seq 30); do
	kill -0 "$pid" 2>/dev/null || fail "the server stopped while starting"
	if check_map; then
		loaded=yes
		break
	fi
	sleep 1
done
[ "$loaded" = yes ] || fail "no answer showing the map $map after 30 tries"

# Let it run for a few seconds, then check it's still working.
sleep 5
check_map || fail "the server stopped answering"

echo quit >&4
for try in $(seq 10); do
	kill -0 "$pid" 2>/dev/null || break
	sleep 1
done
kill -0 "$pid" 2>/dev/null && fail "the server didn't quit"

status=0
wait "$pid" || status=$?
pid=
[ "$status" = 0 ] || fail "the server quit with code $status"

echo "Passed: the server loaded $map, answered status requests and quit cleanly."
