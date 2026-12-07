# syntax=docker/dockerfile:1
FROM debian:bookworm-slim

ARG NODE_MAJOR=24
ARG GH_VERSION=2.105.0
ARG GIT_REVISION=unknown

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_BREAK_SYSTEM_PACKAGES=1 \
    NPM_CONFIG_UPDATE_NOTIFIER=false \
    NPM_CONFIG_FUND=false \
    NPM_CONFIG_AUDIT=false

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Runtime, build toolchain, Python, and diagnostic utilities.
# This is a dev-box image: the agent is expected to build native modules,
# create virtualenvs, and inspect its own network. Keep it broad on purpose.
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    gnupg \
    git \
    openssh-client \
    sudo \
    less \
    ripgrep \
    tini \
    xz-utils \
    wget \
    rsync \
    build-essential \
    pkg-config \
    cmake \
    autoconf \
    automake \
    libtool \
    python3 \
    python3-dev \
    python3-venv \
    python3-pip \
    python-is-python3 \
    libssl-dev \
    zlib1g-dev \
    libffi-dev \
    libsqlite3-dev \
    openssl \
    jq \
    unzip \
    zip \
    file \
    procps \
    psmisc \
    iproute2 \
    iputils-ping \
    bind9-dnsutils \
    netcat-openbsd \
    git-lfs \
    shellcheck \
    sqlite3 \
    && rm -rf /var/lib/apt/lists/*

# Node.js from the official tarball, latest patch of the chosen LTS major.
# The version resolves at build time, so it only moves on `docker build --no-cache`
# (what `./hydra rebuild` does). Checksums come from the same release directory.
RUN set -eux; \
    arch="$(dpkg --print-architecture)"; \
    case "$arch" in \
        amd64) node_arch=x64 ;; \
        arm64) node_arch=arm64 ;; \
        *) echo "Unsupported architecture: $arch" >&2; exit 1 ;; \
    esac; \
    base="https://nodejs.org/dist/latest-v${NODE_MAJOR}.x"; \
    curl -fsSLO "$base/SHASUMS256.txt"; \
    version="$(sed -n "s/^[a-f0-9]*  node-v\([0-9.]*\)-linux-${node_arch}\.tar\.xz$/\1/p" SHASUMS256.txt | head -n1)"; \
    test -n "$version"; \
    tarball="node-v${version}-linux-${node_arch}.tar.xz"; \
    curl -fsSLO "$base/$tarball"; \
    grep " $tarball\$" SHASUMS256.txt | sha256sum -c -; \
    tar -xJf "$tarball" -C /usr/local --strip-components=1 --no-same-owner; \
    rm -f "$tarball" SHASUMS256.txt; \
    node --version; \
    npm --version

# Install the GitHub CLI (gh).
# gh is a GitHub API client, not a replacement for git: pushes still go over SSH.
# The image contains no credentials. A token is mounted at runtime and exported by
# entrypoint.sh, or gh runs unauthenticated.
RUN ARCH="$(dpkg --print-architecture)" \
    && case "$ARCH" in \
         amd64|arm64) ;; \
         *) echo "Unsupported arch"; exit 1 ;; \
       esac \
    && TARBALL="gh_${GH_VERSION}_linux_${ARCH}.tar.gz" \
    && curl -fsSL "https://github.com/cli/cli/releases/download/v${GH_VERSION}/${TARBALL}" -o "/tmp/${TARBALL}" \
    && curl -fsSL "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_checksums.txt" -o /tmp/gh-checksums.txt \
    && (cd /tmp && grep " ${TARBALL}$" gh-checksums.txt | sha256sum -c -) \
    && tar -xzf "/tmp/${TARBALL}" -C /tmp \
    && install -m 0755 "/tmp/gh_${GH_VERSION}_linux_${ARCH}/bin/gh" /usr/local/bin/gh \
    && gh --version \
    && rm -rf "/tmp/gh_${GH_VERSION}_linux_${ARCH}" "/tmp/${TARBALL}" /tmp/gh-checksums.txt

# Install OpenCode (CLI). Intentionally unpinned: the operator wants the latest
# release on every rebuild and accepts manual rollback. The postinstall verifies
# the binary by running `opencode --version`; isolate and delete its scratch files.
RUN export HOME=/tmp/opencode-build; \
    mkdir -p "$HOME"; \
    npm install -g --no-fund --no-audit @opencode/cli@latest; \
    opencode --version; \
    npm cache clean --force; \
    rm -rf "$HOME" /tmp/opencode /tmp/.bun-* /tmp/node-compile-cache

# GitHub SSH host keys are supplied read-only at runtime via /home/agent/.ssh/known_hosts.
# Do not ssh-keyscan at build time: that is TOFU and not reproducible.

# Debian has no pre-existing uid 1000 user, so the agent user is created directly.
# `install -d` chowns only the final component; ancestors it creates stay root-owned.
# List every XDG parent explicitly so OpenCode can create state/cache at runtime.
RUN groupadd --gid 1000 agent \
    && useradd --uid 1000 --gid agent --create-home --shell /bin/bash agent \
    && install -d -o agent -g agent -m 0755 /tmp/opencode \
    && install -d -o agent -g agent -m 0755 \
        /home/agent/.local \
        /home/agent/.local/bin \
        /home/agent/.local/state \
        /home/agent/.local/share \
        /home/agent/.local/share/opencode \
        /home/agent/.cache \
        /home/agent/.npm-global \
        /home/agent/.config \
    && install -d -o agent -g agent -m 0700 /home/agent/.ssh

# The agent stays non-root but can install system packages. Limit sudo to the
# package manager; maintainer scripts run as root anyway, so this is convenience,
# not a security boundary.
RUN printf '%s\n' \
      'Defaults:agent env_keep += "DEBIAN_FRONTEND http_proxy https_proxy HTTP_PROXY HTTPS_PROXY no_proxy NO_PROXY"' \
      'agent ALL=(root) NOPASSWD: /usr/bin/apt,/usr/bin/apt-get,/usr/bin/apt-cache,/usr/bin/apt-mark,/usr/bin/apt-key,/usr/bin/dpkg' \
      > /etc/sudoers.d/agent \
    && chmod 0440 /etc/sudoers.d/agent \
    && visudo -cf /etc/sudoers.d/agent

# Make the runtime home explicit; Docker does not always infer it from USER.
# Agent-installed CLIs need a writable prefix: `npm install -g` and
# `pip install --user` are normal in a dev box. Both bin directories are
# appended so the image's own tools keep precedence, and they are on PATH for
# non-login shells, which is what the agent's shell tool runs.
ENV HOME=/home/agent \
    NPM_CONFIG_PREFIX=/home/agent/.npm-global \
    PATH=$PATH:/home/agent/.local/bin:/home/agent/.npm-global/bin

LABEL org.opencontainers.image.title="hydr4-agent" \
      org.opencontainers.image.description="Universal containerized coding agent for the hydr4 stack" \
      org.opencontainers.image.source="https://github.com/glitch-city-ghost/hydr4-agent" \
      org.opencontainers.image.revision="${GIT_REVISION}"

USER agent

WORKDIR /workspace

# Copy the entrypoint script
COPY --chown=agent:agent entrypoint.sh /home/agent/entrypoint.sh
RUN chmod +x /home/agent/entrypoint.sh

COPY --chown=agent:agent backends /agent/backends
RUN chmod +x /agent/backends/*.sh

# tini is PID 1: it forwards signals and reaps orphaned grandchildren spawned by
# the agent's shell commands. The entrypoint still execs the backend, so the
# agent remains the foreground process.
ENTRYPOINT ["/usr/bin/tini", "-s", "--", "/home/agent/entrypoint.sh"]
