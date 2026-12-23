#!/bin/zsh
# Builds PULSO.app into build/. Signed for this Mac only.
# PULSO_TEST=1 builds a separate "PULSO Test" with its own name, so tests never touch the app in use.
set -e
cd "${0:h}/.."
source scripts/env.sh
swift build -c release --product PulsoApp
app=build/PULSO.app; name=PULSO; id=app.pulso.studio
if [[ -n "$PULSO_TEST" ]]; then app=".test-runs/PULSO Test.app"; name="PULSO Test"; id=app.pulso.studio.test
elif [[ -n "$PULSO_STAGE" ]]; then app=".test-runs/next/PULSO.app" # finished beforehand, put in place by scripts/install.sh when PULSO is closed
elif pgrep -f "$PWD/build/PULSO.app/Contents/MacOS/PULSO" >/dev/null; then echo "PULSO is open. It is left alone, so quit it first and run this again."; exit 3; fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/PulsoApp "$app/Contents/MacOS/PULSO"
scripts/helpers.sh; [[ -x .build/release/pulso-voices ]] && rm -f "$app/Contents/MacOS/pulso-voices" && cp .build/release/pulso-voices "$app/Contents/MacOS/" && codesign --force --sign - "$app/Contents/MacOS/pulso-voices"
[[ -x .build/release/pulso-eyes ]] && cp .build/release/pulso-eyes "$app/Contents/MacOS/" && codesign --force --sign - "$app/Contents/MacOS/pulso-eyes"
cat > "$app/Contents/Info".plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$name</string><key>CFBundleExecutable</key><string>PULSO</string>
<key>CFBundleIdentifier</key><string>$id</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2</string><key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>26.0</string><key>NSHighResolutionCapable</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.video</string>
<key>NSSpeechRecognitionUsageDescription</key><string>PULSO transcribes your videos on this Mac to find clips and write captions.</string>
</dict></plist>
P
codesign --force --sign - "$app"
echo "$PWD/$app"
