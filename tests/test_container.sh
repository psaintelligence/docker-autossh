#!/usr/bin/env bash

set -euo pipefail

IMAGE="${1:-autossh:test}"

PASSED=0
FAILED=0
CONTAINERS=()

cleanup() {
  local cid
  for cid in "${CONTAINERS[@]}"; do
    docker rm -f "${cid}" >/dev/null 2>&1 || true
  done
}
trap cleanup EXIT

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

if ! docker image inspect "${IMAGE}" >/dev/null 2>&1; then
  printf 'Error: Docker image %s not found. Build it first or run ./tests/run.sh\n' "${IMAGE}" >&2
  exit 1
fi

printf 'Running container integration tests against %s...\n' "${IMAGE}"

# 1. Default CMD prints autossh usage (exits 1) and flag shorthand works
set +e
out="$(docker run --rm "${IMAGE}" 2>&1)"
rc=$?
set -e
assert_eq "default CMD exits 1" "${rc}" "1"
assert_contains "default CMD prints autossh usage" "${out}" "usage: autossh"

out="$(docker run --rm "${IMAGE}" -V)"
assert_contains "flag shorthand (-V) invokes autossh" "${out}" "autossh"

# 2. Included packages and utilities
out="$(docker run --rm "${IMAGE}" ssh -V 2>&1)"
assert_contains "openssh-client (ssh) is installed" "${out}" "OpenSSH"

out="$(docker run --rm "${IMAGE}" ip -V 2>&1)"
assert_contains "iproute2 (ip) is installed" "${out}" "iproute2"

out="$(docker run --rm "${IMAGE}" ping -V 2>&1)"
assert_contains "iputils-ping (ping) is installed" "${out}" "iputils"

# 3. Entrypoint permissions and clean apt lists
perms="$(docker run --rm "${IMAGE}" stat -c '%a' /entrypoint.sh)"
assert_eq "/entrypoint.sh has 0755 permissions" "${perms}" "755"

apt_files="$(docker run --rm "${IMAGE}" find /var/lib/apt/lists -type f)"
assert_eq "/var/lib/apt/lists has no leftover files" "${apt_files}" ""

# 4. OCI image labels
label_title="$(docker inspect --format '{{index .Config.Labels "org.opencontainers.image.title"}}' "${IMAGE}")"
label_vendor="$(docker inspect --format '{{index .Config.Labels "org.opencontainers.image.vendor"}}' "${IMAGE}")"
label_license="$(docker inspect --format '{{index .Config.Labels "org.opencontainers.image.licenses"}}' "${IMAGE}")"
label_source="$(docker inspect --format '{{index .Config.Labels "org.opencontainers.image.source"}}' "${IMAGE}")"
assert_eq "OCI label title is set" "${label_title}" "Docker AutoSSH"
assert_eq "OCI label vendor is PSA Intelligence" "${label_vendor}" "PSA Intelligence"
assert_eq "OCI label licenses is MIT" "${label_license}" "MIT"
assert_eq "OCI label source is set" "${label_source}" "https://github.com/psaintelligence/docker-autossh"

# 5. ENTRYPOINT_EXEC natural sorting, multiline, empty var skip, and base64 redaction + execution
out="$(docker run --rm \
  -e ENTRYPOINT_EXEC_10='echo tenth' \
  -e ENTRYPOINT_EXEC_2='echo second' \
  -e ENTRYPOINT_EXEC_1=$'echo first-1\necho first-2' \
  -e ENTRYPOINT_EXEC_3='echo c2VjcmV0Cg== | base64 -d > /tmp/decoded' \
  -e ENTRYPOINT_EXEC_4='echo BASE64_TEST >/dev/null' \
  -e ENTRYPOINT_EXEC_5='' \
  "${IMAGE}" bash -c 'cat /tmp/decoded && echo main-ok')"
assert_contains "container redacts base64 commands in logs" "${out}" "[command redacted because 'base64' found]"
assert_not_contains "container hides base64 payload from logs" "${out}" "c2VjcmV0Cg=="
assert_not_contains "container hides uppercase BASE64 command" "${out}" "BASE64_TEST"
assert_not_contains "container skips empty ENTRYPOINT_EXEC var" "${out}" "ENTRYPOINT_EXEC_5"
order="$(grep -E '^(first-1|first-2|second|tenth|secret|main-ok)$' <<< "${out}")"
assert_eq "container natural sort and base64 execution" "${order}" $'first-1\nfirst-2\nsecond\ntenth\nsecret\nmain-ok'

# 6. Legacy PRE_COMMAND backwards compatibility and ordering after ENTRYPOINT_EXEC_*
legacy_out="$(docker run --rm \
  -e PRE_COMMAND_01='echo legacy-ok' \
  -e ENTRYPOINT_EXEC_01='echo primary-ok' \
  "${IMAGE}" echo main-ok)"
assert_contains "container logs PRE_COMMAND deprecation notice" "${legacy_out}" "[deprecated: use ENTRYPOINT_EXEC_*]"
legacy_order="$(grep -E '^(primary-ok|legacy-ok|main-ok)$' <<< "${legacy_out}")"
assert_eq "container runs ENTRYPOINT_EXEC before PRE_COMMAND" "${legacy_order}" $'primary-ok\nlegacy-ok\nmain-ok'

# 7. Fail-fast when ENTRYPOINT_EXEC fails
set +e
fail_out="$(docker run --rm -e ENTRYPOINT_EXEC_1='exit 42' "${IMAGE}" echo should-not-run 2>&1)"
rc=$?
set -e
assert_eq "container propagates non-zero ENTRYPOINT_EXEC exit code" "${rc}" "42"
assert_not_contains "container aborts before main command on ENTRYPOINT_EXEC failure" "${fail_out}" "should-not-run"

# 8. Main command runs as PID 1 via exec and receives SIGTERM directly
pid="$(docker run --rm "${IMAGE}" bash -c 'echo $$')"
assert_eq "main command runs as PID 1" "${pid}" "1"

cid="$(docker run -d "${IMAGE}" bash -c 'trap "exit 0" TERM; sleep 30 & wait $!')"
CONTAINERS+=("${cid}")
sleep 0.5
docker stop -t 5 "${cid}" >/dev/null
stop_rc="$(docker inspect --format '{{.State.ExitCode}}' "${cid}")"
assert_eq "PID 1 receives SIGTERM cleanly" "${stop_rc}" "0"

# 9. Non-root user execution
nonroot_out="$(docker run --rm --user 65534:65534 \
  -e ENTRYPOINT_EXEC_1='echo nonroot-exec' \
  "${IMAGE}" -V)"
assert_contains "non-root user runs ENTRYPOINT_EXEC" "${nonroot_out}" "nonroot-exec"
assert_contains "non-root user runs autossh" "${nonroot_out}" "autossh"

# 10. HEALTHCHECK metadata is present
hc="$(docker inspect --format '{{if .Config.Healthcheck}}{{.Config.Healthcheck.Test}}{{else}}none{{end}}' "${IMAGE}")"
if [[ "${hc}" != "none" ]]; then
  pass "HEALTHCHECK is configured"
else
  fail "HEALTHCHECK is configured" "expected Healthcheck to be set"
fi

printf '\nContainer integration tests: %d passed, %d failed\n' "${PASSED}" "${FAILED}"
[[ "${FAILED}" -eq 0 ]]
