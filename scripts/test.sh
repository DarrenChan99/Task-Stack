#!/bin/zsh
# Runs CosmoCore tests with the CommandLineTools toolchain, whose Testing.framework sits off the default search path.
# ponytail: drop the -F/-rpath flags once full Xcode 26 is installed; then plain `swift test` works.
set -euo pipefail
cd "${0:A:h}/.."
dev=/Library/Developer/CommandLineTools/Library/Developer
swift test --enable-swift-testing -Xswiftc -F$dev/Frameworks \
  -Xlinker -rpath -Xlinker $dev/Frameworks -Xlinker -rpath -Xlinker $dev/usr/lib "$@"
