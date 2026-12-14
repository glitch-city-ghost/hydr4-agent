#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

select_current_backend "${1:-}"
echo -e "${YELLOW}Opening a shell inside the agent (backend: ${AGENT_BACKEND})...${NC}"
"${COMPOSE[@]}" exec agent bash
