# syntax=docker/dockerfile:1
ARG BASE_IMAGE=hydr4-agent-base:latest
FROM ${BASE_IMAGE}

ARG GIT_REVISION=unknown

USER root

# OpenCode is intentionally unpinned: the operator wants the latest release on
# every rebuild and accepts manual rollback. Install into /usr/local, as before,
# instead of the agent-writable npm prefix inherited from the base image.
RUN set -eux; \
    export HOME=/tmp/opencode-build NPM_CONFIG_PREFIX=/usr/local; \
    mkdir -p "$HOME"; \
    npm install -g --no-fund --no-audit @opencode/cli@latest; \
    opencode --version; \
    npm cache clean --force; \
    rm -rf "$HOME" /tmp/opencode /tmp/.bun-* /tmp/node-compile-cache

# Backend-owned runtime directories.
RUN install -d -o agent -g agent -m 0755 \
        /home/agent/.local/share/opencode \
        /tmp/opencode

COPY --chown=agent:agent backend.sh /agent/backends/opencode.sh
RUN chmod +x /agent/backends/opencode.sh

LABEL org.hydr4.backend="opencode" \
      org.opencontainers.image.title="hydr4-agent-opencode" \
      org.opencontainers.image.revision="${GIT_REVISION}"

USER agent
