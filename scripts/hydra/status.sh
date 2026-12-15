#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

default="${AGENT_BACKEND:-$(dotenv_backend)}"
current="$(current_backend)"

status_backend="${current:-$default}"
if [ -n "$status_backend" ] && [ -f "$AGENTS_DIR/$status_backend/Dockerfile" ] \
    && [ -f "$AGENTS_DIR/$status_backend/backend.sh" ] \
    && [ -f "$BACKENDS_DIR/$status_backend.yaml" ]; then
    AGENT_BACKEND="$status_backend" "${COMPOSE[@]}" ps --all
    echo
fi

printf 'Backend:      '
if stack_exists; then
    printf '%s\n' "${current:-unknown}"
else
    printf 'none (not created)\n'
fi
printf 'Default:      %s\n' "${default:-unset}"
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
