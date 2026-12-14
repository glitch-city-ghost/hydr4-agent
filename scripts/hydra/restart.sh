#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

resolve_backend "${1:-}"
require_image "$AGENT_BACKEND"

echo -e "${YELLOW}Recreating containers (backend: ${AGENT_BACKEND}, no rebuild)...${NC}"
start_stack "$AGENT_BACKEND" --force-recreate
finish "$AGENT_BACKEND"
