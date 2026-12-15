#!/usr/bin/env bash
set -euo pipefail
umask 077

profile="${MINIKUBE_PROFILE:-minikube}"

api_ready() {
  kubectl --context="$profile" --request-timeout=3s get --raw=/readyz >/dev/null 2>&1
}

if api_ready; then
  echo "Using the running Minikube profile $profile."
elif minikube start -p "$profile" --driver=docker --cpus=4 --memory=6g --embed-certs; then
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

kubectl config use-context "$profile"
minikube -p "$profile" addons enable ingress
minikube -p "$profile" addons enable metrics-server

kubectl --context="$profile" wait --for=condition=Ready node --all --timeout=180s
kubectl --context="$profile" -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=240s
kubectl --context="$profile" wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io --timeout=240s
