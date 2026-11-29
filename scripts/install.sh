#!/bin/zsh
# Builds a release Cosmo.app, copies it to /Applications and launches it. Re-run to update.
set -euo pipefail
cd "${0:A:h}/.."
app=$(scripts/build-app.sh release | tail -1)
osascript -e 'quit app id "app.cosmo.Cosmo"' 2>/dev/null || true
sleep 1   # let it finish quitting, else `open` fails with -600
rm -rf /Applications/Cosmo.app
cp -R "$app" /Applications/Cosmo.app
open /Applications/Cosmo.app
echo /Applications/Cosmo.app
