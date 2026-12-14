#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

select_current_backend ""
echo -e "${YELLOW}Stopping Hydra...${NC}"
"${COMPOSE[@]}" down --remove-orphans
