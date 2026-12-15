#!/usr/bin/env bash

set -euo pipefail

run_prefixed_commands() {
  local prefix="$1"
  local deprecated="${2:-false}"
  local -a vars=()
  local var_name cmd label

  mapfile -t vars < <(compgen -e "${prefix}" | LC_ALL=C sort -V || true)

  for var_name in "${vars[@]}"; do
    cmd="${!var_name}"
    if [[ -n "${cmd}" ]]; then
      if [[ "${deprecated}" == "true" ]]; then
        label="${prefix} (${var_name}) [deprecated: use ENTRYPOINT_EXEC_*]"
      else
        label="${prefix} (${var_name})"
      fi

      if [[ "${cmd,,}" == *base64* ]]; then
        echo "${label}: >> [command redacted because 'base64' found]"
      else
        echo "${label}: >> ${cmd}"
      fi
      bash -c "${cmd}"
      echo "==="
    fi
  done
}

# Execute ENTRYPOINT_EXEC* environment variables (primary)
run_prefixed_commands "ENTRYPOINT_EXEC"

# Execute legacy PRE_COMMAND* environment variables (backwards compatibility)
run_prefixed_commands "PRE_COMMAND" "true"

# If invoked with flags (e.g. `-M 0 -N user@host`), default to autossh
if [[ "${1:-}" == -* ]]; then
  set -- autossh "$@"
fi

# Replace shell with target command so PID 1 receives signals directly
if [[ $# -gt 0 ]]; then
  exec "$@"
fi
