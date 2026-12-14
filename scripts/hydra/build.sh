#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

case "${1:-}" in
    all)
        build_all ""
        echo -e "${GREEN}All backend images built.${NC}"
        ;;
    *)
        resolve_backend "${1:-}"
        echo -e "${YELLOW}Building ${BASE_IMAGE} and $(image_for "$AGENT_BACKEND")...${NC}"
        build_base
        build_backend "$AGENT_BACKEND"
        echo -e "${GREEN}Done.${NC}"
        ;;
esac
