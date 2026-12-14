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
        select_backend "${1:-}"

        echo -e "${YELLOW}Rebuilding ${BASE_IMAGE} and $(image_for "$AGENT_BACKEND") from scratch...${NC}"
        build_base --no-cache
        build_backend "$AGENT_BACKEND" --no-cache
        "${COMPOSE[@]}" pull --ignore-pull-failures gateway
        "${COMPOSE[@]}" up -d --force-recreate --wait --wait-timeout "$WAIT_TIMEOUT" --remove-orphans
        echo -e "${GREEN}Done.${NC}"
        echo -e "Run ${GREEN}./hydra check ${AGENT_BACKEND}${NC} to verify the obvious stuff."
        ;;
esac
