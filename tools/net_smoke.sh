#!/usr/bin/env bash
# Two-process co-op smoke test on localhost: a host and one client drive, shoot and sync for ~20 s.
# Usage: tools/net_smoke.sh [seconds]
set -u
cd "$(dirname "$0")/.."
secs="${1:-20}"
log_dir="$(mktemp -d)"

godot --headless --path . --script res://tools/net_smoke.gd -- --host --name=Host --seconds="$((secs + 8))" >"$log_dir/host.log" 2>&1 &
host_pid=$!
sleep 4
godot --headless --path . --script res://tools/net_smoke.gd -- --join=127.0.0.1 --name=Client --seconds="$secs" >"$log_dir/client.log" 2>&1
client_rc=$?
wait "$host_pid"
host_rc=$?

rc=0
for role in host client; do
	log="$log_dir/$role.log"
	grep -E "NET_SMOKE" "$log" | sed "s/^/[$role] /"
	if grep -qE "SCRIPT ERROR:|ERROR:" "$log"; then
		grep -E "SCRIPT ERROR:|ERROR:" "$log" | sed "s/^/[$role] /" >&2
		rc=1
	fi
done
if [ "$client_rc" -ne 0 ] || [ "$host_rc" -ne 0 ]; then
	rc=1
fi
echo "logs: $log_dir"
exit "$rc"
