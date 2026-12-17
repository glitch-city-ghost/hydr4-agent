#!/bin/bash
set -euo pipefail

# DSH's home holds profiles, credentials, and session storage. Keep it inside
# the existing agent config volume so it is backed up with the rest of the
# agent's state and no extra host directory is needed.
export DSH_HOME="${DSH_HOME:-/home/agent/.config/dsh}"
mkdir -p "$DSH_HOME"

# DSH uses the invoking directory as its default filesystem location. Every
# backend shares the single /workspace bind mount; do not remount it under
# $HOME, since DSH persists absolute workspace paths in session state.
cd /workspace

# Deployment-owned provider config. DSH writes UI changes to the profile patch,
# not this home patch, so recopying it on every boot is safe. A missing file is
# a packaging error: fail here instead of starting a backend with no provider.
install -m 0644 /configs/backends/dsh/cordis.patch.yml "$DSH_HOME/cordis.patch.yml"

# DSH rejects wildcard binds by design and has no /global/health route. Keep
# the server on loopback and expose the contract port through socat, which also
# covers both Docker networks and the published host port.
socat TCP-LISTEN:4096,fork,reuseaddr,bind=0.0.0.0 TCP:127.0.0.1:3080 &

exec dsh web \
    --host 127.0.0.1 \
    --port 3080 \
    --no-open \
    --public-url "${DSH_PUBLIC_URL:-http://127.0.0.1:4096/}" \
    --trusted-host "${DSH_TRUSTED_HOST:-127.0.0.1}"
