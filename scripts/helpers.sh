#!/bin/zsh
# Builds the scene-describing helper next to the main programs. Needs the macOS 27 SDK; without it PULSO still works, without scene descriptions.
set -e
cd "${0:h}/.."
out=${1:-.build/release}; mkdir -p "$out"
# Tells voices apart. Its library is fetched and built once, which takes a few minutes.
if [[ ! -x $out/pulso-voices || helpers/Voices/Sources/pulso-voices/main.swift -nt $out/pulso-voices || helpers/Voices/Package.swift -nt $out/pulso-voices ]]; then
  if (source scripts/env.sh; swift build -c release --package-path helpers/Voices); then rm -f $out/pulso-voices; cp helpers/Voices/.build/release/pulso-voices $out/; else echo "Speaker colours are left out: the voice helper could not be built"; fi
fi
sdk=""; for s in /Library/Developer/CommandLineTools/SDKs/MacOSX27*.sdk(N) "$(env -u SDKROOT xcrun --show-sdk-path 2>/dev/null)"; do [[ "$s" == *27* && -d "$s" ]] && sdk="$s"; done
if [[ -z "$sdk" ]]; then echo "No macOS 27 SDK: skipping scene descriptions"; exit 0; fi
if [[ ! -x $out/pulso-eyes || helpers/Eyes.swift -nt $out/pulso-eyes ]]; then
  env -u SDKROOT swiftc -O -sdk "$sdk" -target arm64-apple-macos27.0 -parse-as-library helpers/Eyes.swift -o $out/pulso-eyes
fi
