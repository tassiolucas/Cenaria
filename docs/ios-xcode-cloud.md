# iOS no Xcode Cloud

Os builds de iPad vão para o TestFlight pelo Xcode Cloud, que vem com 25 horas por mês na assinatura do Apple Developer Program.

## Como funciona
- `ios/` tem o esqueleto do projeto Xcode exportado pelo Godot (esquema compartilhado `Cenaria`). Os binários grandes (`*.xcframework`, `Cenaria.pck`) não ficam no Git.
- `ios/ci_scripts/ci_post_clone.sh` roda no Xcode Cloud antes de cada build: baixa o Godot 4.8 e os templates de iOS, compila o plugin de vídeo (`native/ios`) e exporta o projeto completo por cima do esqueleto. O número do build vem de `CI_BUILD_NUMBER`.
- A assinatura é automática e gerenciada pela Apple (time `98T4E2TVNR`, bundle `app.cenaria`).

## Configuração (uma vez, no Mac)
1. `git clone https://github.com/tassiolucas/cenaria` e abrir `ios/Cenaria.xcodeproj` no Xcode (15 ou mais novo). Arquivos em vermelho (frameworks) são esperados: o Xcode Cloud gera.
2. Xcode › Settings › Accounts: estar logado com a conta do time.
3. Product › Xcode Cloud › Create Workflow › produto **Cenaria** › Next.
4. Editar o workflow:
   - Start Conditions: Branch Changes em `main`.
   - Actions: **Archive** › iOS › Distribution Preparation: **TestFlight (Internal Testing Only)**.
   - Post-Actions: **TestFlight Internal Testing** com o seu grupo de testadores.
5. Grant Access ao GitHub quando pedir (repositório `tassiolucas/cenaria`).
6. Start Build. Depois disso, tudo pode ser feito no App Store Connect › Cenaria › Xcode Cloud.

## Se o esqueleto ficar desatualizado
Quando mudar algo estrutural no export do Godot (plugins, capacidades), regere o esqueleto:
`godot --headless --path app --export-release "iOS" ../ios/Cenaria.xcodeproj` e commite só `ios/Cenaria.xcodeproj`, `ios/Cenaria/` e `ios/PrivacyInfo.xcprivacy`.
