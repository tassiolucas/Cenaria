#!/bin/bash
# Prova do chat pela tela, contra a API de mentira. Uso: chat.sh <godot> [print.png]
cd "$(dirname "$0")/.."
python3 -u tests/fake_claude.py 8899 & API=$!
trap 'kill $API' EXIT
sleep 1
xvfb-run -a -s "-screen 0 1400x1100x24" timeout 150 "$1" --path . --rendering-driver opengl3 --rendering-method gl_compatibility -- --lang pt --shot "${2:-/tmp/chat.png}" raffi chat http://127.0.0.1:8899 2>&1
