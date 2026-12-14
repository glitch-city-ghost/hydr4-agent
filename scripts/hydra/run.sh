#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

select_backend "${1:-}"
ensure_backend_image "$AGENT_BACKEND"

echo -e "${YELLOW}Starting Hydra (backend: ${AGENT_BACKEND})...${NC}"
"${COMPOSE[@]}" up -d --wait --wait-timeout "$WAIT_TIMEOUT" --remove-orphans

echo -e "${GREEN}Done.${NC}"
echo -e "• Agent UI:   http://agent.localhost"
echo -e "• Gateway UI: http://api.localhost"
echo -e "• Backend:    ${AGENT_BACKEND}"
echo -e "Run ${GREEN}./hydra check ${AGENT_BACKEND}${NC} to verify the obvious stuff."
