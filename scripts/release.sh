#!/bin/zsh
# Builds a release Cosmo.app, zips it and publishes it as a GitHub release (needs `gh auth login`).
# The other Mac installs it with scripts/install-remote.sh. Usage: scripts/release.sh [notes]
set -euo pipefail
cd "${0:A:h}/.."
app=$(scripts/build-app.sh release | tail -1)
zip=build/Cosmo.zip
rm -f $zip
ditto -c -k --keepParent "$app" $zip
tag=v$(date +%Y.%m.%d-%H%M)
gh release create $tag $zip --title "Cosmo $tag" --notes "${1:-$(git log -1 --pretty=%s)}"
echo "released $tag"
