# syntax=docker/dockerfile:1

# https://hub.docker.com/_/debian/tags
FROM docker.io/library/debian:trixie-slim@sha256:353279db7fe205451ab3aaf24621c31ce51c344b72fc8a1e9e8003dc03833747

# Install autossh and networking utilities
# hadolint ignore=DL3008
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean && \
    export DEBIAN_FRONTEND=noninteractive && \
    apt-get update && \
    apt-get upgrade -y --no-install-recommends && \
    apt-get install -y --no-install-recommends \
        autossh \
        iproute2 \
        iputils-ping && \
    apt-get autoremove -y && \
    rm -rf /var/lib/apt/lists/*

COPY --chmod=0755 entrypoint.sh /entrypoint.sh

# Build metadata for OCI labels (placed late to preserve layer cache)
ARG COMMIT_REF="unknown"
ARG COMMIT_HASH="unknown"
ARG BUILD_DATE="unknown"

# Standard OCI image labels
# https://github.com/opencontainers/image-spec/blob/main/annotations.md
LABEL org.opencontainers.image.title="Docker AutoSSH" \
      org.opencontainers.image.description="Minimal Debian AutoSSH container with optional ENTRYPOINT_EXEC command injection and networking utilities" \
      org.opencontainers.image.authors="Nicholas de Jong <ndejong@psaintelligence.com>" \
      org.opencontainers.image.vendor="PSA Intelligence" \
      org.opencontainers.image.source="https://github.com/psaintelligence/docker-autossh" \
      org.opencontainers.image.url="https://github.com/psaintelligence/docker-autossh" \
      org.opencontainers.image.documentation="https://github.com/psaintelligence/docker-autossh#readme" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${COMMIT_REF}" \
      org.opencontainers.image.revision="${COMMIT_HASH}" \
      org.opencontainers.image.created="${BUILD_DATE}"

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD ["sh", "-c", "if [ \"$(cat /proc/1/comm 2>/dev/null)\" = 'autossh' ]; then grep -qx ssh /proc/[0-9]*/comm 2>/dev/null; else test -d /proc/1; fi"]

ENTRYPOINT ["/entrypoint.sh"]
CMD ["autossh"]
