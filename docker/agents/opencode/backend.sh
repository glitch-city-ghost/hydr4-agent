#!/bin/bash
set -euo pipefail

# OpenCode keeps scratch state here. Recreate it when /tmp is fresh or tmpfs.
mkdir -p /tmp/opencode

export OPENCODE_CONFIG=/configs/backends/opencode/config.json

echo "🚀 Starting OpenCode Web Server..."
exec opencode serve --hostname 0.0.0.0 --port 4096
