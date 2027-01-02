#!/bin/sh
# Xcode Cloud: roda logo depois do clone, antes do build.
# Baixa o Godot, compila o plugin de vídeo (GDExtension) e exporta o projeto Xcode atualizado
# por cima do esqueleto versionado em ios/ (que só existe para o Xcode Cloud achar o esquema "Cenaria").
set -eu

GODOT_VERSION="4.8"
REPO="${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/../.." && pwd)}"
WORK="${TMPDIR:-/tmp}/cenaria-ci"
mkdir -p "$WORK"
cd "$WORK"

echo "== Godot $GODOT_VERSION (macOS)"
URL=$(curl -s "https://api.github.com/repos/godotengine/godot/releases/tags/${GODOT_VERSION}-stable" | python3 -c "
import json, sys
assets = json.load(sys.stdin)['assets']
mac = [a['browser_download_url'] for a in assets
       if ('macos' in a['name'].lower() or 'osx' in a['name'].lower()) and a['name'].endswith('.zip')
       and 'mono' not in a['name'].lower() and 'template' not in a['name'].lower()]
print(mac[0])")
echo "$URL"
curl -sL -o godot.zip "$URL"
unzip -q -o godot.zip
APP=$(ls -d *.app | head -1)
GODOT="$WORK/$APP/Contents/MacOS/Godot"
"$GODOT" --version

echo "== Templates de exportação (só iOS)"
TPL="$HOME/Library/Application Support/Godot/export_templates/${GODOT_VERSION}.stable"
mkdir -p "$TPL"
curl -sL -o tpl.tpz "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_export_templates.tpz"
unzip -q -o tpl.tpz "templates/ios.zip" "templates/version.txt"
mv templates/ios.zip templates/version.txt "$TPL/"
rm -f tpl.tpz

echo "== Plugin de vídeo"
python3 -m pip install --user --quiet scons
SCONS="python3 -m SCons" "$REPO/native/ios/build_ios.sh"

echo "== Versão do build: ${CI_BUILD_NUMBER:-1}"
sed -i '' "s/^application\/version=\".*\"/application\/version=\"${CI_BUILD_NUMBER:-1}\"/" "$REPO/app/export_presets.cfg"

echo "== Exportar projeto Xcode pelo Godot"
"$GODOT" --headless --path "$REPO/app" --import >/dev/null 2>&1 || true
"$GODOT" --headless --path "$REPO/app" --export-release "iOS" "$REPO/ios/Cenaria.xcodeproj"
ls -la "$REPO/ios"
test -f "$REPO/ios/Cenaria.pck"

echo "== Frameworks da Apple usados pelo plugin de vídeo"
# O plugin é biblioteca estática: o que ele usa precisa ser ligado pelo app, e o Godot não inclui no projeto exportado.
# Mesma lista do OTHER_LDFLAGS em .github/workflows/ios-testflight.yml.
python3 - "$REPO/ios/Cenaria.xcodeproj/project.pbxproj" <<'PY'
import re, sys
path = sys.argv[1]
flags = "-framework Photos -framework Security -framework UniformTypeIdentifiers"
text = open(path, encoding="utf-8").read()
text, n = re.subn(r'(OTHER_LDFLAGS = "[^"\n]*?)\s*";', lambda m: m.group(1) + " " + flags + '";', text)
if n == 0:
    sys.exit("OTHER_LDFLAGS não encontrado no projeto exportado pelo Godot")
open(path, "w", encoding="utf-8").write(text)
print(f"frameworks ligados em {n} configurações")
PY
echo "== Pronto para o build"
