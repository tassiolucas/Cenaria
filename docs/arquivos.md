# Arquivos do Cenaria

Tudo fica na pasta de dados do app. No iPad ela aparece no app Arquivos em **No Meu iPad › Cenaria**
(o build do iOS liga `user_data/accessible_from_files_app` e `accessible_from_itunes_sharing`).

| Caminho | O que é |
| --- | --- |
| `projects/atual.json` | Projeto em uso. Salvo sozinho 1 s depois de cada mudança e quando o app vai para o fundo. |
| `Projetos/*.cenaria` | Cópias feitas pelo menu **Salvar cópia do projeto**. Um arquivo só, com tudo. |
| `Projetos/Copias automaticas/auto *.json` | Cópia do projeto em uso, feita a cada abertura do app, antes de ler o projeto, e antes de abrir outro arquivo. Guarda as 20 mais recentes e não repete se nada mudou. |
| `assets/` | Modelos `.glb` importados. |
| `Exportados/<projeto>_<data>_<hora>/` | Uma pasta por gravação: o vídeo (que também vai para a galeria), o roteiro de direção (`roteiro.md`, `direcao.json`), a câmera por quadro (`camera.txt`), os quadros de referência e, no pacote para a IA, `profundidade.mp4` e `mascaras.mp4`. Ver `direcao-ia.md`. |
| `take_*.mp4`, `filme_*.mp4` | Gravações feitas até o build 34. |
| `settings.cfg` | Configuração da IA, incluindo a chave da API. Ver issue #1 (mover para o Keychain). |

## Formato `.cenaria`

Um zip com `project.json` (o mesmo JSON do projeto em uso) e `assets/<arquivo>.glb` para cada modelo
que o projeto referencia. Ao abrir, o app valida o JSON antes de trocar o projeto e só extrai de
`assets/` arquivos `.glb`/`.gltf` de nome simples, sem sobrescrever modelo que já exista.

## Continuar em outro aparelho

O mesmo `.cenaria` abre no iPad, no Windows e no Android. No menu, **Exportar projeto…** grava o
arquivo onde você escolher (iCloud Drive, Google Drive, OneDrive, pendrive, Downloads) e
**Importar projeto…** traz de lá, guarda uma cópia na pasta `Projetos` e abre. Abrir um projeto entra
no histórico: Desfazer volta ao anterior.

No iPad o seletor de arquivos é do plugin nativo (`native/ios`); no Windows e no Android é o do Godot.
No Windows os arquivos do app ficam em `%APPDATA%\Godot\app_userdata\Cenaria`.

A chave da API, o modelo do chat e o conector ficam no aparelho e não vão dentro do arquivo.

## Regras

- A abertura do app nunca grava no projeto em uso. Se o arquivo não puder ser lido, o app avisa,
  abre um projeto novo e a cópia automática continua na pasta.
- Uma cópia automática nunca é gravada por cima de outra.
