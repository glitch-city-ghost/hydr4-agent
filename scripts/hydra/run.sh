#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

resolve_backend "${1:-}"
ensure_images "$AGENT_BACKEND"

echo -e "${YELLOW}Starting Hydra (backend: ${AGENT_BACKEND})...${NC}"
start_stack "$AGENT_BACKEND"
finish "$AGENT_BACKEND"
