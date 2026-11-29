#!/bin/zsh
# Installs the latest Cosmo release on this Mac:
#   curl -fsSL https://raw.githubusercontent.com/DarrenChan99/Task-Stack/main/scripts/install-remote.sh | zsh
# Data comes over by itself (iCloud Drive snapshot, offered at launch); the model re-downloads from Settings.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT
curl -fsSL -o $tmp/Cosmo.zip https://github.com/DarrenChan99/Task-Stack/releases/latest/download/Cosmo.zip
ditto -x -k $tmp/Cosmo.zip $tmp
xattr -dr com.apple.quarantine $tmp/Cosmo.app     # self-signed, not notarized: skip Gatekeeper's "damaged" prompt
osascript -e 'quit app id "app.cosmo.Cosmo"' 2>/dev/null || true
sleep 1
rm -rf /Applications/Cosmo.app
mv $tmp/Cosmo.app /Applications/Cosmo.app
open /Applications/Cosmo.app
echo "installed /Applications/Cosmo.app"
