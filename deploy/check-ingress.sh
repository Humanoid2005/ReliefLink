#!/usr/bin/env bash
# Checks that ReliefLink, Grafana and Prometheus answer through the Ingress of the Minikube
# cluster MINIKUBE_PROFILE on their host names (http://relieflink.local, http://grafana.…,
# http://prometheus.…), and says which /etc/hosts line this machine's browser still needs.
set -euo pipefail

profile="${MINIKUBE_PROFILE:?set the Minikube profile}"
app_host="${APP_HOST:-relieflink.local}"
hosts=("$app_host" "grafana.$app_host" "prometheus.$app_host")
ip="$(minikube -p "$profile" ip)"

# Asks the Ingress directly (--resolve), so the check does not depend on /etc/hosts.
check() {
  local host="$1" path="$2" attempt
  for attempt in {1..30}; do
    if curl -fsS --max-time 3 --resolve "$host:80:$ip" "http://$host$path" >/dev/null 2>&1; then
      echo "http://$host answers"
      return
    fi
    sleep 2
  done
  echo "http://$host$path did not answer through the Ingress at $ip" >&2
  return 1
}

check "$app_host" /healthz
check "grafana.$app_host" /api/health
check "prometheus.$app_host" /-/ready

missing=()
for host in "${hosts[@]}"; do
  [[ "$(getent hosts "$host" | awk '{print $1}')" == "$ip" ]] || missing+=("$host")
done
if (( ${#missing[@]} )); then
  echo
  echo "This machine does not resolve ${missing[*]} to $ip yet. Point them there once, replacing"
  echo "any older relieflink.local line in /etc/hosts:"
  echo "  echo '$ip ${hosts[*]}' | sudo tee -a /etc/hosts"
fi
