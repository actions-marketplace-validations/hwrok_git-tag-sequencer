#!/bin/bash

set -euo pipefail

script_name="get_next_sequence"

namespace="${HWS_NAMESPACE:-}"
key="${HWS_KEY:-}"
root_tag="${HWS_ROOT_TAG:-}"
seed="${HWS_SEED:-1}"
with_cleanup="${HWS_WITH_CLEANUP:-false}"
dry_run="${HWS_DRY_RUN:-false}"

log() {
  local timestamp level label value color reset
  timestamp=$(date '+%Y-%m-%d %H:%M:%S')

  case "$1" in
    ERROR) color='\033[0;31m'; level=$1; label=$2; value="${3-}" ;;
    WARN)  color='\033[0;33m'; level=$1; label=$2; value="${3-}" ;;
    INFO)  color=''; level=$1; label=$2; value="${3-}" ;;
    *)     color=''; level="INFO"; label=$1; value="${2-}" ;;
  esac

  reset='\033[0m'

  if [[ -n "$value" ]]; then
    printf "${color}[%s] %-19s %-7s %-30s %s${reset}\n" \
      "$script_name" "$timestamp" "$level" "$label" "[$value]" >&2
  else
    printf "${color}[%s] %-19s %-7s %s${reset}\n" \
      "$script_name" "$timestamp" "$level" "$label" >&2
  fi
}


while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --namespace=*) namespace="${1#*=}"; shift ;;
    --namespace) namespace="$2"; shift 2 ;;
    --key=*) key="${1#*=}"; shift ;;
    --key) key="$2"; shift 2 ;;
    --root-tag=*) root_tag="${1#*=}"; shift ;;
    --root-tag) root_tag="$2"; shift 2 ;;
    --seed=*) seed="${1#*=}"; shift ;;
    --seed) seed="$2"; shift 2 ;;
    --with-cleanup) with_cleanup=true; shift ;;
    --dry-run) dry_run=true; shift ;;
    *) log "unknown argument" "$1"; exit 1 ;;
  esac
done

if [[ -z "$namespace" ]]; then
  log ERROR "usage: $0 --namespace <namespace> [--key <key>] [--root-tag <tag>] [--seed <num>] [--with-cleanup] [--dry-run]"
  exit 1
fi

if [[ -n "$seed" && ! "$seed" =~ ^[0-9]+$ ]]; then
  log ERROR "seed must be a non-negative integer" "$seed"
  exit 1
fi

command -v GIT_TERMINAL_PROMPT=0 git >/dev/null || {
  log ERROR "git not installed"
  exit 1
}

if ! GIT_TERMINAL_PROMPT=0 git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  log ERROR "not inside a git repository"
  exit 1
fi

find_max_sequence() {
  local sequence_base=$1
  shift
  local matches=("$@")

  if [[ ${#matches[@]} -eq 0 || ( ${#matches[@]} -eq 1 && -z "${matches[0]}" ) ]]; then
    log "no matching tags found"
    return 0
  elif [[ "${#matches[@]}" -eq 1 ]]; then
    log "one matching tag found" "${matches[0]}"
    echo "${matches[0]##"$sequence_base"-}"
    return 0
  else
    log "multiple matching tags found"
    local max_num=-1
    for tag in "${matches[@]}"; do
      local num=${tag##"$sequence_base"-}
      log "checking" "$tag"
      log "comparing" "$num > $max_num"
      if [[ "$num" =~ ^[0-9]+$ ]]; then
        (( num > max_num )) && max_num=$num
      else
        log ERROR "num not numeric" "$num"
        exit 1
      fi
    done
    log "determined max sequence" "$max_num"
    echo "$max_num"
    return 0
  fi
}

get_ref_commit() {
  local root_tag="$1"

  if [[ -n "$root_tag" ]]; then
    if ref_commit=$(GIT_TERMINAL_PROMPT=0 git rev-parse "$root_tag" 2>/dev/null); then
      echo "$ref_commit"
      return 0
    else
      log ERROR "root tag not found" "$root_tag"
      return 1
    fi
  else
    # get current branch's latest commit hash
    if ref_commit=$(GIT_TERMINAL_PROMPT=0 git rev-parse HEAD 2>/dev/null); then
      echo "$ref_commit"
      return 0
    else
      log ERROR "could not get current HEAD commit"
      return 1
    fi
  fi
}


cleanup() {
  local matches=("${!1}")
  local next_tag=$2

  for tag in "${matches[@]}"; do
    if [[ "$tag" != "$next_tag" ]]; then
      log "deleting tag" "$tag"
      if [[ "$dry_run" == true ]]; then
        log "[DRY RUN] push tag delete" "$tag"
        log "[DRY RUN] local tag delete" "$tag"
      else
        if ! GIT_TERMINAL_PROMPT=0 git push --delete origin "$tag" --quiet >&2; then
          log WARN "failed to push tag delete" "$tag"
        fi
        if ! GIT_TERMINAL_PROMPT=0 git tag -d "$tag" >/dev/null; then
          log WARN "failed to delete local tag" "$tag"
        fi
      fi
    fi
  done
}

sequence_base="$namespace"
log "setting sequence base" "$sequence_base"

if [[ -n "$key" ]]; then
  sequence_base+="-$key"
  log "updating sequence base" "$sequence_base"
fi

ref_commit=$(get_ref_commit "$root_tag") || exit 1

log "finding tags that start with" "$sequence_base-"
matches=()
while IFS= read -r tag; do
  log "found tag" "$tag"
  matches+=("$tag")
done < <(GIT_TERMINAL_PROMPT=0 git tag -l "$sequence_base-*" | grep -E "^${sequence_base}-[0-9]+$")

current_sequence=$(find_max_sequence "$sequence_base" "${matches[@]-}")

if [[ -n "$current_sequence" ]]; then
  log "existing sequence" "$current_sequence"
  next_sequence=$((current_sequence + 1))
else
  log WARN "falling back to seed" "$seed"
  next_sequence=$seed
fi

next_tag="$sequence_base-$next_sequence"

log "setting this sequence" "$next_sequence"
log "setting this sequence tag" "$next_tag"

if [[ "$dry_run" == true ]]; then
  log "[DRY RUN] local tag" "$next_tag"
  log "[DRY RUN] push tag" "$next_tag"
else
  if ! GIT_TERMINAL_PROMPT=0 git tag "$next_tag" "$ref_commit" >&2; then
    log ERROR "failed to tag [$ref_commit] with [$next_tag]"
    exit 1
  fi
  if ! GIT_TERMINAL_PROMPT=0 git push origin "$next_tag" --quiet >&2; then
    log ERROR "failed to push tag" "$next_tag"
    exit 1
  fi
fi

cleanup_log_value="flag=$with_cleanup, matches ${#matches[@]}"
if [[ "$with_cleanup" == true && ${#matches[@]} -gt 0 ]]; then
  log "starting cleanup" "$cleanup_log_value"
  cleanup "matches[@]" "$next_tag"
else
  log "skipping cleanup" "$cleanup_log_value"
fi

log "returning sequence" "$next_sequence"
log "returning tag" "$next_tag"

cat <<EOF
sequence=$next_sequence
tag=$next_tag
EOF

exit 0
