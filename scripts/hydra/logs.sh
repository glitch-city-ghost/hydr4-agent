#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

if ! stack_exists; then
    echo "No stack is running." >&2
    exit 1
fi

resolve_backend ""
"${COMPOSE[@]}" logs -f --tail=100 "$@"
