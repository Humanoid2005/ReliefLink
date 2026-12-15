#!/usr/bin/env bash
set -euo pipefail
umask 077

state_dir="${1:?pass the Jenkins state directory}"
profile="${MINIKUBE_PROFILE:?set the live Minikube profile}"
pid_file="$state_dir/client-port-forward.pid"
log_file="$state_dir/client-port-forward.log"
expected_command="kubectl --context $profile -n relieflink port-forward --address=127.0.0.1 svc/client 8088:8080"

if [[ -f "$pid_file" ]]; then
  read -r old_pid < "$pid_file"
  if [[ "$old_pid" =~ ^[1-9][0-9]*$ ]] &&
      [[ "$(ps -p "$old_pid" -o command=)" == "$expected_command" ]]; then
    kill "$old_pid"
    for attempt in {1..10}; do
      if ! kill -0 "$old_pid" 2>/dev/null; then
        break
      fi
      sleep 1
    done
  fi
  rm -f "$pid_file"
fi

if lsof -nP -iTCP:8088 -sTCP:LISTEN; then
  echo "Port 8088 is already in use. Stop the existing listener and retry." >&2
  exit 1
fi

# Give the forward its own Jenkins cookie so it can serve the app after the build exits.
JENKINS_NODE_COOKIE=relieflink-client-forward nohup kubectl --context "$profile" -n relieflink \
  port-forward --address=127.0.0.1 svc/client 8088:8080 </dev/null >"$log_file" 2>&1 &
forward_pid=$!
trap 'kill "$forward_pid" 2>/dev/null || true' EXIT

for attempt in {1..30}; do
  kill -0 "$forward_pid" 2>/dev/null || break
  if [[ "$(curl -fsS --max-time 2 http://127.0.0.1:8088/healthz 2>/dev/null)" == "ok" ]]; then
    printf '%s\n' "$forward_pid" > "$pid_file"
    trap - EXIT
    echo "ReliefLink is ready at http://localhost:8088"
    exit 0
  fi
  sleep 1
done

cat "$log_file" >&2
echo "ReliefLink did not become reachable on port 8088." >&2
exit 1
