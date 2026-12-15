#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

if ! stack_exists; then
    echo "No stack is running."
    exit 0
fi

resolve_backend "${1:-}"
echo -e "${YELLOW}Stopping Hydra...${NC}"
stop_stack "$AGENT_BACKEND"
