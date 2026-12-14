#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

select_backend ""

"${COMPOSE[@]}" ps --all
echo
printf 'Backend:      '
if docker inspect hydr4-agent >/dev/null 2>&1; then
    running_backend="$(docker inspect -f '{{ index .Config.Labels "org.hydr4.backend" }}' hydr4-agent 2>/dev/null || true)"
    printf '%s\n' "${running_backend:-unknown}"
else
    printf '%s (not created)\n' "$AGENT_BACKEND"
fi
printf 'Commit:       '
git log -1 --oneline
if [ -n "$(git status --porcelain)" ]; then
    echo "Working tree: dirty (uncommitted changes)"
else
    echo "Working tree: clean"
fi
echo
echo "Images:"
docker image ls --format '{{.Repository}}:{{.Tag}}' | grep '^hydr4-agent-' || true
