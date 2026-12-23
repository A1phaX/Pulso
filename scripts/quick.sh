#!/bin/zsh
# Highlights and titles only, for the scenario recordings whose names contain the given words.
cd "${0:h}/.."; export PULSO_HOME="${PULSO_HOME:-$(mktemp -d)}"
for w in "$@"; do for f in demo/scenarios/*$w*.mp4; do echo "## ${${f:t}:r}"; .build/release/pulso find "$f" --count 1 2>/dev/null | grep -E '^[1-9]|0:0.*s,|Why:|happens|Other'; done; done
