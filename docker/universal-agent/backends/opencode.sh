#!/bin/bash
set -euo pipefail

export OPENCODE_CONFIG=/configs/backends/opencode/config.json

echo "🚀 Starting OpenCode Web Server..."
exec opencode serve --hostname 0.0.0.0 --port 4096
