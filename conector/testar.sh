#!/bin/bash
# Abre o Cenaria com a porta local ligada e roda a prova do conector. Uso: testar.sh <godot> [pasta das fotos]
set -e
cd "$(dirname "$0")"
D=~/.local/share/godot/app_userdata/Cenaria
rm -f "$D/conector.json"
T=$(mktemp -d); cp -r server manifest.json test.mjs "$T"; cp ../app/data/claude_tools.json "$T/server/tools.json"; (cd "$T" && npm init -y > /dev/null && npm i --silent @modelcontextprotocol/sdk > /dev/null)
xvfb-run -a -s "-screen 0 1400x1100x24" "$1" --path ../app --rendering-driver opengl3 --rendering-method gl_compatibility -- --lang pt --conector raffi > "$T/app.log" 2>&1 &
APP=$!
trap 'pkill -P $APP 2>/dev/null || true; kill $APP 2>/dev/null || true' EXIT
for i in $(seq 1 60); do [ -s "$D/conector.json" ] && break; sleep 1; done
R=0; CENARIA_CONECTOR="$D/conector.json" timeout 240 node "$T/test.mjs" "$2" || R=$?
grep -A3 "SCRIPT ERROR" "$T/app.log" && R=1
stat -c "conector.json: permissões %a" "$D/conector.json"
exit $R
