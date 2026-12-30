# Farias League 1.4.14

Jogo de futebol com carros, no estilo Rocket League, feito na Godot 4.8 para jogar em LAN com os amigos.
Uso privado, sem distribuição pública.

## Instalar e jogar

A versão 1.4.14 inclui o Porto de Ferro, a câmera de morte e o retrovisor. Para jogar no Porto de Ferro, selecione **Twisted Metal**. Todos os participantes da sala precisam da versão 1.4.14 ou mais recente.

| Sistema | Pacote | Instalação |
| --- | --- | --- |
| Windows x64 | [FariasLeague-1.4.14-Windows-x64.msi](instaladores/FariasLeague-1.4.14-Windows-x64.msi) | Baixe o arquivo pelo botão de download do GitHub, execute e abra Farias League pelo menu Iniciar. |
| Ubuntu, Debian e Linux Mint amd64 | [farias-league_1.4.14_amd64.deb](instaladores/farias-league_1.4.14_amd64.deb) | Na pasta do download, rode `sudo apt install ./farias-league_1.4.14_amd64.deb` e abra Farias League no menu de aplicativos. |

As [somas SHA-256](instaladores/SHA256SUMS) permitem conferir os arquivos baixados.
Para jogar em rede, escolha **Hospedar partida** em um computador e **Entrar** nos demais.

## Abrir o projeto na Godot

1. Abra a Godot 4.8. Na lista de projetos, clique em **Importar**, escolha o `project.godot` desta pasta e clique em **Importar e Editar** na primeira vez.
2. Aperte **F5** e escolha **Jogar contra bots**, **Treino**, **Hospedar partida** ou **Entrar**.

## Misto e Twisted Metal

Escolha o modo em **Jogar contra bots** ou, ao hospedar uma sala, nas setas de **Modo** no lobby. Na rede, é preciso ter pelo menos um jogador de cada lado.

| Modo | Como vencer | Versão mínima na sala |
| --- | --- | --- |
| Misto | Futebol com armas. Vence a equipe com mais gols. As eliminações só contam nas estatísticas individuais. | 1.4.10 |
| Twisted Metal | Combate sem bola. Cada adversário eliminado vale um ponto, por disparo ou por colisão em velocidade supersônica. Vence a equipe com mais eliminações em cinco minutos. | 1.4.11 |

No **Twisted Metal**, o empate leva à morte súbita. A primeira equipe a abrir vantagem vence. O radar gira com a frente do carro. Losangos indicam adversários, círculos indicam aliados e a borda aponta a direção dos carros distantes. Segure **Tab** para ver as eliminações e mortes de cada jogador.

Nos dois modos, os disparos seguem a frente do carro. As setas amarelas indicam um adversário na mira. Os tiros não causam dano aos aliados nem alteram o movimento da bola no Misto.

| Arma | Teclado | Controle | Efeito |
| --- | --- | --- | --- |
| Metralhadora | Segure F | Segure L3 | 8 de dano por acerto, até 10 tiros por segundo |
| Bazuca | G | R3 | A bombinha causa até 60 de dano em área. Recarga de 5 segundos |

Cada carro tem 100 de vida. Quando a vida acaba, o carro reaparece após 3 segundos com a vida cheia e 1,5 segundo de proteção.

## Bots e replay

- A **câmera de morte** mostra o ataque que destruiu seu carro, com o nome do adversário e o impacto em câmera lenta. Pressione **F** ou **L3** para voltar à visão ao vivo. Se já estiver atirando, solte e aperte de novo. A partida continua e seu carro retorna após os mesmos três segundos. O replay de gol tem prioridade.
- **Jogar contra bots**: partida de 5 minutos offline, 1x1, 2x2 ou 3x3, com bots parceiros e adversários. Fácil: sem boost e mais lento. Médio: boost, flip no kickoff, pula em bola alta. Difícil: também dá flip no chute.
- No gol, a explosão empurra os carros perto da bola para longe e para cima (força em `RL.GOAL_BLAST_*` em rl_const.gd).
- Depois de cada gol aparece o **replay** (câmera lenta no chute). O **botão direito do mouse** (ou A no controle) vota para pular: o replay é pulado para todos quando mais da metade dos jogadores vota (2 de 2, 2 de 3, 3 de 4). No offline um clique basta. Durante o replay o telão da arena volta ao placar de antes do gol; o placar no topo da tela não muda.
- Teste automático dos bots: `godot --headless --path . --script res://tools/tests/bot_test.gd`

## Pontuação e placar

- Gol 100, assistência 25 (toque de um parceiro até 5 s antes), chute a gol 25, defesa 50, grande defesa 100 (bola entraria em menos de 0,45 s), demolição de adversário 10. Regras em `scripts/match_sim.gd` (`POINTS`).
- **TAB** (ou Back no controle) mostra o placar durante a partida. No fim aparece a tela de encerramento com o MVP e os botões Jogar de novo / Sair para o menu.
- Os telões atrás dos gols mostram placar e relógio.

## Modo "Quem toma gol sai" (3 jogadores)

- 1x1 com um de fora assistindo. Os dois que começam são sorteados, e **Jogar de novo** sorteia outra vez.
- Quem marca continua em campo; quem toma o gol troca com quem está de fora, que entra com a cor de quem saiu.
- O gol é do jogador, não do time, e continua com ele enquanto está de fora. Ganha o primeiro a fazer 5. Não tem tempo limite.
- Gol contra vale para o adversário, e quem tomou sai do mesmo jeito.
- Quem está de fora vê a partida pela câmera de um dos dois; o **botão direito** (ou A) troca de carro.
- O host escolhe no **lobby**, nas setas ao lado de "MODO". Só libera com exatamente 3 jogadores.
- Se alguém sair no meio, os outros dois continuam no 1x1, sem troca.
- Regras em `scripts/match_sim.gd` (`winner_stays`, `STAYS_GOALS`). Teste: `godot --headless --path . --script res://tools/tests/winner_stays_test.gd`

## Mapas

- **Porto de Ferro** é exclusivo do **Twisted Metal**. O pátio de 116 × 144 m não tem bola nem goleiras. Use as 12 pilhas de contêineres como cobertura contra tiros e explosões. São 10 boosts grandes e 44 pequenos. No radar, as barras cinza indicam os obstáculos e os pontos amarelos mostram os boosts grandes disponíveis.
- Escolha **Twisted Metal → Porto de Ferro** ao jogar contra bots ou nas setas do lobby. Na rede, todos precisam da versão **1.4.14** ou mais recente para jogar no porto. Ao voltar para o treino ou um modo com bola, o jogo recupera a última arena com gols.
- **Distrito 13** é uma arena urbana ao anoitecer. Tem asfalto molhado, faixas de trânsito, viaduto, posto e prédios em chamas. No Misto e no Futebol, os gols ficam nas entradas das garagens. No Twisted Metal, elas servem de abrigo.
- A trilha instrumental **Contramão** e os sons da cidade tocam durante as partidas no Distrito 13 e no Porto de Ferro. Em **Configurações → Áudio e vídeo → Música**, ajuste só a trilha. Em zero, você ainda ouve o motor, o combate e o ambiente.
- **Farias Arena** é o estádio coberto e **Champions Field** fica a céu aberto. Esses dois mapas e o Distrito 13 usam as mesmas dimensões, colisões e posições de boost.
- As paredes são de vidro limpo e o teto não tem grade. Anéis de luz aparecem na parede ou no teto quando a bola ou o seu carro chegam perto e fecham no ponto de contato.
- Em rede, o anfitrião escolhe o mapa nas setas do lobby e todos veem a troca na hora. Contra bots, a escolha de um mapa com gols vale também para o treino.
- Para ver e ouvir o Distrito 13 em rede, cada jogador precisa da versão 1.4.12 ou mais recente. Versões anteriores mostram a Farias Arena.
- O Champions Field é feito de "Champions Field - Rocket League Stadium", de Prabhu Ram (https://sketchfab.com/virtualmakes), licença CC-BY-4.0, com o campo trocado pelo do jogo, cores novas e só as partes que dá para ver de dentro da arena.
- `scripts/port_layout.gd` define limites, obstáculos, largadas e boosts do porto. Os testes `port_test.gd` e `port_bot_test.gd` ficam em `tools/tests`.
- `scripts/maps.gd` lista os mapas. `scripts/district_stadium.gd` monta o Distrito 13. `scripts/champions_stadium.gd` monta o Champions Field com os arquivos gerados por `tools/maps/make_champions.py`. Para testar, execute `godot --headless --path . --script res://tools/tests/map_test.gd`.

## Controles

| Ação | Controle de Xbox | Teclado + mouse |
|---|---|---|
| Acelerar / ré | RT / LT | W / S |
| Direção | Analógico esquerdo | A / D |
| Pulo | A | Botão direito do mouse |
| Boost | B | Botão esquerdo do mouse |
| Powerslide / air roll | X | Shift esquerdo |
| Air roll esq. / dir. | LB / RB | Q / E |
| Ball cam | Y | Espaço |
| Olhar em volta | Analógico direito | Mouse |
| Retrovisor | – | Segure o botão do meio do mouse e solte para voltar |
| Pular a câmera de morte | L3 | F |
| Novo kickoff (treino) / jogar de novo no fim | View | R |
| Mostrar a hitbox | – | F1 |
| Física, FPS, resolução 3D, tempo de GPU e intervalos da rede | – | F3 |
| Menu de pausa (soltar o mouse) | Start | Esc |

Para girar a câmera sem limite de voltas, mova o mouse ou mantenha o analógico direito para um dos lados.
Ao soltar, ela volta pelo caminho mais curto. A velocidade do analógico segue a opção **Velocidade de giro**.

## Como adicionar skins

Já vêm no jogo: **Octane**, **Corsa Wind** (branco), **Fox** (prata) e **C4** (preto). Os três carros de rua foram alargados para a proporção da hitbox do Octane, e a capa dos retrovisores fica na cor do time.
Também vêm **Relampago McQueen**, **Mate**, **BYD Dolphin Mini** e **Maquina Misterio**, feitos dos modelos que o Mateus mandou
(scripts em `tools/skins/`). Eles não têm parte pintada com a cor do time.

Crédito: a Máquina Mistério é "the Mystery Machine scooby doo van", de zairiq-zairiq-123-pixar-cars-bfdi
(https://sketchfab.com/3d-models/the-mystery-machine-scooby-doo-van-4495fab966d34d98be6b889295ef25cf), licença CC-BY-4.0, com
as rodas separadas e as proporções ajustadas.


1. No menu, clique em **Abrir pasta de skins** (no jogo exportado é a pasta `skins` ao lado do `FariasLeague.exe`).
2. Coloque o arquivo `.glb` do carro lá dentro e clique em **Recarregar**. Ele aparece na garagem, girando.
3. Todo carro usa a hitbox do Octane; o modelo é só visual. O jogo escala e alinha sozinho.
   - Funciona melhor com o carro de frente para -Z (no Blender: de frente para +Y).
   - Materiais com "paint" no nome recebem a cor do time.
   - Rodas com os nomes WheelFL, WheelFR, WheelBL e WheelBR giram e esterçam (podem ser objetos ou ossos).
   - Se o modelo tiver animações chamadas `Idle` (parado), `Drive` (andando) e `Jump` (pulo), o jogo toca cada uma na hora certa.
4. Se o carro aparecer de ré, de lado ou num tamanho estranho, crie um arquivo de texto com o mesmo nome e
   extensão `.cfg` (ex.: `meucarro.cfg`) ao lado do `.glb`:

```
[skin]
girar = 180     ; graus em volta do eixo vertical
escala = 1.0    ; tamanho extra
altura = 0      ; sobe/desce em uu
```

Na garagem também se escolhe o **propulsor**: fogo ou fumaça. Os dois saem só das laterais, atrás das rodas de trás, e todos na partida veem a escolha de cada um.

Cada jogador escolhe a própria skin na garagem ou no lobby. Os amigos precisam ter o mesmo `.glb` na pasta deles
para ver a sua skin; quem não tiver vê um Octane.

## Configurações

No menu ou na pausa (Esc): câmera (FOV, distância, altura, ângulo, rigidez, giro, transição, ball cam), sensibilidade
do mouse e do analógico, zona morta, inverter eixo, volumes, qualidade gráfica, tela cheia e V-Sync. O botão "Voltar ao padrão do
Rocket League" restaura a câmera padrão do RL.

### Qualidade gráfica (o jogo está travando)

Em **Configurações > Áudio e vídeo**, escolha **Baixa**, **Média** ou **Alta**. Dá para mudar durante a partida
com Esc. A física é igual para todos. A primeira execução começa em Baixa com vídeo integrado e Média com placa dedicada.

- **Baixa** usa até 70% da resolução em cada eixo, sem sombras ou brilho. Mantém o carro local detalhado e simplifica os distantes.
- **Média** usa até 90% por eixo, suavização FXAA, sombras mais leves e 70% da torcida.
- **Alta** mantém a resolução nativa, a torcida completa, o vidro e os feixes de luz. Usa FXAA para suavizar as
  bordas e concentra as sombras em uma área mais próxima. Detalhes distantes podem ficar um pouco menos definidos.

**Reduzir gráficos automaticamente se a partida ficar lenta** vem ligado. Cada PC mede os próprios quadros em
intervalos de dois segundos. Se o FPS ficar baixo ou houver travadas frequentes, o jogo reduz a qualidade em etapas.
Na Baixa, pode diminuir a resolução do 3D e recuperá-la quando sobrar desempenho. O placar e os menus continuam nítidos.
A escolha original volta ao sair da partida. Desmarque a opção para manter um nível fixo.

Para diagnosticar uma travada, ligue **F3** antes de jogar e deixe o painel aberto. A cada dois segundos ele mostra
o quadro mais demorado e, quando disponível, o maior tempo gasto pela GPU para desenhar um quadro. Os dois máximos
podem vir de quadros diferentes. A 60 FPS, cada quadro tem cerca de 16,7 ms. Se a GPU passa desse tempo com frequência,
experimente a qualidade Média. Se os carros saltarem com a imagem fluida, confira o intervalo entre pacotes do anfitrião
no PC de quem entrou pela rede. Uma pausa do próprio PC também pode atrasar a leitura dos pacotes.

Na primeira abertura de cada modelo, o jogo calcula as versões simplificadas dos carros vistos de longe.
Os índices desses modelos ficam no cache local em `user://skin_lods` (até 64 MiB ou 48 arquivos). Cada PC
cria o próprio cache. O jogo recalcula os dados se o modelo ou o motor mudar ou se detectar um arquivo danificado.

## Sons

Os sons ficam em `assets/sounds/` (os que o Mateus mandou, renomeados; o `boost` é o `nitro_car`; `ball_hit` e `bounce` tiveram o silêncio do começo cortado): `ball_hit`, `bounce`, `boost`, `brake`,
`countdown`, `crowd`, `engine`, `explosion`, `what_a_save`. Os volumes foram medidos e ajustados no código
(o freio começa baixo e aumenta conforme o quanto se freia; o boost e o motor repetem em loop; a torcida fica baixa ao
fundo e explode no gol; "What a save!" toca quando alguém defende uma bola que ia entrar). Os sons que não têm arquivo
(pulo, flip, pads, batida entre carros, apito) são gerados pelo jogo. Para trocar qualquer um, coloque um `.wav`
(PCM 16 bits), `.ogg` ou `.mp3` com o mesmo nome nessa pasta.

## Atualizar pela rede

Se a instalação usar outra chave de assinatura, feche o jogo e instale o pacote completo uma vez.
Copie as skins personalizadas para a nova pasta `skins`.

Nas próximas versões, deixe o jogo novo e assinado aberto em um PC. Nos demais, clique em **Verificar atualizações**
e depois em **Reabrir jogo**. Quem atualizou também passa a oferecer a nova versão na rede.

- Quem tem a versão nova precisa estar com o jogo aberto, na mesma rede. Se a busca não achar, digite o IP dessa pessoa.
- Só entram versões assinadas com a chave privada do projeto e com o SHA-256 certo.
- A atualização fica em `user://updates` (no Windows, `%APPDATA%\Godot\app_userdata\Farias League\updates`). O jogo
  instalado não é alterado: se a atualização estragar ou travar 3 vezes ao abrir, ele volta sozinho para a versão instalada.
- Vão junto as skins oficiais que faltarem. Skins que cada um colocou na própria pasta não são enviadas.

## Publicar a próxima versão

1. Aumente o número em `version.json`. A rede só oferece versões mais novas.
2. Exporte e assine (próxima seção) e abra essa versão em um PC da rede. Os outros clicam em **Verificar atualizações**.

Mudanças na base do jogo (`project.godot`, `scripts/boot.gd` ou versão da Godot) exigem outra instalação completa.

## Gerar o executável para os amigos

1. Use a Godot 4.8 estável com os modelos de exportação do Windows instalados pelo editor.
2. No PC que gera as versões, mantenha `Assinatura-FariasLeague\farias-league.key` na pasta acima do projeto.
   O [backup protegido](assinatura/farias-league.key.enc) usa PKCS#8 criptografado. Guarde a senha separadamente.
   A [chave pública](assinatura/farias-league.pub) corresponde à de `scripts/boot.gd`. A chave privada aberta deve ficar fora do Git.
   Se precisar restaurar o arquivo, execute `python tools/export/restaurar_chave.py` com o pacote Python `cryptography` instalado.
3. Execute `tools\export\export_windows.ps1` com o PowerShell. Ele procura a Godot em Downloads e em `C:\Godot`.
   Por padrão, a exportação gera a pasta do jogo sem compactá-la. Use `-GerarZip` apenas se precisar do pacote portátil.
   Para outros caminhos, use os parâmetros `-Godot` (executável de console) e `-Chave` (arquivo de assinatura).
4. Abra `build\FariasLeague\FariasLeague.exe` para oferecer a versão na rede. Mantenha `FariasLeague.pck`, `atualizacao.json`
   e `skins` junto do executável.
5. Para criar o MSI no Windows, rode `python tools/export/build_windows_msi.py` com CPython 3.12 x64.
6. Para gerar o DEB com a mesma base da Godot, use `python tools/export/export_linux.py --base instaladores/farias-league_1.4.14_amd64.deb` com Python 3.10+ e `cryptography`.

No Linux o jogo é o mesmo `.pck`, com o nome do executável (`farias-league.x86_64` e `farias-league.pck`), mais o mesmo `atualizacao.json`.

## Como hospedar uma partida (LAN)

1. Quem hospeda: no menu, **Hospedar partida**. O lobby mostra o seu IP (ex.: 192.168.1.5).
2. Na primeira vez o Windows pergunta sobre o firewall: marque **Redes privadas** e clique em **Permitir acesso**.
3. Os amigos: no menu a partida aparece sozinha na lista (clique duas vezes). Se não aparecer, digitem o IP do host e cliquem em **Entrar**.
4. No lobby cada um escolhe o time (até 2 por time) e a skin. O host pode clicar em **Embaralhar times** para sortear os times (todos veem a tela "Embaralhando" e o mesmo resultado) e depois clica em **Iniciar partida**.
5. No jogo, Esc abre o menu. O host pode **Voltar todos ao lobby**; quando a partida acaba o host aperta R para jogar de novo.

Portas usadas: UDP 7777 (jogo), UDP 7778 (descoberta automática) e UDP e TCP 7779 (atualização pela rede). Todos precisam estar na mesma rede.

## Para quem mantém o projeto

- Constantes de física: `scripts/rl_const.gd` (valores do RocketSim em uu nos comentários, convertidos para metros).
- Física do carro: `scripts/car_physics.gd`. Forma da arena para a física: `scripts/arena_sdf.gd`.
- A arena é gerada por `tools/blender/make_arena.py` com as mesmas medidas da física.
- Rede: `scripts/net.gd` (autoload Net, lobby e tráfego) e `scripts/game.gd` (host autoritativo, predição do próprio carro, interpolação dos outros).
- Atualização pela rede: `scripts/boot.gd` (autoload Boot, carrega a versão baixada), `scripts/updater.gd` (autoload Updater, servidor e download) e `tools/export/sign_update.gd` (assinatura). Teste no jogo exportado: `FariasLeague.exe -- --updatetest <ip>`.
- Teste local de rede (duas janelas): `godot --path . -- --autohost 2 --drive` e `godot --path . -- --autojoin 127.0.0.1 --drive`.
- Teste do sorteio dos times: `godot --headless --path . --script res://tools/tests/shuffle_test.gd`.
- Teste automático da física: `godot --headless --path . --script res://tools/tests/physics_test.gd`.
- Telas do menu em vários tamanhos de janela (precisa de tela; no Linux, use `xvfb-run`): `godot --path . --script res://tools/tests/menu_size_test.gd`. As telas são desenhadas para 1600x900 e acompanham a janela (`settings.gd`).
