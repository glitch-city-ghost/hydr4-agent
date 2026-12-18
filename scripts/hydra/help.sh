#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

available="$(available_backends | paste -sd, -)"

cat <<EOF
Hydra CLI — a thin wrapper around Docker Compose.

Usage: ./hydra <command> [args]

  run [backend]         Build if needed and start the selected backend
  start [backend]       Alias for run
  stop                  Stop the stack
  restart [backend]     Recreate containers without rebuilding (defaults to the current backend)
  build [backend|all]   Build base and backend image(s), do not start
  rebuild [backend|all] Rebuild image(s) from scratch
  status                Show containers, backend, default, commit, and working tree
  logs [svc]            Follow logs (all services by default)
  check [backend]       Shallow, read-only health check (no model calls, no tokens)
  web                   Print the Agent UI URLs
  cli                   Open a shell inside the agent container

Backend selection: argument > AGENT_BACKEND env > current container label > .env.
start, restart, and per-backend rebuild finish by running the same shallow
health check as './hydra check'.

Available backends: ${available:-none}

Something broke? docs/old/WTF_EVERYTHING_BROKE_DOWN_HELP.md
EOF
