#!/usr/bin/env bash
# Build the shape algebra (components/caldril-shapes/Caldril.Shapes.slnx).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Build the shape algebra" "Builds components/caldril-shapes/Caldril.Shapes.slnx: the algebra of object shapes, its reference model and the test runner."
OPTIONS=(
  "--config|enum|Build configuration (default: release)|debug release"
  "--help|help|Show this help"
)
rl_parse "$@"

cd "$RL_ROOT/components/caldril-shapes"
rl_run dotnet build Caldril.Shapes.slnx --configuration "$(rl_cmake_config "${opt_config:-release}")" --nologo
