#!/bin/zsh
# Compiles MLX's precompiled Metal kernels into build/mlx.metallib. SwiftPM can't build .metal files and the CLT
# have no `metal` compiler, so this borrows the one in /Applications/Xcode.app (any version works).
# MLX loads `mlx.metallib` from next to the running binary. Usage: scripts/build-metallib.sh → prints the path.
set -euo pipefail
cd "${0:A:h}/.."
out=build/mlx.metallib
src=.build/checkouts/mlx-swift/Source/Cmlx/mlx-generated/metal
[[ -d $src ]] || swift package resolve >/dev/null
stamp=$(cat .build/checkouts/mlx-swift/.git/HEAD 2>/dev/null || git -C .build/checkouts/mlx-swift rev-parse HEAD)
if [[ -f $out && -f $out.rev && $(cat $out.rev) == $stamp ]]; then echo "$PWD/$out"; exit 0; fi
export DEVELOPER_DIR=${METAL_DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
air=build/air && rm -rf $air && mkdir -p $air
for f in $(find $src -name '*.metal'); do
  xcrun -sdk macosx metal -x metal -fno-fast-math -Wno-c++17-extensions -Wno-c++20-extensions -w \
    -c $f -I$src -o $air/${${f#$src/}//\//_}.air &
done
wait
xcrun -sdk macosx metallib $air/*.air -o $out
echo $stamp > $out.rev
echo "$PWD/$out"
