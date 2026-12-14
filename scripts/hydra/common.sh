# shellcheck shell=bash
# shellcheck disable=SC2034 # shared values consumed by the command scripts

# Shared setup, atomic operations, and helpers for hydra command scripts.
# Command scripts compose these functions; they do not exec each other.

set -euo pipefail

HYDRA_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$HYDRA_ROOT" || exit 1
export HYDRA_ROOT

# Passed to the agent image as an OCI label, so `docker inspect` shows the
# revision even when the image tag does not.
GIT_REVISION="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
export GIT_REVISION

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

COMPOSE=(docker compose)
AGENTS_DIR="docker/agents"
BACKENDS_DIR="compose/backends"
BASE_IMAGE="hydr4-agent-base:latest"
WAIT_TIMEOUT=180

die() {
    echo "Error: $*" >&2
    exit 1
}

# Read the default backend from .env without exporting the whole file. Compose
# loads .env itself; sourcing it here would let it override the caller's
# environment, and the CLI argument must stay the highest-priority selector.
dotenv_backend() {
    [ -f .env ] || return 0
    local value
    value="$(sed -n 's/^[[:space:]]*\(export[[:space:]]\{1,\}\)\{0,1\}AGENT_BACKEND[[:space:]]*=[[:space:]]*//p' .env | tail -n 1)"
    value="$(printf '%s\n' "$value" | sed -e 's/[[:space:]]#.*$//' -e 's/[[:space:]]*$//')"
    value="${value%\"}"; value="${value#\"}"
    value="${value%\'}"; value="${value#\'}"
    printf '%s\n' "$value"
}

available_backends() {
    local dir name
    for dir in "$AGENTS_DIR"/*/; do
        [ -d "$dir" ] || continue
        name="$(basename "$dir")"
        [ "$name" = "base" ] && continue
        [ -f "$dir/Dockerfile" ] || continue
        [ -f "$dir/backend.sh" ] || continue
        [ -f "$BACKENDS_DIR/$name.yaml" ] || continue
        printf '%s\n' "$name"
    done | sort
}

require_backend() {
    local name=$1 available
    if [ -z "$name" ]; then
        available="$(available_backends | paste -sd, -)"
        die "No backend selected. Pass one explicitly or set AGENT_BACKEND in .env. Available: ${available:-none}."
    fi
    if [ ! -f "$AGENTS_DIR/$name/Dockerfile" ] || [ ! -f "$AGENTS_DIR/$name/backend.sh" ] \
        || [ ! -f "$BACKENDS_DIR/$name.yaml" ]; then
        available="$(available_backends | paste -sd, -)"
        die "Unknown backend '$name'. Available: ${available:-none}."
    fi
}

# Backend label of the existing agent container, or empty when there is none.
current_backend() {
    local label
    label="$(docker inspect -f '{{ index .Config.Labels "org.hydr4.backend" }}' hydr4-agent 2>/dev/null | tr -d '\r\n' || true)"
    case "$label" in
        ""|"<no value>") return 0 ;;
    esac
    printf '%s\n' "$label"
}

# Resolve one backend: explicit argument > process environment > existing
# container label > .env default. Explicit choice wins over the current stack;
# the current stack wins over the default, so plain `run`/`restart` do not
# silently switch backends.
resolve_backend() {
    local requested="${1:-}"
    if [ -z "$requested" ]; then
        requested="${AGENT_BACKEND:-}"
    fi
    if [ -z "$requested" ]; then
        requested="$(current_backend)"
    fi
    if [ -z "$requested" ]; then
        requested="$(dotenv_backend)"
    fi
    require_backend "$requested"
    export AGENT_BACKEND="$requested"
}

stack_exists() {
    docker inspect hydr4-agent >/dev/null 2>&1
}

image_for() {
    printf 'hydr4-agent-%s:latest\n' "$1"
}

docker_image_exists() {
    docker image inspect "$1" >/dev/null 2>&1
}

image_exists() {
    docker_image_exists "$(image_for "$1")"
}

build_base() {
    local -a build_args=()
    # A full rebuild also refreshes the Debian base. Do not pass --pull to the
    # backend build: its FROM is the local hydr4-agent-base image, which is not
    # in a registry.
    if [ "${1:-}" = "--no-cache" ]; then
        build_args+=(--no-cache --pull)
    fi

    docker build "${build_args[@]}" \
        --build-arg GIT_REVISION="$GIT_REVISION" \
        -t "$BASE_IMAGE" \
        "$AGENTS_DIR/base"
}

build_backend() {
    local name=$1 image
    local -a cache_args=()
    [ "${2:-}" = "--no-cache" ] && cache_args+=(--no-cache)
    image="$(image_for "$name")"

    docker build "${cache_args[@]}" \
        --build-arg BASE_IMAGE="$BASE_IMAGE" \
        --build-arg GIT_REVISION="$GIT_REVISION" \
        -t "$image" \
        -f "$AGENTS_DIR/$name/Dockerfile" \
        "$AGENTS_DIR/$name"
}

ensure_images() {
    local name=$1 image
    image="$(image_for "$name")"
    if ! docker_image_exists "$BASE_IMAGE"; then
        echo -e "${YELLOW}Base image $BASE_IMAGE is missing; building...${NC}"
        build_base
    fi
    if ! image_exists "$name"; then
        echo -e "${YELLOW}Image $image is missing; building...${NC}"
        build_backend "$name"
    fi
}

require_image() {
    local name=$1 image
    image="$(image_for "$name")"
    if ! image_exists "$name"; then
        die "Image $image is missing. Run './hydra run $name' or './hydra build $name' first."
    fi
}

build_all() {
    local cache=${1:-} name
    local -a backends=()

    build_base "$cache"
    mapfile -t backends < <(available_backends)
    if [ "${#backends[@]}" -eq 0 ]; then
        die "No backends found under $AGENTS_DIR."
    fi
    for name in "${backends[@]}"; do
        build_backend "$name" "$cache"
    done
}

pull_gateway() {
    "${COMPOSE[@]}" pull --ignore-pull-failures gateway
}

start_stack() {
    local name=$1
    local force=${2:-}
    local -a args=(up -d --wait --wait-timeout "$WAIT_TIMEOUT" --remove-orphans)
    if [ "$force" = "--force-recreate" ]; then
        args=(up -d --force-recreate --wait --wait-timeout "$WAIT_TIMEOUT" --remove-orphans)
    fi
    export AGENT_BACKEND="$name"
    "${COMPOSE[@]}" "${args[@]}"
}

stop_stack() {
    local name=$1
    export AGENT_BACKEND="$name"
    "${COMPOSE[@]}" down --remove-orphans
}

print_summary() {
    local name=$1
    echo -e "${GREEN}Done.${NC}"
    echo -e "• Agent UI:   http://agent.localhost"
    echo -e "• Gateway UI: http://api.localhost"
    echo -e "• Backend:    ${name}"
}

run_check() {
    local name=$1
    echo
    echo -e "${YELLOW}Running health check...${NC}"
    bash "$HYDRA_ROOT/scripts/hydra/check.sh" "$name"
}

finish() {
    local name=$1
    print_summary "$name"
    run_check "$name"
}
