# Builds with the Command Line Tools alone. The macOS 27 SDK's SwiftUI macros ship
# only inside Xcode, so prefer a 26.x SDK when Xcode is not the active toolchain.
if [[ "$(xcode-select -p)" == *CommandLineTools* ]]; then
  for sdk in /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk; do [ -d "$sdk" ] && export SDKROOT="$sdk"; done
  PULSO_TEST_FLAGS=(-Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing)
else
  PULSO_TEST_FLAGS=()
fi
