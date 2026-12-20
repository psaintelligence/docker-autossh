# Docker AutoSSH

[![Container Build & Publish](https://github.com/psaintelligence/docker-autossh/actions/workflows/docker-publish.yml/badge.svg)](https://github.com/psaintelligence/docker-autossh/actions/workflows/docker-publish.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://github.com/psaintelligence/docker-autossh/blob/main/LICENSE)

Maintained by **[PSA Intelligence](https://github.com/psaintelligence)**.

Minimal Debian-based [AutoSSH](https://www.harding.motd.ca/autossh/) container image with optional `ENTRYPOINT_EXEC_*` environment variable command injection and networking utilities (`iproute2`, `iputils-ping`).

## Features

- Minimal `debian:trixie-slim` base pinned by immutable digest (`linux/amd64`, `linux/arm64`).
- Includes `autossh`, `openssh-client`, `iproute2` (`ip`), and `iputils-ping` (`ping`).
- Optional ordered `ENTRYPOINT_EXEC_*` pre-command hook with automatic `base64` log redaction.
- Clean `exec` handoff so PID 1 receives `SIGTERM`/`SIGINT` directly.
- Runs as `root` by default to support optional `--cap-add=NET_ADMIN` / routing commands via `ENTRYPOINT_EXEC_*`; supports running as an arbitrary non-root `--user` when routing changes are not required.

## Quick Start

**GitHub Container Registry (Primary):** `ghcr.io/psaintelligence/autossh:latest`
**Docker Hub (Secondary Mirror):** `psaintelligence/autossh:latest`

| Registry | Package Page | Pull Command |
| --- | --- | --- |
| **GitHub Container Registry (Primary)** | https://github.com/psaintelligence/docker-autossh/pkgs/container/autossh | `docker pull ghcr.io/psaintelligence/autossh:latest` |
| **Docker Hub (Secondary)** | https://hub.docker.com/r/psaintelligence/autossh | `docker pull psaintelligence/autossh:latest` |

Arguments starting with `-` are automatically passed to `autossh`, or you can specify `autossh` (or any other command such as `ssh` or `bash`) explicitly:

```shell
# Print autossh usage
docker run --rm ghcr.io/psaintelligence/autossh:latest

# Forward local:8080 to remote:80 via autossh
docker run --rm -p 8080:8080 \
  -v ~/.ssh/id_ed25519:/root/.ssh/id_ed25519:ro \
  ghcr.io/psaintelligence/autossh:latest \
  -M 0 -N -L 0.0.0.0:8080:127.0.0.1:80 \
  -o StrictHostKeyChecking=accept-new \
  user@example.com
```

### Docker Compose Example

See [`examples/docker-compose.yml`](examples/docker-compose.yml):

```yaml
services:
  autossh:
    image: ghcr.io/psaintelligence/autossh:latest
    restart: unless-stopped
    environment:
      AUTOSSH_GATETIME: "0"
    volumes:
      - ./id_ed25519:/root/.ssh/id_ed25519:ro
      - ./known_hosts:/root/.ssh/known_hosts:ro
    ports:
      - "8080:8080"
    command:
      - "-M"
      - "0"
      - "-N"
      - "-o"
      - "ServerAliveInterval=30"
      - "-o"
      - "ServerAliveCountMax=3"
      - "-L"
      - "0.0.0.0:8080:127.0.0.1:80"
      - "user@example.com"
```

## Configuration

### Entrypoint Command Injection (`ENTRYPOINT_EXEC_*`)

Environment variables prefixed with `ENTRYPOINT_EXEC` are sorted in natural version order (`LC_ALL=C sort -V`) and executed via `bash -c` before `exec` hands off to the main command. Commands containing `base64` (case-insensitive) are redacted in container logs (arbitrary secrets that do not contain `base64` are not redacted).

> **Warning:** Only use `ENTRYPOINT_EXEC_*` in trusted environments — it executes arbitrary shell commands inside the container.
>
> **Backwards compatibility:** Legacy `PRE_COMMAND_*` environment variables remain supported and run after `ENTRYPOINT_EXEC_*` with a deprecation notice.

```shell
docker run --rm \
  --cap-add=NET_ADMIN \
  -e ENTRYPOINT_EXEC_01='ip route add 10.10.10.0/24 via 172.17.10.1' \
  -e ENTRYPOINT_EXEC_02='ip route show' \
  -e ENTRYPOINT_EXEC_03='ping -c5 10.10.10.10' \
  ghcr.io/psaintelligence/autossh:latest \
  -o StrictHostKeyChecking=accept-new -T user@10.10.10.10
```

### Useful `AUTOSSH_*` Environment Variables

| Variable | Description |
| --- | --- |
| `AUTOSSH_GATETIME` | Seconds `ssh` must stay up before the first connection counts as successful. Set to `0` in containers so `autossh` keeps retrying on initial failure. |
| `AUTOSSH_PORT` | Monitoring port (`0` disables the monitoring port in favor of SSH `ServerAliveInterval`). |
| `AUTOSSH_POLL` | Connection poll interval in seconds (default `600`). |
| `AUTOSSH_LOGLEVEL` | Syslog level (`0`–`7`). |

## Security & Verification

All `v*` release images are scanned with Trivy, signed with keyless Sigstore Cosign (GitHub Actions OIDC), and published with GitHub Artifact Attestations (SLSA provenance and CycloneDX SBOM) on GHCR.

```shell
# Verify GitHub SLSA build provenance (GHCR)
gh attestation verify oci://ghcr.io/psaintelligence/autossh:latest \
  --owner psaintelligence

# Verify GitHub CycloneDX SBOM attestation (GHCR)
gh attestation verify oci://ghcr.io/psaintelligence/autossh:latest \
  --owner psaintelligence \
  --predicate-type https://cyclonedx.org/bom

# Verify Sigstore Cosign keyless signature (GHCR or Docker Hub)
cosign verify ghcr.io/psaintelligence/autossh:latest \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/psaintelligence/github-workflows-public/\.github/workflows/container-publish\.yml@'
```

## Building from Source & Local Testing

| Build `ARG` | Default | Description |
| --- | --- | --- |
| `COMMIT_REF` | `unknown` | OCI `org.opencontainers.image.version` label |
| `COMMIT_HASH` | `unknown` | OCI `org.opencontainers.image.revision` label |
| `BUILD_DATE` | `unknown` | OCI `org.opencontainers.image.created` label |

```shell
make build      # Build local image with Git/date OCI labels
make lint       # Run Hadolint, ShellCheck, compose, and README checks
make test-unit  # Run entrypoint unit tests only (no Docker required)
make test       # Run unit and container integration tests
make scan       # Run Trivy vulnerability scan (HIGH,CRITICAL)
make check      # Run lint, test, and scan
```

Or run the underlying commands directly:

```shell
docker build \
  --build-arg COMMIT_REF=local \
  --build-arg COMMIT_HASH="$(git rev-parse --short HEAD)" \
  --build-arg BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  -t ghcr.io/psaintelligence/autossh:local .

# Run unit and container integration tests
./tests/run.sh
```

## Credits & License

- Upstream project: [AutoSSH](https://www.harding.motd.ca/autossh/) ([source](https://github.com/Autossh/autossh))
- Container repository: [psaintelligence/docker-autossh](https://github.com/psaintelligence/docker-autossh)
- License: MIT License — see [LICENSE](LICENSE) for details.
