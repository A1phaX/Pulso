#!/bin/zsh
# Finds clips in the YouTube test links and saves the full results, so runs can be compared.
# Usage: scripts/streams.sh <run name> [count] [video ids…]   Finished steps are reused.
cd "${0:h}/.."; run=${1:?run name}; n=${2:-5}; shift; [[ $# -gt 0 ]] && shift
export PULSO_HOME="$HOME/Library/Application Support/PULSO Tests"  # outside the Desktop, which apps need permission to read
out=".test-runs/$run"; mkdir -p "$out" "$PULSO_HOME/downloads"
ids=("$@"); [[ ${#ids} -eq 0 ]] && ids=($(cut -f1 scripts/streams.txt))
scripts/build.sh > "$out/build.log" 2>&1 || { echo "build failed"; grep error "$out/build.log"; exit 1; }  # app.sh builds only the app, so an old tool could be tested by mistake
bin="$(mktemp -d)"; cp .build/release/pulso .build/release/pulso-eyes "$bin/"; trap 'rm -rf "$bin"' EXIT  # so a rebuild cannot change a run halfway
for v in $ids; do s=$SECONDS; "$bin/pulso" find "https://youtu.be/$v" --count $n > "$out/$v.txt" 2> "$out/$v.err" && echo "$v ok $((SECONDS-s)) s" || { echo "$v FAILED $((SECONDS-s)) s"; tail -2 "$out/$v.err"; }; done
