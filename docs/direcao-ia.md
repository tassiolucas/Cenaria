# Direção para a IA de vídeo

O Cenaria grava um vídeo de previs e, junto com ele, tudo o que a cena 3D sabe sobre o filme.
A ideia é que a IA de vídeo não precise adivinhar nada: o que é cada forma, o que não existe,
que tamanho cada coisa tem no quadro, o que entrou e saiu de cena e em que instante cada ação acontece.

## De onde veio: o piloto do Colab (filme v11 do Raffi)

O filme v11 foi gerado a partir de uma animação de 13 s do Cenaria. O modelo recebeu só a
profundidade estimada do vídeo e a referência do personagem. Comparando quadro a quadro:

| O que saiu errado no filme | Por quê | O que o Cenaria manda agora |
| --- | --- | --- |
| O barco ganhou remos | O modelo completou a ideia de "barco a remo"; a caixa do previs não diz o que é nem o que não tem | Ficha do elemento: "o que é" e "nunca mostrar", que entram no roteiro e na lista negativa |
| O caranguejo do ombro quase não aparece | Não existe no previs e ninguém disse que ele fica o tempo todo | Ficha do Raffi. Prender um objeto no outro fica para a issue #12 |
| O peixe salta com o corpo reto | No previs o peixe é uma forma rígida num caminho; nada diz como o corpo se mexe | Comentário no keyframe do salto, com tempo e quadro exatos, mais o movimento calculado (sobe quanto, em quanto tempo) |
| No fim o Raffi vira plano médio e o peixe pula grande, colado no barco | A profundidade estimada é relativa: perde a escala | Tamanho de cada elemento em % da altura do quadro, posição em terços, distância em metros, plano do personagem; profundidade exata da cena 3D; câmera quadro a quadro |
| A ilha continua em quadro depois que a câmera passou por ela, com casa e pedras inventadas | O modelo "lembra" do que já desenhou e não sabe o que está em quadro | Quando cada elemento entra e sai de quadro; regra "só existe o que está no elenco"; máscaras por objeto |
| O arco troca de lado e aparece um segundo arco na aljava | Não há lado nem quantidade no vídeo | Posição do arco na tela (ele é um elemento); "nunca mostrar: segundo arco" |
| Aos 12,8 s o peixe ainda está no ar no previs e já sumiu no filme | O modelo não tem relógio | Linha do tempo com segundos e número do quadro, e um quadro de referência em cada comentário |

## Onde o diretor escreve

| Onde | No app | Vale para |
| --- | --- | --- |
| Comentário do keyframe | Botão **Comentar** (linha dos keyframes) | Aquele elemento, naquele instante. O keyframe fica azul e o texto aparece como legenda na vista quando o cursor passa por ele |
| Ficha do elemento: "o que é" e "nunca mostrar" | Mesmo painel do Comentar | O filme inteiro (fica no projeto, pelo id do elemento) |
| O que acontece na cena | Botão **Roteiro** | A cena |
| Estilo e regras do filme, "nunca mostrar no filme" | Botão **Roteiro** | O filme inteiro |

Comentar um instante sem keyframe cria um keyframe ali, com o elemento como está: serve de marcador.
Regravar a chave (mexer no objeto naquele instante) não apaga o comentário.

## O que o app calcula

A partir dos keyframes e do tamanho de cada elemento, sem depender da imagem:

- tempo em segundos e número do quadro de cada comentário e de cada cena, no tempo do filme (cenas cortadas e reordenadas incluídas);
- movimento da câmera em cada trecho: quanto avança, recua, desliza, sobe, gira, inclina e dá zoom;
- para cada elemento: em que trechos está em quadro, por onde entra e por onde sai;
- a cada meio segundo e em cada comentário: a caixa do elemento na tela, a altura em relação ao quadro, a distância até a câmera e, para personagens, o plano (geral, corpo inteiro, americano, médio, close) e se está de frente, de costas ou de perfil;
- movimento de cada elemento entre keyframes: distância, velocidade, se sobe ou desce, se chega perto da câmera, de onde para onde vai na tela, quanto gira;
- a câmera em cada quadro do vídeo (posição, rotação e campo de visão).

## A pasta exportada

Toda gravação cria `Exportados/<projeto>_<data>_<hora>/` na pasta do app (visível no app Arquivos):

| Arquivo | Conteúdo |
| --- | --- |
| `filme.mp4` ou `cena.mp4` | O vídeo de previs (também vai para a galeria) |
| `roteiro.md` | O roteiro em texto, para ler ou colar numa IA: como usar, estilo e regras, elenco, cada cena com câmera, o que está em quadro, movimentos e linha do tempo, quadros de referência e lista negativa |
| `direcao.json` | Os mesmos dados para programas (formato abaixo) |
| `camera.txt` | A câmera por quadro no formato RealEstate10K |
| `quadros/qNNNNN.jpg` | Quadro de referência no começo e no fim de cada cena e em cada keyframe comentado (NNNNN = número do quadro) |
| `profundidade.mp4` | Só no pacote para a IA: profundidade exata, quadro a quadro com o vídeo |
| `mascaras.mp4` | Só no pacote para a IA: uma cor chapada por elemento |

O menu Gravar tem "Filme inteiro" e "Só esta cena" (sem os guias) e os dois "Pacote para a IA" (com os guias,
que triplicam o tempo de gravação). O botão **Copiar roteiro**, no painel do Roteiro, põe o `roteiro.md`
na área de transferência sem gravar nada.

### `direcao.json` (formato `cenaria-direction`, versão 1)

- `conventions`: unidades e eixos. Metros, segundos, graus; Y para cima; a câmera olha para o próprio -Z; na tela, x 0 = esquerda, y 0 = alto; `box = [x, y, largura, altura]` de 0 a 1.
- `project`: nome, `style`, `never` (lista).
- `video`: arquivo, `fps`, `frames`, `duration`, largura, altura, formato.
- `cast`: um item por título de elemento: `kind`, `desc`, `never`, `animated`, `ids` e, no pacote, `mask_color`.
- `scenes[]`: `index`, `start`, `end`, `frames` [primeiro, último], `take_time`, `note`, e:
  - `camera`: título, `lens_mm`, `height_m`, `moves[]` (`from`, `to`, `forward_m`, `right_m`, `up_m`, `pan_left_deg`, `tilt_up_deg`, `roll_deg`, `lens_mm`, `types`);
  - `elements[]`: `in_frame` (trechos), `always`, `never_in_frame`, `enters[]`, `exits[]` (`t`, `frame`, `side`), `moves[]`;
  - `events[]`: os comentários: `t`, `frame`, `who`, `kind`, `note`, `framing`;
  - `beats[]`: os trechos entre um comentário e o próximo, com os comentários que valem em cada um (para prompt por trecho);
  - `samples[]`: a cada 0,5 s, os elementos à vista: `box`, `center`, `height`, `width`, `inside`, `cut`, `distance_m`, e `facing` e `shot` para personagens;
  - `stills[]`: os quadros de referência.
- `camera_track`: por quadro, `[x, y, z, qx, qy, qz, qw, fov_h_deg]`.
- `passes` (no pacote): `depth` (`near_m`, `far_m`, fórmula) e `masks` (legenda título → cor).
- `never_all`: a lista negativa do filme somada à de cada elemento.

### Profundidade

Cinza `v` de 0 a 1, branco perto e preto longe ou céu, em escala logarítmica:
`z = near_m × (far_m / near_m) ^ (1 − v)`, com `near_m` e `far_m` em `passes.depth`.
A escala logarítmica guarda a mesma precisão relativa de perto e de longe (cerca de 2% por nível em 8 bits),
então dá para converter para o que o modelo esperar. Para um ControlNet treinado com profundidade relativa
(MiDaS, Depth Anything), converta para disparidade normalizada por tomada: `d = 1 / z`, depois
`(d − d_min) / (d_max − d_min)`.

O shader mede uma vez como o renderizador trata a cor (se converte de linear para sRGB no fim) e compensa,
para o cinza gravado ser exatamente `v`. O resultado da medida vai em `passes.depth.srgb_undone_in_shader`.
Conferido nos dois renderizadores: o de compatibilidade (não converte) e o Forward Mobile, que é o do iPad
(converte; testado com Vulkan por software). No Metal do iPad a conta é a mesma, mas ainda não foi vista no aparelho.

### Máscaras

Uma cor por título de elemento, a mesma em todas as cenas, fundo preto. A compressão do vídeo borra as bordas:
classifique cada pixel pela cor mais próxima da legenda.

### `camera.txt`

Primeira linha: identificação do vídeo. Depois, uma linha por quadro:
`tempo_em_microssegundos fx fy cx cy 0 0` e a matriz 3×4 do mundo para a câmera, linha a linha,
na convenção OpenCV (x direita, y baixo, z frente). `fx` e `fy` estão em fração da largura e da altura.

## ZIP para a IA, por tomadas

No menu Gravar, **ZIP para a IA** gera `Exportados/<projeto>_<data>_<hora>.zip` com o filme dividido em tomadas
que o modelo consegue gerar de uma vez.

```
LEIA-ME.md            regras para a IA e lista das tomadas
pacote.json           índice: perfil, tamanho, referências, cores das máscaras e tomadas
referencias/          imagens anexadas às fichas (botão Comentar › Anexar referência)
tomadas/01/           previs.mp4, profundidade.mp4, mascaras.mp4, inicio.jpg, fim.jpg, prompt.md, tomada.json
filme/                previs.mp4 inteiro, roteiro.md, direcao.json, camera.txt
```

- Os modelos ficam em `app/data/model_profiles.json`: fps, grade de quadros (`grid_step * k + grid_offset`),
  mínimo e máximo de quadros e tamanho. Para outro modelo, acrescente um perfil.
- Cena maior que o máximo vira pedaços iguais; cenas curtas que seguem sem corte são juntadas.
- `join`: `start`, `cut` ou `continue`. `frames` é o que gerar; `use_frames`, o que aproveitar (o resto repete o último).
- `profundidade.mp4` aqui é **disparidade** (1/z, branco perto), normalizada por tomada com o perto e o longe
  medidos na imagem. Vai direto para um controle de profundidade. O "Pacote para a IA" continua com a escala logarítmica.

## Como usar no pipeline do Colab

1. Guia de profundidade: use `profundidade.mp4` convertido para disparidade, no lugar da profundidade estimada do vídeo.
2. Prompt: monte a partir do `roteiro.md` (estilo, elenco com as descrições, o que acontece na cena). Para modelos com prompt por trecho, use `scenes[].beats`.
3. Prompt negativo: `never_all`.
4. Primeiro e último quadro de cada trecho: redesenhe os `quadros/` com a bíblia do personagem e use como âncoras.
5. Modelos com controle de câmera: `camera.txt`.
6. Conferência depois de gerar: para cada amostra de `samples`, o elemento tem que estar dentro da `box`; nada fora do elenco pode aparecer; o que tem `exits` não pode aparecer depois do tempo de saída. As máscaras dão a silhueta exata para comparar.

## Limites conhecidos

- A caixa na tela é a caixa que envolve o elemento, não a silhueta; a silhueta está nas máscaras.
- O roteiro não sabe quando um elemento está escondido atrás de outro (issue #16). As máscaras mostram.
- O movimento é rígido: o app sabe que o peixe subiu 1,2 m, não que ele arqueou o corpo. Isso vai no comentário.
- Elementos com o mesmo título viram um item só no elenco. Dê nomes diferentes.
- O texto do roteiro sai no idioma do app. Os modelos de vídeo costumam seguir melhor prompts em inglês: peça à IA que escreve os prompts finais para traduzir.

## Esconder um elemento numa cena

O olho na lista (tecla H no computador) esconde o elemento só na cena aberta. Fica em `clip.hidden`
(lista de ids na cena da linha do filme, porque cenas cortadas dividem o mesmo take). O escondido some da
vista, da gravação, da profundidade, das máscaras e do roteiro daquela cena; animação, comentários e ficha
continuam guardados. Cena nova, duplicada ou cortada herda os escondidos da cena de origem. Câmeras não se escondem.

## Cenas contínuas

Uma cena criada com "depois desta", ou com o corte de uma cena em duas, continua a anterior sem corte (o ponto verde na divisa da linha do tempo). O começo dela acompanha o fim da outra: câmera, lente, posições, céu e luzes. Se a pessoa mexe nesse começo, a cena vira um corte, com aviso. Pelo conector ou pelo chat, a mudança é recusada, a menos que a IA torne a cena um corte antes (`editar_cena` com `continua = false`). "Emendar com a cena anterior", no menu **Cena**, refaz a emenda.

A prova `-- --shot x.png raffi transicao` grava o filme e confere os pixels na emenda e no fim. Ela roda no CI, e o instalador e o TestFlight só saem se passar.
