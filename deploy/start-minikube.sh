#!/usr/bin/env bash
set -euo pipefail
umask 077

profile="${MINIKUBE_PROFILE:-minikube}"

minikube start -p "$profile" --driver=docker --cpus=4 --memory=6g --embed-certs
minikube -p "$profile" addons enable ingress
minikube -p "$profile" addons enable metrics-server

kubectl --context="$profile" wait --for=condition=Ready node --all --timeout=180s
kubectl --context="$profile" -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=240s
kubectl --context="$profile" wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io --timeout=240s
