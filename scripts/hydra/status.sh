#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

select_current_backend ""

"${COMPOSE[@]}" ps --all
echo
printf 'Backend:      '
if docker inspect hydr4-agent >/dev/null 2>&1; then
    current="$(running_backend)"
    printf '%s\n' "${current:-unknown}"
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
