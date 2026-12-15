#!/usr/bin/env bash

set -euo pipefail

# Execute any PRE_COMMAND* environment variables in deterministic natural sort order
mapfile -t pre_command_vars < <(compgen -e PRE_COMMAND | LC_ALL=C sort -V || true)

for var_name in "${pre_command_vars[@]}"; do
  pre_command_exec="${!var_name}"
  if [[ -n "${pre_command_exec}" ]]; then
    if [[ "${pre_command_exec,,}" == *base64* ]]; then
      echo "PRE_COMMAND (${var_name}): >> [command redacted because 'base64' found]"
    else
      echo "PRE_COMMAND (${var_name}): >> ${pre_command_exec}"
    fi
    bash -c "${pre_command_exec}"
    echo "==="
  fi
done

# If invoked with flags (e.g. `-M 0 -N user@host`), default to autossh
if [[ "${1:-}" == -* ]]; then
  set -- autossh "$@"
fi

# Replace shell with target command so PID 1 receives signals directly
if [[ $# -gt 0 ]]; then
  exec "$@"
fi
