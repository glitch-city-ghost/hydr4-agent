#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

select_backend "${1:-}"
ensure_backend_image "$AGENT_BACKEND"

echo -e "${YELLOW}Starting Hydra (backend: ${AGENT_BACKEND})...${NC}"
"${COMPOSE[@]}" up -d --wait --wait-timeout "$WAIT_TIMEOUT" --remove-orphans

print_summary
run_check
