#!/usr/bin/env bash
# Serve the browser bundle over HTTP (eng/serve-wasm.mjs, as npm run dev).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Serve the browser bundle" "Serves bin/wasm over HTTP with the content types WebAssembly and module workers need (eng/serve-wasm.mjs). Build it first (scripts/wasm/build.sh)."
OPTIONS=(
  "--port|int|TCP port (default: 8080, or \$PORT)"
  "--address|string|Interface to listen on (default: 127.0.0.1)"
  "--root|path|Directory to serve (default: bin/wasm)"
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require node "Install Node 24 (scripts/setup/linux.sh)."
command=(node "$RL_ROOT/eng/serve-wasm.mjs")
[[ -z "$opt_port" ]] || command+=(--port "$opt_port")
[[ -z "$opt_address" ]] || command+=(--host "$opt_address")
[[ -z "$opt_root" ]] || command+=(--root "$opt_root")
cd "$RL_ROOT"
rl_run "${command[@]}"
