#!/bin/zsh
# Builds build/Cosmo.app with the CommandLineTools toolchain (SDK 26). Usage: scripts/build-app.sh [debug|release]
set -euo pipefail
cd "${0:A:h}/.."
# MLX is C++: a stale CommandLineTools/usr/include/c++/v1 (3 leftover files) shadows the SDK libc++ headers.
# ponytail: drop once `sudo rm -rf /Library/Developer/CommandLineTools/usr/include/c++` is done.
export CPLUS_INCLUDE_PATH=$(xcrun --show-sdk-path)/usr/include/c++/v1
conf=${1:-debug}
swift build -c $conf --product Cosmo
app=build/Cosmo.app
rm -rf $app && mkdir -p $app/Contents/MacOS $app/Contents/Resources
cp "$(swift build -c $conf --show-bin-path)/Cosmo" $app/Contents/MacOS/Cosmo
# MLX's Metal kernels, where Cmlx looks relative to the binary (Contents/MacOS can only hold signed code).
mlxres=$app/Contents/Resources/mlx-swift_Cmlx.bundle/Contents/Resources
mkdir -p $mlxres && cp "$(scripts/build-metallib.sh | tail -1)" $mlxres/default.metallib
cp Sources/Cosmo/Resources/*.png Sources/Cosmo/Resources/AppIcon.icns $app/Contents/Resources/
cat > $app/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>app.cosmo.Cosmo</string>
  <key>CFBundleName</key><string>Cosmo</string>
  <key>CFBundleExecutable</key><string>Cosmo</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Cosmo listens when you open the capture pill.</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>Cosmo shows your events next to your tasks and adds events you dictate.</string>
  <key>NSAppleEventsUsageDescription</key><string>Cosmo reads your browser's address so Lock in and Stats know which site you're on. It stays on this Mac.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Cosmo turns what you say into tasks on this Mac.</string>
</dict></plist>
PLIST
# Stable self-signed identity so rebuilds keep Accessibility/Calendar grants; ad-hoc only if the keychain refuses.
if kc=$(scripts/signing-identity.sh) && codesign --force --keychain $kc --sign "Cosmo Dev" $app >/dev/null 2>&1; then :
else echo "warning: ad-hoc signing (Cosmo Dev unavailable)" >&2; codesign --force --sign - $app >/dev/null; fi
echo "$PWD/$app"
