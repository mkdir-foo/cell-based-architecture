#!/usr/bin/env bash
# Build images for one cell.
# The only targets are regular files at cells/<cell>/<component>/Dockerfile.
# A Dockerfile anywhere else in the repo is ignored.
set -euo pipefail

usage() {
  echo "usage: build-images.sh [--list] <cell> [<registry> <tag>]" >&2
  exit 2
}

list_only=0
if [ "${1:-}" = "--list" ]; then
  list_only=1
  shift
fi

cell=${1:-}
registry=${2:-}
tag=${3:-}

if [ -z "$cell" ]; then
  usage
fi
if [ "$list_only" -eq 0 ] && { [ -z "$registry" ] || [ -z "$tag" ]; }; then
  usage
fi

case "$cell" in
  ""|.*|*[!A-Za-z0-9._-]*)
    echo "refusing cell name: ${cell}" >&2
    exit 1
    ;;
esac

root=$(cd "$(dirname "$0")/../.." && pwd -P)
cell_dir="${root}/cells/${cell}"
if [ ! -d "$cell_dir" ]; then
  echo "cell directory missing: ${cell_dir}" >&2
  exit 1
fi
cell_root=$(realpath -e "$cell_dir")

found=0
while IFS= read -r dockerfile; do
  [ -n "$dockerfile" ] || continue
  name=$(basename "$(dirname "$dockerfile")")
  case "$name" in
    ""|.*|*[!A-Za-z0-9._-]*)
      echo "refusing component name: ${name}" >&2
      exit 1
      ;;
  esac

  expected="${cell_dir}/${name}/Dockerfile"
  if [ "$dockerfile" != "$expected" ]; then
    echo "refusing Dockerfile outside ${cell_dir}: ${dockerfile}" >&2
    exit 1
  fi

  resolved=$(realpath -e "$dockerfile")
  context_resolved=$(realpath -e "${cell_dir}/${name}")
  if [ "$resolved" != "${cell_root}/${name}/Dockerfile" ] || [ "$context_resolved" != "${cell_root}/${name}" ]; then
    echo "refusing path that resolves outside ${cell_dir}: ${dockerfile}" >&2
    exit 1
  fi

  found=1
  if [ "$list_only" -eq 1 ]; then
    printf '%s\n' "$name"
    continue
  fi

  echo "building ${registry}/${cell}/${name}:${tag} from ${expected}"
  docker buildx build --push \
    -f "$expected" \
    -t "${registry}/${cell}/${name}:${tag}" \
    "${cell_dir}/${name}"
done < <(find "$cell_dir" -mindepth 2 -maxdepth 2 -type f -name Dockerfile | sort)

if [ "$found" -eq 0 ]; then
  echo "no Dockerfiles under ${cell_dir}" >&2
  exit 1
fi
