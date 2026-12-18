# syntax=docker/dockerfile:1

# https://hub.docker.com/_/debian/tags
FROM debian:stable-slim

# Install autossh and networking utilities
# hadolint ignore=DL3008
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean && \
    export DEBIAN_FRONTEND=noninteractive && \
    apt-get update && \
    apt-get upgrade -y --no-install-recommends && \
    apt-get install -y --no-install-recommends \
        autossh \
        iproute2 \
        iputils-ping && \
    apt-get autoremove -y

COPY --chmod=0755 entrypoint.sh /entrypoint.sh

# Build metadata for OCI labels (placed late to preserve layer cache)
ARG COMMIT_REF="unknown"
ARG COMMIT_HASH="unknown"
ARG BUILD_DATE="unknown"

# Standard OCI image labels
# https://github.com/opencontainers/image-spec/blob/main/annotations.md
LABEL org.opencontainers.image.title="Docker AutoSSH" \
      org.opencontainers.image.description="AutoSSH container image with optional ENTRYPOINT_EXEC environment variable injection" \
      org.opencontainers.image.authors="Nicholas de Jong <ndejong@threatpatrols.com>" \
      org.opencontainers.image.source="https://github.com/threatpatrols/docker-autossh" \
      org.opencontainers.image.url="https://github.com/threatpatrols/docker-autossh" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${COMMIT_REF}" \
      org.opencontainers.image.revision="${COMMIT_HASH}" \
      org.opencontainers.image.created="${BUILD_DATE}"

ENTRYPOINT ["/entrypoint.sh"]
CMD ["autossh"]
