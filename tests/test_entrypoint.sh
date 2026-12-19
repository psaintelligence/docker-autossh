#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENTRYPOINT="${REPO_ROOT}/entrypoint.sh"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

PASSED=0
FAILED=0

pass() {
  PASSED=$((PASSED + 1))
  printf '  PASS: %s\n' "$1"
}

fail() {
  FAILED=$((FAILED + 1))
  printf '  FAIL: %s\n' "$1" >&2
  if [[ -n "${2:-}" ]]; then
    printf '        %s\n' "$2" >&2
  fi
}

assert_eq() {
  local name="$1" actual="$2" expected="$3"
  if [[ "${actual}" == "${expected}" ]]; then
    pass "${name}"
  else
    fail "${name}" "expected=$(printf '%q' "${expected}") actual=$(printf '%q' "${actual}")"
  fi
}

assert_contains() {
  local name="$1" haystack="$2" needle="$3"
  if [[ "${haystack}" == *"${needle}"* ]]; then
    pass "${name}"
  else
    fail "${name}" "expected output to contain $(printf '%q' "${needle}")"
  fi
}

assert_not_contains() {
  local name="$1" haystack="$2" needle="$3"
  if [[ "${haystack}" != *"${needle}"* ]]; then
    pass "${name}"
  else
    fail "${name}" "expected output NOT to contain $(printf '%q' "${needle}")"
  fi
}

# Create a stub autossh binary so unit tests run without autossh installed on host
STUB_BIN="${TMP_DIR}/bin"
mkdir -p "${STUB_BIN}"
cat > "${STUB_BIN}/autossh" <<'EOF'
#!/usr/bin/env bash
printf 'stub-autossh:%s\n' "$*"
EOF
chmod +x "${STUB_BIN}/autossh"

CLEAN_PATH="${STUB_BIN}:${PATH}"

printf 'Running entrypoint unit tests...\n'

# 1. Basic command execution without env vars
out="$(env -i PATH="${CLEAN_PATH}" "${ENTRYPOINT}" echo hello-world)"
assert_eq "executes explicit command" "${out}" "hello-world"

# 2. Flag shorthand prepends autossh
out="$(env -i PATH="${CLEAN_PATH}" "${ENTRYPOINT}" -M 0 -N user@example.com)"
assert_eq "flag shorthand prepends autossh" "${out}" "stub-autossh:-M 0 -N user@example.com"

# 3. Invoked with no arguments exits cleanly after running ENTRYPOINT_EXEC_*
out="$(env -i PATH="${CLEAN_PATH}" ENTRYPOINT_EXEC_1='echo only-exec' "${ENTRYPOINT}")"
assert_contains "runs ENTRYPOINT_EXEC without target command" "${out}" "only-exec"

# 4. Natural version sorting (1 -> 2 -> 10), multiline commands, and empty var skipping
out="$(env -i PATH="${CLEAN_PATH}" \
  ENTRYPOINT_EXEC_10='echo tenth' \
  ENTRYPOINT_EXEC_2='echo second' \
  ENTRYPOINT_EXEC_1=$'echo first-1\necho first-2' \
  ENTRYPOINT_EXEC_EMPTY='' \
  "${ENTRYPOINT}" echo main-done)"
order="$(grep -E '^(first-1|first-2|second|tenth|main-done)$' <<< "${out}")"
assert_eq "natural sort order and multiline commands" "${order}" $'first-1\nfirst-2\nsecond\ntenth\nmain-done'
assert_not_contains "empty ENTRYPOINT_EXEC var is skipped" "${out}" "ENTRYPOINT_EXEC_EMPTY"

# 5. Case-insensitive base64 redaction still executes the command
decoded_file="${TMP_DIR}/decoded.txt"
out="$(env -i PATH="${CLEAN_PATH}" \
  ENTRYPOINT_EXEC_1="echo c2VjcmV0Cg== | base64 -d > '${decoded_file}'" \
  ENTRYPOINT_EXEC_2="echo SHOULD_NOT_APPEAR_BASE64 >/dev/null" \
  ENTRYPOINT_EXEC_3="echo SHOULD_NOT_APPEAR_BaSe64 >/dev/null" \
  "${ENTRYPOINT}" echo main-done)"
assert_contains "logs base64 redaction notice" "${out}" "[command redacted because 'base64' found]"
assert_not_contains "redacts lowercase base64 payload" "${out}" "c2VjcmV0Cg=="
assert_not_contains "redacts uppercase BASE64 command" "${out}" "SHOULD_NOT_APPEAR_BASE64"
assert_not_contains "redacts mixed-case BaSe64 command" "${out}" "SHOULD_NOT_APPEAR_BaSe64"
assert_eq "redacted base64 command still executes" "$(cat "${decoded_file}")" "secret"

# 6. Legacy PRE_COMMAND_* backwards compatibility: runs after ENTRYPOINT_EXEC_*, logs deprecation, redacts base64
out="$(env -i PATH="${CLEAN_PATH}" \
  PRE_COMMAND_10='echo legacy-10' \
  PRE_COMMAND_2='echo legacy-2' \
  PRE_COMMAND_3='echo LEGACY_SECRET | base64 >/dev/null' \
  ENTRYPOINT_EXEC_1='echo primary-1' \
  "${ENTRYPOINT}" echo main-ok)"
assert_contains "logs deprecation notice for PRE_COMMAND" "${out}" "[deprecated: use ENTRYPOINT_EXEC_*]"
assert_not_contains "redacts base64 in legacy PRE_COMMAND" "${out}" "LEGACY_SECRET"
order="$(grep -E '^(primary-1|legacy-2|legacy-10|main-ok)$' <<< "${out}")"
assert_eq "ENTRYPOINT_EXEC runs before PRE_COMMAND in natural order" "${order}" $'primary-1\nlegacy-2\nlegacy-10\nmain-ok'

# 7. Fail-fast: non-zero exit in ENTRYPOINT_EXEC stops execution and propagates exit code
marker_file="${TMP_DIR}/should-not-exist"
set +e
out="$(env -i PATH="${CLEAN_PATH}" \
  ENTRYPOINT_EXEC_1='exit 42' \
  ENTRYPOINT_EXEC_2="touch '${marker_file}'" \
  "${ENTRYPOINT}" touch "${marker_file}" 2>&1)"
rc=$?
set -e
assert_eq "failing ENTRYPOINT_EXEC propagates exit code" "${rc}" "42"
if [[ ! -e "${marker_file}" ]]; then
  pass "failing ENTRYPOINT_EXEC aborts subsequent commands"
else
  fail "failing ENTRYPOINT_EXEC aborts subsequent commands" "marker file was unexpectedly created"
fi

# 8. exec replaces shell process (PID preserved)
# shellcheck disable=SC2016
pids="$(env -i PATH="${CLEAN_PATH}" bash -c 'echo $$; exec "$1" bash -c "echo \$\$"' _ "${ENTRYPOINT}")"
before_pid="$(sed -n '1p' <<< "${pids}")"
after_pid="$(sed -n '2p' <<< "${pids}")"
assert_eq "exec replaces entrypoint process (same PID)" "${after_pid}" "${before_pid}"

printf '\nEntrypoint unit tests: %d passed, %d failed\n' "${PASSED}" "${FAILED}"
[[ "${FAILED}" -eq 0 ]]
