#!/bin/zsh
set -e
cd "${0:h}/.."
source scripts/env.sh
swift build -c release "$@"
scripts/helpers.sh
