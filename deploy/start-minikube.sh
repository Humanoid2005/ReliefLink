#!/usr/bin/env bash
# Starts (or reuses) the Minikube cluster MINIKUBE_PROFILE with the ingress and metrics-server
# add-ons. MINIKUBE_STATIC_IP gives a new cluster a fixed IP, so one /etc/hosts line keeps
# relieflink.local pointing at its Ingress across rebuilds; the IP is only set when the cluster
# is created, so an existing cluster with another IP has to be deleted first.
set -euo pipefail
umask 077

profile="${MINIKUBE_PROFILE:-minikube}"
static_ip="${MINIKUBE_STATIC_IP:-}"

api_ready() {
  kubectl --context="$profile" --request-timeout=3s get --raw=/readyz >/dev/null 2>&1
}

start_args=(-p "$profile" --driver=docker --cpus=4 --memory=6g --embed-certs)
[[ -n $static_ip ]] && start_args+=(--static-ip="$static_ip")

if api_ready; then
  echo "Using the running Minikube profile $profile."
elif minikube start "${start_args[@]}"; then
  :
else
  start_status=$?
  echo "Minikube start exited with status $start_status. Checking whether the API recovers." >&2
  for attempt in {1..12}; do
    if api_ready; then
      break
    fi
    sleep 5
  done
  api_ready || exit "$start_status"
fi

if [[ -n $static_ip ]] && [[ "$(minikube -p "$profile" ip)" != "$static_ip" ]]; then
  echo "Minikube profile $profile has IP $(minikube -p "$profile" ip), not $static_ip." >&2
  echo "Delete it (minikube -p $profile delete) so it is recreated with the fixed IP." >&2
  exit 1
fi

kubectl config use-context "$profile"
minikube -p "$profile" addons enable ingress
minikube -p "$profile" addons enable metrics-server

kubectl --context="$profile" wait --for=condition=Ready node --all --timeout=180s
kubectl --context="$profile" -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=240s
kubectl --context="$profile" wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io --timeout=240s
