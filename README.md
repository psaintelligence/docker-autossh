# Docker AutoSSH

Minimal Debian-based [AutoSSH](https://www.harding.motd.ca/autossh/) container image with optional `ENTRYPOINT_EXEC_*` environment variable command injection and networking utilities (`iproute2`, `iputils-ping`).

## Container Images

Published multi-arch (`linux/amd64`, `linux/arm64`) images are available from both registries:

| Registry | Package Page | Pull Command |
| --- | --- | --- |
| **GitHub Container Registry** | https://github.com/threatpatrols/docker-autossh/pkgs/container/autossh | `docker pull ghcr.io/threatpatrols/autossh:latest` |
| **Docker Hub** | https://hub.docker.com/r/threatpatrols/autossh | `docker pull threatpatrols/autossh:latest` |

## Included Packages

- `autossh` (and `openssh-client`)
- `iproute2` (`ip`)
- `iputils-ping` (`ping`)

## Usage

### Basic Tunnel

Arguments starting with `-` are automatically passed to `autossh`, or you can specify `autossh` (or any other command such as `ssh` or `bash`) explicitly.

```shell
# Exit with autossh help
docker run --rm ghcr.io/threatpatrols/autossh:latest
```

```shell
# Create autossh tunnel from remote:tcp80 to local:tcp8080
docker run --rm -p 8080:8080 -v ~/.ssh/id_ed25519:/root/.ssh/id_ed25519:ro \
  ghcr.io/threatpatrols/autossh:latest \
  -N -L 0.0.0.0:8080:127.0.0.1:80 -o StrictHostKeyChecking=accept-new user@example.com
```

### Entrypoint Command Injection (`ENTRYPOINT_EXEC_*`)

Environment variables with the prefix `ENTRYPOINT_EXEC` are sorted in natural version order (`LC_ALL=C sort -V`) and executed via `bash -c` before the main command is started with `exec` (so the main process runs as PID 1 and handles signals cleanly).

Commands containing `base64` (case-insensitive) are redacted in container logs to avoid leaking encoded secrets or keys.

> **Warning:** Only use `ENTRYPOINT_EXEC_*` in trusted environments—it executes arbitrary shell commands inside the container.

> **Backwards compatibility:** Legacy `PRE_COMMAND_*` environment variables are still supported and executed after `ENTRYPOINT_EXEC_*` with a deprecation notice in logs.

```shell
docker run --rm \
  --cap-add=NET_ADMIN \
  -e ENTRYPOINT_EXEC_01='ip route add 10.10.10.0/24 via 172.17.10.1' \
  -e ENTRYPOINT_EXEC_02='ip route show' \
  -e ENTRYPOINT_EXEC_03='ping -c5 10.10.10.10' \
  ghcr.io/threatpatrols/autossh -o StrictHostKeyChecking=accept-new -T user@10.10.10.10
```

### Docker Compose Example

```yaml
services:
  autossh:
    image: ghcr.io/threatpatrols/autossh:latest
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

### Useful `AUTOSSH_*` Environment Variables

| Variable | Description |
| --- | --- |
| `AUTOSSH_GATETIME` | Seconds `ssh` must stay up before first connection is considered successful. Set to `0` in containers so `autossh` keeps retrying on initial failure. |
| `AUTOSSH_PORT` | Monitoring port (`0` disables monitoring port in favor of SSH `ServerAliveInterval`). |
| `AUTOSSH_POLL` | Connection poll interval in seconds (default `600`). |
| `AUTOSSH_LOGLEVEL` | Syslog level (`0`–`7`). |

## Building & Testing Locally

```shell
docker build \
  --build-arg COMMIT_REF=local \
  --build-arg COMMIT_HASH="$(git rev-parse --short HEAD)" \
  --build-arg BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  -t ghcr.io/threatpatrols/autossh:local .
```

Run the unit and container integration tests:

```shell
./tests/run.sh
./tests/test_entrypoint.sh
```

## Source / Registries

- Source: https://github.com/threatpatrols/docker-autossh
- GitHub Container Registry: https://github.com/threatpatrols/docker-autossh/pkgs/container/autossh (`ghcr.io/threatpatrols/autossh`)
- Docker Hub: https://hub.docker.com/r/threatpatrols/autossh (`threatpatrols/autossh`)

## AutoSSH Project

- Project: https://www.harding.motd.ca/autossh/
- Docs: https://www.harding.motd.ca/autossh/README.txt
- Source: https://github.com/Autossh/autossh

## License

MIT License — see [LICENSE](https://github.com/threatpatrols/docker-autossh/blob/main/LICENSE) for details.
