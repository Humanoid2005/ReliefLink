#!/usr/bin/env bash
# Builds, scans and pushes the seven ReliefLink images. Used by the Jenkins pipeline; runs the
# same way by hand.
#
#   deploy/images.sh build TAG [NAME...]  # builds humanoid2005/relieflink-<name>:TAG and :latest
#                                         # (all seven, or just the named ones)
#   deploy/images.sh names        # lists the image names (the pipeline builds one per branch)
#   deploy/images.sh scan TAG [NAME...]   # Trivy: fixable HIGH/CRITICAL vulnerabilities fail
#   deploy/images.sh push TAG [NAME...]   # pushes TAG and latest (run docker login first)
#   deploy/images.sh retag FROM TO NAME...  # copies pushed images FROM → TO on Docker Hub,
#                                           # without pulling or rebuilding them
#   deploy/images.sh changed [BASE_COMMIT [BASE_TAG]]
#                                 # prints the images that need building: those whose source
#                                 # folder changed since BASE_COMMIT, and (with BASE_TAG) those
#                                 # with no BASE_TAG image on Docker Hub to reuse; all seven
#                                 # without a usable BASE_COMMIT, or if this script changed
#   deploy/images.sh clean TAG    # removes this machine's copies of older tags
#
# REGISTRY overrides the Docker Hub account; VITE_GEOAPIFY_KEY is passed to the client build.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REGISTRY="${REGISTRY:-humanoid2005}"
TRIVY_IMAGE="aquasec/trivy:0.76.2"

# image name → source folder
declare -A IMAGES=(
  [coordinator]=storage-coordinator-service
  [storage-node]=storage-node
  [resource-service]=resource-service
  [request-service]=request-service
  [matching-service]=matching-service
  [notification-service]=notification-service
  [client]=client
)
ORDER=(coordinator storage-node resource-service request-service matching-service notification-service client)

repo() { echo "$REGISTRY/relieflink-$1"; }

check_names() {
  for name in "$@"; do
    [[ -n "${IMAGES[$name]:-}" ]] || { echo "unknown image: $name" >&2; exit 2; }
  done
}

build() {
  local tag="$1"; shift
  (( $# )) || set -- "${ORDER[@]}"
  check_names "$@"
  for name in "$@"; do
    printf '\n== build %s:%s\n' "$(repo "$name")" "$tag"
    local args=()
    [[ $name == client ]] && args=(--build-arg "VITE_GEOAPIFY_KEY=${VITE_GEOAPIFY_KEY:-}")
    docker build "${args[@]}" -t "$(repo "$name"):$tag" -t "$(repo "$name"):latest" "$ROOT/${IMAGES[$name]}"
  done
}

scan() {
  local tag="$1"; shift
  (( $# )) || set -- "${ORDER[@]}"
  check_names "$@"
  mkdir -p "$ROOT/secops/reports"
  local failed=()
  for name in "$@"; do
    printf '\n== trivy %s:%s\n' "$(repo "$name")" "$tag"
    # Unfixed vulnerabilities are listed but do not fail: there is no version to move to yet.
    # Accepted ones, each with a reason and an expiry date, are in secops/trivyignore.yaml.
    docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v trivy-cache:/root/.cache \
      -v "$ROOT/secops/trivyignore.yaml:/trivyignore.yaml:ro" \
      "$TRIVY_IMAGE" image --quiet --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 \
      --ignorefile /trivyignore.yaml \
      "$(repo "$name"):$tag" | tee "$ROOT/secops/reports/trivy-$name.txt" || failed+=("$name")
  done
  if (( ${#failed[@]} )); then
    echo "fixable HIGH/CRITICAL vulnerabilities in: ${failed[*]}" >&2
    exit 1
  fi
}

push() {
  local tag="$1"; shift
  (( $# )) || set -- "${ORDER[@]}"
  check_names "$@"
  for name in "$@"; do
    docker push -q "$(repo "$name"):$tag"
    docker push -q "$(repo "$name"):latest"
  done
}

# An unchanged image is the same as the one already on Docker Hub, so it gets the new tag there
# instead of being built again: the deployment then still uses one tag for every image.
retag() {
  local from="$1" to="$2"; shift 2
  check_names "$@"
  for name in "$@"; do
    printf '== reuse %s:%s as :%s\n' "$(repo "$name")" "$from" "$to"
    docker buildx imagetools create -t "$(repo "$name"):$to" "$(repo "$name"):$from"
  done
}

on_hub() { docker buildx imagetools inspect "$(repo "$1"):$2" >/dev/null 2>&1; }

changed() {
  local base="${1:-}" base_tag="${2:-}"
  if [[ -z $base ]] || ! git -C "$ROOT" cat-file -e "$base^{commit}" 2>/dev/null; then
    echo "no earlier successful commit to compare with: building every image" >&2
    echo "${ORDER[*]}"
    return
  fi
  local files
  files=$(git -C "$ROOT" diff --name-only "$base" HEAD)
  if grep -qx 'deploy/images.sh' <<<"$files"; then
    echo "deploy/images.sh changed: building every image" >&2
    echo "${ORDER[*]}"
    return
  fi
  local out=()
  for name in "${ORDER[@]}"; do
    if grep -q "^${IMAGES[$name]}/" <<<"$files"; then
      out+=("$name")
    elif [[ -n $base_tag ]] && ! on_hub "$name" "$base_tag"; then
      echo "$(repo "$name"):$base_tag is not on Docker Hub: building $name" >&2
      out+=("$name")
    fi
  done
  echo "${out[*]}"
}

# The images live on Docker Hub; keep only this build's locally, so the disk does not fill up.
clean() {
  for name in "${ORDER[@]}"; do
    docker images --format '{{.Repository}}:{{.Tag}}' "$(repo "$name")" \
      | grep -vE ":($1|latest)$" | xargs -r docker rmi -f >/dev/null
  done
  docker image prune -f >/dev/null
}

case "${1:-}" in
  build|scan|push) [[ -n "${2:-}" ]] || { echo "usage: $0 $1 TAG [NAME...]" >&2; exit 2; }; cmd="$1"; shift; "$cmd" "$@" ;;
  retag) (( $# >= 4 )) || { echo "usage: $0 retag FROM TO NAME..." >&2; exit 2; }; shift; retag "$@" ;;
  changed) shift; changed "$@" ;;
  clean) [[ -n "${2:-}" ]] || { echo "usage: $0 clean TAG" >&2; exit 2; }; clean "$2" ;;
  names) printf '%s\n' "${ORDER[@]}" ;;
  *) echo "usage: $0 build|scan|push TAG [NAME...], retag FROM TO NAME..., changed [BASE_COMMIT [BASE_TAG]], clean TAG, or names" >&2; exit 2 ;;
esac
