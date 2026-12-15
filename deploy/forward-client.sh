#!/usr/bin/env bash
set -euo pipefail
umask 077

state_dir="${1:?pass the Jenkins state directory}"
profile="${MINIKUBE_PROFILE:?set the live Minikube profile}"
forward_service() {
  local namespace="$1" service="$2" local_port="$3" service_port="$4" health_path="$5"
  local listener forward_pid attempt
  local log_file="$state_dir/$service-port-forward.log"
  local health_url="http://127.0.0.1:$local_port$health_path"
  local args=(--context "$profile" -n "$namespace" port-forward --address=127.0.0.1
    "svc/$service" "$local_port:$service_port")

  if listener=$(lsof -nP -t -iTCP:"$local_port" -sTCP:LISTEN); then
    if [[ ! "$listener" =~ ^[1-9][0-9]*$ ]] ||
        [[ "$(ps -p "$listener" -o command=)" != "kubectl ${args[*]}" ]]; then
      echo "Cannot forward $service: port $local_port already has another listener." >&2
      return 1
    fi
    if curl -fsS --max-time 2 "$health_url" >/dev/null 2>&1; then
      echo "Reusing $service at http://localhost:$local_port"
      return
    fi
    kill "$listener"
    for attempt in {1..10}; do
      if ! lsof -nP -t -iTCP:"$local_port" -sTCP:LISTEN >/dev/null; then
        break
      fi
      sleep 1
    done
  fi

  # Keep the local listener alive after Jenkins finishes.
  JENKINS_NODE_COOKIE=relieflink-port-forward nohup kubectl "${args[@]}" \
    </dev/null >"$log_file" 2>&1 &
  forward_pid=$!

  for attempt in {1..30}; do
    kill -0 "$forward_pid" 2>/dev/null || break
    if [[ "$(lsof -nP -t -iTCP:"$local_port" -sTCP:LISTEN || true)" == "$forward_pid" ]] &&
        curl -fsS --max-time 2 "$health_url" >/dev/null 2>&1; then
      echo "$service is ready at http://localhost:$local_port"
      return
    fi
    sleep 1
  done

  kill "$forward_pid" 2>/dev/null || true
  cat "$log_file" >&2
  echo "$service did not become reachable on port $local_port." >&2
  return 1
}

forward_service relieflink client 8088 8080 /healthz
forward_service monitoring grafana 3000 3000 /api/health
forward_service monitoring prometheus 9090 9090 /-/ready
