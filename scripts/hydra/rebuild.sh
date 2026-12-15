#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

case "${1:-}" in
    all)
        echo -e "${YELLOW}Rebuilding all agent images from scratch (this can take a while)...${NC}"
        build_all --no-cache
        echo -e "${GREEN}All backend images rebuilt.${NC}"
        echo -e "Run ${GREEN}./hydra run <backend>${NC} to switch."
        ;;
    *)
        resolve_backend "${1:-}"
        echo -e "${YELLOW}Rebuilding ${BASE_IMAGE} and $(image_for "$AGENT_BACKEND") from scratch...${NC}"
        build_base --no-cache
        build_backend "$AGENT_BACKEND" --no-cache
        pull_gateway
        start_stack "$AGENT_BACKEND" --force-recreate
        finish "$AGENT_BACKEND"
        ;;
esac
