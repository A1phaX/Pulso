#!/bin/zsh
set -e
cd "${0:h}/.."
source scripts/env.sh
export PULSO_HOME="$(mktemp -d)"; trap 'rm -rf "$PULSO_HOME"' EXIT
swift test "${PULSO_TEST_FLAGS[@]}" "$@"
