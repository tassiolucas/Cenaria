# Cenaria

Previs 3D em Godot para iPad e tablet Android: monte a cena com objetos gerados por IA no Blender, dirija câmera, luzes e personagens por caminhos e keyframes, grave os takes em vídeo e monte a sequência.

Plano completo: [Cenaria — plano do app](https://claude.ai/artifact/KFvRgVmmcUCXp2mJkxVGdr) · resumo em `docs/plano.md`.

## Estrutura
| Pasta | O que tem |
|---|---|
| `app/` | projeto Godot 4.8 (GDScript) |
| `app/scripts/core` | estado do projeto: cenas, takes, elementos, JSON versionado |
| `app/scripts/io` | importação genérica de `.glb` em tempo de execução |
| `app/scripts/scene` | câmera em caminho, lentes |
| `app/scripts/recording` | gravação quadro a quadro (nativo ou sequência de PNG) |
| `.github/workflows` | testes e builds: TestFlight (iPad), instalador (Windows) e APK (Android) |
| `app/i18n` | textos em português, inglês e espanhol |
| `native/ios`, `native/android` | plugins de vídeo (AVFoundation, MediaCodec) |
| `server/` | serviços do SpaceCloud (gateway, IA, Blender, ComfyUI) |

## Rodar
```bash
godot --path app                                    # abre o app
godot --headless --path app -s res://tests/run_tests.gd   # testes
godot --path app -- --record-test                   # grava 2 s de teste e fecha
```

Identificador nas lojas: `app.cenaria`.
