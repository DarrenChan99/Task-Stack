#!/bin/zsh
# Runs CosmoCore tests with the CommandLineTools toolchain, whose Testing.framework sits off the default search path.
# ponytail: drop the -F/-rpath flags once full Xcode 26 is installed; then plain `swift test` works.
set -euo pipefail
cd "${0:A:h}/.."
# MLX is C++: a stale CommandLineTools/usr/include/c++/v1 (3 leftover files) shadows the SDK libc++ headers.
# ponytail: drop once `sudo rm -rf /Library/Developer/CommandLineTools/usr/include/c++` is done.
export CPLUS_INCLUDE_PATH=$(xcrun --show-sdk-path)/usr/include/c++/v1
dev=/Library/Developer/CommandLineTools/Library/Developer
swift test --enable-swift-testing -Xswiftc -F$dev/Frameworks \
  -Xlinker -rpath -Xlinker $dev/Frameworks -Xlinker -rpath -Xlinker $dev/usr/lib "$@"
