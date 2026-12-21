#!/usr/bin/env bash
# Compila o plugin de vídeo para iOS e empacota em xcframeworks para o addon do Godot.
# Roda no macOS (CI). Saída: app/addons/cenaria_video/bin/ios/
set -euo pipefail
cd "$(dirname "$0")"
GODOT_CPP_REF="${GODOT_CPP_REF:-godot-4.5-stable}"
if [ ! -d godot-cpp ]; then
  git clone --depth 1 --branch "$GODOT_CPP_REF" https://github.com/godotengine/godot-cpp godot-cpp
fi
OUT=../../app/addons/cenaria_video/bin/ios
mkdir -p "$OUT"
for target in template_debug template_release; do
  ${SCONS:-scons} platform=ios arch=arm64 ios_min_version=15.0 target=$target -j"$(sysctl -n hw.ncpu)"
  rm -rf "$OUT/libcenaria_video.ios.$target.xcframework" "$OUT/libgodot-cpp.ios.$target.xcframework"
  xcodebuild -create-xcframework -library "bin/libcenaria_video.ios.$target.a" -output "$OUT/libcenaria_video.ios.$target.xcframework"
  CPP_LIB=$(ls godot-cpp/bin/libgodot-cpp.ios.$target.arm64*.a | head -1)
  xcodebuild -create-xcframework -library "$CPP_LIB" -output "$OUT/libgodot-cpp.ios.$target.xcframework"
done
ls -la "$OUT"
