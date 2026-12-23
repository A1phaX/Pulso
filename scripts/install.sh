#!/bin/zsh
# Puts the app prepared with PULSO_STAGE=1 scripts/app.sh in place as soon as PULSO is closed. An open PULSO is never touched.
cd "${0:h}/.."
next=".test-runs/next/PULSO.app"; app="build/PULSO.app"; old=".test-runs/previous/PULSO.app"
codesign -v "$next" || exit 1
while true; do
  while pgrep -f "$PWD/$app/Contents/MacOS/PULSO" >/dev/null; do sleep 0.3; done
  rm -rf "$old"; mkdir -p "${old:h}"
  mv "$app" "$old" && mv "$next" "$app" && break
  sleep 1
done
date "+installed %H:%M:%S"; codesign -v "$app" && echo signed
