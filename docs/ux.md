# Usabilidade do editor: referências e decisões

Revisão de 24/12/2026, a partir do teste do build 32 no iPad. Registra o que foi relatado, como
os editores de referência resolvem cada ponto e o que o Cenaria adotou no build 33.

## O que foi relatado

1. Falta pinça na linha do tempo para afastar (ver mais tempo).
2. Na vista da câmera, abrir os dedos afastava em vez de aproximar.
3. Não havia desfazer/refazer nem histórico; um erro na vista da câmera não tinha volta.
4. Era difícil mexer nos objetos da lista sem mover a câmera e estragar o enquadramento do keyframe.

Ao investigar o ponto 4 apareceu um defeito que agravava o problema: depois de mudar o tempo, o
primeiro gesto na vista da câmera levava a câmera de volta para onde ela estava antes (o controle
guardava a posição antiga). Corrigido: todo gesto parte de onde a câmera está agora.

## Como as referências resolvem

| Ponto | Referência | O que faz |
|---|---|---|
| Zoom da linha do tempo | Final Cut Pro para iPad | Abrir os dedos em qualquer lugar da linha do tempo aproxima; fechar afasta. |
| Zoom, rolagem e ajuste | Procreate Dreams | Pinça dá zoom, dois dedos rolam, pinça rápida mostra tudo, toque duplo aproxima. |
| Desfazer por gesto | Procreate, Procreate Dreams, Nomad Sculpt, Forger | Toque com 2 dedos desfaz, com 3 refaz; um aviso no alto diz o que foi desfeito. |
| Câmera que não anda sozinha | Blender | Na vista da câmera, navegar só move a câmera com "Lock Camera to View" ligado, por um botão de cadeado na própria vista. |
| Pilotar a câmera | Unreal Engine | "Pilot" é um modo explícito, com indicação na tela e botão para sair. |
| Ver o quadro enquanto arruma a cena | Unreal Engine | Ao selecionar uma câmera aparece uma miniatura do que ela vê, sobre a vista de trabalho. |
| Duas vistas com papéis claros | Storyboard Pro | Vista de palco para posicionar elementos e câmera; vista da câmera para ver o quadro final. |
| Ir até o objeto | Forger | Botão que enquadra na vista o objeto selecionado; o nome do selecionado fica visível. |
| Keyframe automático | CapCut | Depois do primeiro keyframe, mudar a propriedade em outro tempo cria o seguinte sozinho. |

Um relato de usuário do Unreal descreve o mesmo problema do ponto 4: ao pilotar a câmera é fácil
girá-la sem querer, e sem desfazer não há como voltar à orientação anterior.

## O que o Cenaria adotou (build 33)

**Desfazer e refazer**
- Botões no alto, ao lado do menu, e uma lista de histórico com o nome de cada passo.
- Toque rápido com 2 dedos desfaz e com 3 refaz, na área 3D e na linha do tempo.
- Cada gesto inteiro vira um passo. Um aviso mostra o que foi desfeito.
- Trocar de projeto (novo, exemplo) também entra no histórico.
- Com teclado: Cmd/Ctrl+Z, Shift+Cmd/Ctrl+Z, espaço toca o filme.

**Vista da câmera**
- A câmera fica parada por padrão. O controle "Os dedos movem: Objetos | Câmera" decide.
- Em Objetos: toque seleciona, setas/anéis e arrasto movem o objeto; a câmera não sai do lugar.
- Em Câmera: 1 dedo olha em volta, 2 dedos deslocam, abrir os dedos avança. Moldura laranja avisa.
- Escolher outro elemento na lista volta sozinho para Objetos.

**Vista livre**
- Monitor no canto com o que a câmera que grava vê, ao vivo, sem os auxiliares de edição.
- Botão Centralizar leva a vista até o selecionado (ou à cena toda).

**Linha do tempo**
- Pinça dá zoom ancorado entre os dedos; dois dedos rolam; toque duplo na régua mostra tudo.
- Dá para afastar além do filme inteiro, sobrando espaço para esticar e criar cenas.
- A escala não muda enquanto se arrasta: a borda da cena acompanha o dedo.
- Encostar o dedo não move mais o cursor; só toque ou arrasto.
- Bloco "+" depois da última cena cria a próxima.

**Lista de objetos**
- Rola arrastando, linhas mais altas, cadeado por linha, toque duplo centraliza.

## Mapa de gestos

| Onde | 1 dedo | 2 dedos | Toque |
|---|---|---|---|
| Vista livre | gira; no selecionado, move | arrasta e dá zoom | seleciona |
| Vista da câmera, Objetos | no selecionado, move | nada (câmera parada) | seleciona |
| Vista da câmera, Câmera | olha em volta | desloca; abrir avança | nada |
| Linha do tempo | cursor, cena, bordas, keyframes | zoom e rolagem | abre a cena; duplo na régua mostra tudo |
| Lista | rola | | seleciona; duplo centraliza |
| Qualquer das duas áreas | | | 2 dedos desfaz, 3 refaz |

## O que fica para depois

- #7 Assistente de plano: enquadramentos e movimentos de câmera prontos.
- #8 Vista de cima (planta) para marcar posições.
- #9 Painel de propriedades para o dedo: números que se ajustam arrastando.
- #10 Guias de composição na vista da câmera.
- #2 Miniaturas e transições na linha do filme.
- #3 Desenhar o caminho com dedo ou caneta.

## Perguntas em aberto

- **Pinça na vista da câmera:** hoje move a câmera (dolly). A alternativa é mudar a lente (zoom óptico).
- **Olhar em volta:** hoje a câmera vira para o lado do arrasto. A alternativa é a imagem seguir o dedo.
- **Toque de 3 dedos:** o iPadOS tem gestos próprios de 3 dedos; falta conferir no aparelho.

## Fontes

- Procreate Dreams, gestos: https://help.procreate.com/dreams/handbook/interface-and-gestures/gestures
- Final Cut Pro para iPad, zoom da linha do tempo: https://support.apple.com/en-us/guide/final-cut-pro-ipad/dev6563543db/1.1/ipados/16.0
- Blender, vista da câmera: https://docs.blender.org/manual/en/dev/editors/3dview/navigate/camera_view.html
- Unreal Engine, câmeras de cinema (miniatura e pilot): https://dev.epicgames.com/documentation/en-us/unreal-engine/cinematic-cameras-in-unreal-engine
- Unreal Engine, relato sobre girar a câmera pilotada sem querer: https://forums.unrealengine.com/t/321453
- Storyboard Pro, vista da câmera: https://docs.toonboom.com/help/storyboard-pro-7/storyboard/reference/views/camera-view.html
- Forger (Maxon), gestos: https://help.maxon.net/fgr/en-us/Content/html/userinteraction.html
- Nomad Sculpt, desfazer por toque: https://forum.nomadsculpt.com/t/apple-pencil-double-tap-undo/6773
