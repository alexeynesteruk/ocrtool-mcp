#!/bin/bash
# shellcheck disable=SC2329

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="${ROOT_DIR}/VERSION"

normalize_version() {
  local raw="${1:-}"
  echo "${raw#v}"
}

read_repo_version() {
  if [[ ! -f "$VERSION_FILE" ]]; then
    echo "VERSION file not found at ${VERSION_FILE}" >&2
    return 1
  fi

  tr -d '[:space:]' < "$VERSION_FILE"
}

write_repo_version() {
  local version
  version="$(normalize_version "${1:-}")"

  if [[ -z "$version" ]]; then
    echo "Version must not be empty" >&2
    return 1
  fi

  printf '%s\n' "$version" > "$VERSION_FILE"
}

normalize_repository_url() {
  local repository="${1:-}"

  if [[ -z "$repository" ]]; then
    echo "Repository must not be empty" >&2
    return 1
  fi

  repository="${repository%.git}"
  case "$repository" in
    http://*|https://*)
      printf '%s\n' "$repository"
      ;;
    git@github.com:*)
      printf 'https://github.com/%s\n' "${repository#git@github.com:}"
      ;;
    github.com/*)
      printf 'https://%s\n' "$repository"
      ;;
    *)
      printf 'https://github.com/%s\n' "$repository"
      ;;
  esac
}

read_release_repository() {
  if [[ -n "${RELEASE_REPOSITORY:-}" ]]; then
    normalize_repository_url "$RELEASE_REPOSITORY"
    return
  fi

  if [[ -n "${GITHUB_REPOSITORY:-}" ]]; then
    normalize_repository_url "$GITHUB_REPOSITORY"
    return
  fi

  local origin_url
  origin_url="$(git config --get remote.origin.url 2>/dev/null || true)"
  normalize_repository_url "$origin_url"
}
