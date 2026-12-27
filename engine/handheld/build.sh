#!/usr/bin/env bash
# Builds the player for GBA and DS games with its two emulators.
#   build.sh windows|mac    (on Windows inside MSYS2 mingw64)
# Sources in src/, result in out/, both in the current folder.
set -euo pipefail
system=$1
repo=$(cd "$(dirname "$0")/../.." && pwd)
set -a; . "$repo/emulators/versions.env"; . "$repo/engine/handheld/versions.env"; set +a

# The same corrections as on the phones: emulators/patches/<name>/*.patch
fix() {
  local p
  for p in "$repo/emulators/patches/$1"/*.patch; do
    [ -e "$p" ] || continue
    echo "Applying $p"; git -C "src/$1" apply "$p" || exit 1
  done
}

get() { # name repo ref
  [ -d "src/$1" ] && return
  for i in 1 2 3; do
    git init -q "src/$1" && git -C "src/$1" fetch -q --depth 1 "$2" "$3" && git -C "src/$1" checkout -q FETCH_HEAD &&
      git -C "src/$1" submodule update --init --recursive --depth 1 -q && { fix "$1"; return; }
    rm -rf "src/$1"; sleep 15
  done
  return 1
}
get mgba "$MGBA_REPO" "$MGBA_REF"
get melondsds "$MELONDSDS_REPO" "$MELONDSDS_REF"
get xdelta "$XDELTA_REPO" "$XDELTA_REF"
get xz "$XZ_REPO" "$XZ_REF"
get sdl "$SDL_REPO" "$SDL_REF"
get stb "$STB_REPO" "$STB_REF"

common=(-G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5)
if [ "$system" = windows ]; then
  # Nothing to install next to them.
  common+=(-DCMAKE_SHARED_LINKER_FLAGS=-static -DCMAKE_MODULE_LINKER_FLAGS=-static)
  ext=dll; archs=(x64)
else
  common+=(-DCMAKE_OSX_DEPLOYMENT_TARGET=12.0)
  ext=dylib; archs=(arm64 x86_64)
fi

for arch in "${archs[@]}"; do
  args=("${common[@]}")
  if [ "$system" = mac ]; then
    args+=(-DCMAKE_OSX_ARCHITECTURES="$arch")
    # The other chip of the machine that builds is built "for another system".
    [ "$arch" = "$(uname -m)" ] || args+=(-DCMAKE_SYSTEM_NAME=Darwin -DCMAKE_SYSTEM_PROCESSOR="$arch")
  fi
  cmake -S src/mgba -B "build/mgba-$arch" "${args[@]}" \
    -DBUILD_LIBRETRO=ON -DBUILD_SHARED=OFF -DBUILD_STATIC=OFF -DBUILD_QT=OFF -DBUILD_SDL=OFF \
    -DBUILD_GL=OFF -DBUILD_GLES2=OFF -DBUILD_GLES3=OFF -DBUILD_LTO=OFF -DSKIP_GIT=ON -DSKIP_LIBRARY=ON \
    -DUSE_DEBUGGERS=OFF -DUSE_GDB_STUB=OFF -DUSE_EDITLINE=OFF -DUSE_FFMPEG=OFF -DUSE_ZLIB=OFF \
    -DUSE_PNG=OFF -DUSE_LIBZIP=OFF -DUSE_MINIZIP=OFF -DUSE_SQLITE3=OFF -DUSE_ELF=OFF -DUSE_LZMA=OFF \
    -DUSE_EPOXY=OFF -DUSE_DISCORD_RPC=OFF -DUSE_LUA=OFF -DUSE_JSON_C=OFF -DENABLE_SCRIPTING=OFF \
    -DM_CORE_GB=ON -DM_CORE_GBA=ON
  cmake --build "build/mgba-$arch" --target mgba_libretro
  cmake -S src/melondsds -B "build/melondsds-$arch" "${args[@]}" -DENABLE_OPENGL=OFF -DENABLE_OGLRENDERER=OFF
  cmake --build "build/melondsds-$arch"
done

args=("${common[@]}")
[ "$system" = mac ] && args+=(-DCMAKE_OSX_ARCHITECTURES="arm64;x86_64")
cmake -S "$repo/engine/handheld" -B build/handheld "${args[@]}" -DSDL_DIR="$PWD/src/sdl" -DSTB_DIR="$PWD/src/stb" \
  -DXDELTA_DIR="$PWD/src/xdelta/xdelta3" -DXZ_DIR="$PWD/src/xz"
cmake --build build/handheld --target handheld

rm -rf out; mkdir out
core() { find "build/$1" -name "$2.$ext" -type f | head -1; }
if [ "$system" = windows ]; then
  bin=out; data=out
  cp build/handheld/handheld.exe out/
  cp "$(core mgba-x64 mgba_libretro)" "$(core melondsds-x64 melondsds_libretro)" out/
  strip out/*.exe out/*.dll
else
  app=out/Retrodex.app/Contents; data=$app/Resources
  mkdir -p "$app/MacOS" "$app/Frameworks" "$data"
  cp build/handheld/handheld "$app/MacOS/Retrodex"
  cp "$repo/engine/handheld/macos/Info.plist" "$app/"
  for c in mgba:mgba_libretro melondsds:melondsds_libretro; do
    lipo -create "$(core "${c%%:*}-arm64" "${c##*:}")" "$(core "${c%%:*}-x86_64" "${c##*:}")" -output "$app/Frameworks/${c##*:}.dylib"
  done
  mkdir -p icon.iconset
  for s in 16 32 128 256 512; do
    sips -z $s $s "$repo/engine/macos/icon.png" --out icon.iconset/icon_${s}x${s}.png
    sips -z $((s*2)) $((s*2)) "$repo/engine/macos/icon.png" --out icon.iconset/icon_${s}x${s}@2x.png
  done >/dev/null
  iconutil -c icns icon.iconset -o "$data/icon.icns"
fi
font=$repo/engine/handheld/font
cp "$font/Silkscreen-Regular.ttf" "$data/font.ttf"
{
  echo "GBA and DS games in Retrodex are played by the programs below. Their exact"
  echo "sources are in handheld-src.tar.gz, next to the app on GitHub."
  for l in "mGBA:src/mgba/LICENSE" "melonDS DS:src/melondsds/LICENSE" "SDL:src/sdl/LICENSE.txt" "stb:src/stb/LICENSE" \
           "xdelta:src/xdelta/xdelta3/COPYING" "liblzma:src/xz/COPYING" "Silkscreen font:$font/OFL.txt"; do
    printf '\n\n======== %s ========\n\n' "${l%%:*}"; cat "${l#*:}"
  done
} >"$data/LICENSES.txt"
