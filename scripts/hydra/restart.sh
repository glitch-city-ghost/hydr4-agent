#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

select_backend "${1:-}"
ensure_backend_image "$AGENT_BACKEND"

echo -e "${YELLOW}Recreating containers (backend: ${AGENT_BACKEND}, no rebuild)...${NC}"
"${COMPOSE[@]}" up -d --force-recreate --wait --wait-timeout "$WAIT_TIMEOUT" --remove-orphans
echo -e "${GREEN}Done.${NC}"
