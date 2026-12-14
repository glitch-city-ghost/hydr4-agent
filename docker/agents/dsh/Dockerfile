# syntax=docker/dockerfile:1
ARG BASE_IMAGE=hydr4-agent-base:latest
FROM ${BASE_IMAGE}

ARG GIT_REVISION=unknown

USER root

# DSH refuses to bind a wildcard address. It listens on loopback and socat
# exposes the contract port; see backend.sh.
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends socat; \
    rm -rf /var/lib/apt/lists/*

# DSH is a developer preview. Pin the exact release: the profile format, CLI
# flags, and Node engine range have changed between previews. Bump deliberately.
# Its native helpers (spawn helper, node-pty, koffi) need their install scripts;
# npm 11 blocks them unless they are named here.
RUN set -eux; \
    export HOME=/tmp/dsh-build NPM_CONFIG_PREFIX=/usr/local; \
    mkdir -p "$HOME"; \
    npm install -g --no-fund --no-audit \
        --allow-scripts=@deepseek-ai/dsh-subprocess-local,koffi,node-pty,protobufjs \
        @deepseek-ai/dsh@0.3.0-rc.2; \
    dsh --version; \
    npm cache clean --force; \
    rm -rf "$HOME" /tmp/node-compile-cache

COPY --chown=agent:agent backend.sh /agent/backends/dsh.sh
RUN chmod +x /agent/backends/dsh.sh

LABEL org.hydr4.backend="dsh" \
      org.opencontainers.image.title="hydr4-agent-dsh" \
      org.opencontainers.image.revision="${GIT_REVISION}"

USER agent
