#!/bin/bash
# Installs the latest Cosmo release on this Mac:
#   curl -fsSL https://raw.githubusercontent.com/DarrenChan99/Task-Stack/mvp/scripts/install-remote.sh | bash
# Data comes over by itself (iCloud Drive snapshot, offered at launch); the model re-downloads from Settings.
set -euo pipefail
major=$(sw_vers -productVersion | cut -d. -f1)
if [ "$major" -lt 26 ]; then
  echo "Cosmo needs macOS 26 or later (this Mac has $(sw_vers -productVersion))." >&2; exit 1
fi
if [ "$(uname -m)" != arm64 ]; then
  echo "Cosmo needs an Apple Silicon Mac (M1 or later); this one is $(uname -m)." >&2; exit 1
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo "Downloading Cosmo…"
curl -fsSL -o "$tmp/Cosmo.zip" https://github.com/DarrenChan99/Task-Stack/releases/latest/download/Cosmo.zip
ditto -x -k "$tmp/Cosmo.zip" "$tmp"
xattr -dr com.apple.quarantine "$tmp/Cosmo.app"     # self-signed, not notarized: skip Gatekeeper's "damaged" prompt
osascript -e 'quit app id "app.cosmo.Cosmo"' 2>/dev/null || true
sleep 1
rm -rf /Applications/Cosmo.app
mv "$tmp/Cosmo.app" /Applications/Cosmo.app
open /Applications/Cosmo.app
echo "Installed /Applications/Cosmo.app. Look for the gauge in the menu bar."
