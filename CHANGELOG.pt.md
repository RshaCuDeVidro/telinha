# Changelog

<sub>[🇺🇸 English](CHANGELOG.md) · [🇧🇷 Português](CHANGELOG.pt.md)</sub>

## 3.11.4

Correção das transmissões que congelavam e iam a 0 q/s por vários segundos, de novo e de novo, até voltar — problema que entrou na 3.11.2. Mesmo protocolo (7); o servidor não precisa atualizar (atualizar também conserta o sentido quem-transmite→servidor).

### Destaques

- 📺 **A transmissão não fica mais congelando a cada ~70 s**: desde a 3.11.2, quando o caminho UDP caía (um soluço do Wi-Fi) o cliente o largava por 60 s e ignorava tudo nesse tempo — mas o outro lado continuava mandando e numerando os quadros. Na volta, aquele buraco de quadros numerados era contado como centenas de mensagens perdidas de uma vez, o que estourava na hora a regra de "5 perdas em 10 s" e derrubava o UDP de novo ~10 s depois, pra sempre: a imagem congelava por vários segundos a cada ~70 s enquanto o vídeo se arrastava pelo TCP. Agora cada canal simplesmente recomeça a contagem no primeiro quadro que chega depois do caminho voltar.

<!-- detalhes -->

### Todas as mudanças

- **UDP** (`udp.zig`, `server.zig`): `RxChan.resync` — o `dropPending()` marca todo canal de recepção pra ressincronizar; a próxima mensagem em ordem (ou mais nova) que chega avança o `next` até ela, em vez de tratar o buraco como perda. O caminho "UDP parou de responder" do servidor agora chama `dropPending()` (não só `dropSent()`), então o sentido quem-transmite→servidor se recupera do mesmo jeito. Teste unitário (o buraco contava como 30 perdidas; agora 0, e perda de verdade depois continua contando) e teste de QA `udp_religado_fica_de_pe` (um proxy engole 0,5 s de UDP; o link tem que ficar de pé na volta).

## 3.11.3

Correção do travamento/crash ao fechar o app no Windows e melhorias na visibilidade e ação do aviso de atualização na tela inicial. Mesmo protocolo (7); o servidor não precisa atualizar.

### Destaques

- 🪟 **Fechamento limpo no Windows (sem travar nem crashar)**: o loop principal agora sai imediatamente ao clicar no X; o encerramento do microfone (WASAPI) roda fora da thread da interface pra não travar com fones USB/Bluetooth; a captura de áudio por programa usa prazo limitado em vez de espera infinita; reiniciar após atualizar para a transmissão/câmera na hora e encerra o processo antigo sem deixá-lo em segundo plano; e o encerramento pula a desmontagem de OpenGL/GLFW/ImGui logo antes do `hardExit`, evitando crash em drivers NVIDIA/OpenGL.
- 🔄 **Atualização mais visível e direta na tela inicial**: o banner da tela de login agora traz botões diretos de **Atualizar**, progresso do download e **Reiniciar** (além de **Ver**); builds locais também apontam pro repositório padrão; a checagem acorda a interface assim que termina e tenta de novo em 2 min em caso de falha (ou 15 min se já estiver atualizada); e as Configurações ganharam o botão **Procurar agora**.

<!-- detalhes -->

### Todas as mudanças

- **Encerramento no Windows** (`main.zig`, `ui.zig`, `audio_proc_win.c`): checa `glfwWindowShouldClose` logo após `glfwWaitEventsTimeout`/`glfwPollEvents`; inicia `exitDeadline` (2,5 s) antes de esconder a janela e pula `ImGui_ImplOpenGL3_Shutdown`/`ImGui_ImplGlfw_Shutdown`/`igDestroyContext`, `closePips`, `freeViewGpu`, `gl.delete` e `toggleFullscreen` ao sair (`App.exiting`); `stopMic` fecha `voice.Mic` e solta `Client` numa thread solta (`mic-close`); `proc_loop_open` (5 s) e `proc_loop_close` (2 s) usam espera com prazo em vez de `INFINITE`.
- **Atualizações** (`build.zig`, `update.zig`, `ui.zig`, `i18n.zig`): `-Drepo` agora tem padrão `"RshaCuDeVidro/telinha"` (ainda desativável com `-Drepo=""`); `update.on_change` chama `wakeUi` em todas as transições de estado; `recheckIfStale` usa 2 min após `.failed` e 15 min após `.current`; `drawUpdateBanner` mostra estado/progresso e ações diretas (`Atualizar`, `Reiniciar`, `Tentar`, `Ver`); `settingsGeneral` adiciona o botão `Procurar agora`.

## 3.11.2

Correções de travamento no fallback UDP → TCP e captura de VoIP (como o voice chat do LoL) no Windows. Mesmo protocolo (7); atualizar o servidor também ativa o desligamento imediato do UDP via `bye` e o destravamento mais rápido do `draining`.

### Destaques

- 📡 **Fallback UDP → TCP funciona de verdade**: quando o UDP perdia muitas mensagens e o cliente voltava pro TCP por 60 s, ele ainda respondia NACKs pelo socket UDP, o que mantinha o servidor achando que o UDP estava vivo e continuando a mandar vídeo pelo caminho quebrado. Agora o cliente avisa o servidor (`bye`), limpa pendências e silencia o UDP de verdade durante o molho.
- 🧊 **Menos congelamentos ao perder quadro no UDP**: no servidor, a espera de drenagem (`draining`) de um espectador no UDP agora usa prazo de 500 ms em vez de 3 s (quadro perdido no UDP nunca recebe ACK).
- 🎙️ **Voice chat do LoL e outros VoIPs no áudio do Windows**: a lista e a captura de áudio por programa agora enxergam também o dispositivo de comunicação padrão (`eCommunications`), priorizam sessões ativas com o mesmo nome e não bloqueiam mais processos pai (como `RiotClientServices`/`LeagueClient` sobre `League of Legends`) ao usar exclusões de áudio.

<!-- detalhes -->

### Todas as mudanças

- **UDP** (`udp.zig`, `client.zig`, `server.zig`): novo pacote `P.bye` / `Event.bye` e `Endpoint.dropPending()`; ao desligar o UDP por perda excessiva, o cliente envia `bye`, limpa envio/recepção pendentes e ignora pacotes/ticks durante o período de molho (`udp_off_until`), zerando `lost_mark` ao reconectar. O servidor desativa o UDP imediatamente ao receber `bye` (compatível com clientes/servidores antigos). `Flow.drained` usa limite de `500 ms` no UDP (`3 s` no TCP). Teste unitário para `sendBye` e `dropPending`.
- **Áudio no Windows** (`audio_apps_win.c`): `list_sessions` enumera `eConsole` e `eCommunications` (sem duplicar quando apontam pro mesmo dispositivo) e prefere PID com `AudioSessionStateActive` na deduplicação por nome. `audio_mix_pids` agora só bloqueia ancestrais do próprio `telinha` ou de apps excluídos, e remove filhos já cobertos por um ancestral seguro (capturando VoIP do processo pai + som do jogo sem duplicar).

## 3.11.1

Correções que saíram das logs de 08/12: transmissão presa em 0 q/s, janela que congelava por segundos e mod de jogo rodando dentro do telinha. Mesmo protocolo (7); o servidor não precisa atualizar.

### Destaques

- 📺 **Transmissão não fica mais presa em 0 q/s**: se o UDP perdia os últimos quadros de uma rajada (um soluço de menos de um segundo no Wi-Fi já basta), o servidor nem sabia que eles existiam e nunca confirmava. Quem transmitia achava que era congestionamento pra sempre, pulava todo quadro, e quem assistia ficava com a imagem parada até a transmissão parar e começar de novo. Agora esses quadros são dados como perdidos em 2 s e a transmissão volta de um quadro-chave.
- 🧊 **A janela não congela mais com o log ligado**: cada linha do log ia direto pro disco, na thread de quem escreveu; quando o Windows segurava a escrita (antivírus, disco ocupado), a interface travava até 12 s (e a captura podia parar junto). Agora o log tem uma thread só dele. Salas que coletam logs ligam o log pra todo mundo, então isso pegava qualquer um nelas.
- 🛡️ **DLL só da pasta do sistema**: o Windows procurava as DLLs do sistema (dwmapi.dll, d3d11.dll, xinput...) primeiro do lado do telinha.exe, e um mod de jogo largado na mesma pasta (o UE4SS, numa das logs) rodava dentro do telinha, ocupando 8 núcleos por 30 s. Agora elas vêm só da pasta do sistema.

<!-- detalhes -->

### Todas as mudanças

- **Transmissão** (`sharer.zig`, `proto.zig`, `client.zig`): `AckWindow.forgetLost`: quadro sem confirmação há 2 s (6 s com um quadro-chave a caminho) depois de um ping mandado depois dele já ter voltado foi perdido no UDP; a janela é esquecida e a transmissão recomeça num IDR. Pulando quadro, o log mostra o congestionamento e a taxa de agora (mostrava os de quando saiu o último quadro), e uma linha diz por que nada saiu do encoder em 3 s. Gancho de teste `TELINHA_UDP_APAGAO=s/ms` (todo o UDP de saída some por ms milissegundos, s segundos depois de abrir).
- **Log de depuração** (`debugsys.c`, `debuglog.zig`): a saída de erro vai prum cano de 1 MB que a thread "log" grava no arquivo; ligar e desligar o log só troca pra onde ela grava (antes o handle mudava, e o Zig, que no Windows guarda o handle da saída de erro na primeira linha, podia ficar escrevendo num handle fechado). O log é esvaziado antes de mandar, ao fechar e ao cair. A amostra de CPU e memória (no Windows, uma foto de todas as threads do sistema: ~85 ms a cada 2 s num Xeon de 28 núcleos) saiu da interface pra uma thread curta, que escreve a linha "cpu". No Linux, o app reiniciado depois de atualizar volta pra saída de erro de antes.
- **Windows** (`dllpath_win.c`): as importações do executável usam `DependentLoadFlags = LOAD_LIBRARY_SEARCH_SYSTEM32` (Windows 10 1607+), e o `SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32)` no começo cobre as DLLs carregadas pelo nome depois (GLFW, Media Foundation, NVENC).
- **Testes**: unidade do `forgetLost`; QA `transmissao_volta_do_apagao` (na 3.11.0: 0 quadros por 12 s depois de 0,8 s sem UDP).

## 3.11.0

Layout novo de ponta a ponta, no jeito que todo mundo já conhece (vídeo no meio, controles com nome embaixo, chat e pessoas num painel do lado), com cores novas: o tema **Husky**. Temas em arquivo, mais fácil de ler e de atualizar. Mesmo protocolo (7); atualize o servidor também: ele ganha o `--versao-minima`, avisa quem está com o app atrasado e troca chat e call com um pedido só.

### Destaques

- 🧭 **A sala reorganizada**: as telas no meio; embaixo, a barra de controles com o **nome embaixo de cada botão** (Microfone, Ouvir, Câmera, Compartilhar tela, Chat, Pessoas, Sair); do lado, um painel que **abre e fecha deslizando**, com as abas **Chat** e **Pessoas** (quem está ao vivo, com o botão **Assistir**, e quem está no canal); em cima, a sala (clique: o menu dela), os **canais em abas** e o Convidar. Assistindo, uma barra diz o que está passando, com Grade/Destaque, Assistir todas, Parar de assistir e Cinema.
- 🗂️ **Canal é uma coisa só**: clicar numa aba leva pro chat, pra voz e pras telas de lá de uma vez (antes, chat e call eram separados e quem chegava ficava "fora da call" sem ver nada). Clique direito na aba: só ler o chat, sair da call.
- 🐺 **Tema Husky, o padrão novo**: grafite frio com o azul-gelo e o âmbar dos olhos do husky, tudo chapado, sem degradê nem brilho. Quem estava no pwnd sem nunca ter escolhido passa pro Husky; os outros temas continuam lá.
- 👋 **Tour na primeira vez e ajuda**: na primeira sala, cinco passos mostram onde fica cada coisa; o **?** (ou F1) explica tudo de novo, com os atalhos.
- 🎞️ **Animações que param sozinhas**: o painel desliza, a linha da aba anda até a aba nova, as janelas aparecem subindo, a sala entra subindo um pouco. Parado, nada redesenha (Reduzir movimento e o modo econômico desligam).
- 🏠 **Salas recentes**: embaixo do cartão da tela inicial, as salas em que você entrou; um clique entra de novo.
- 📁 **Temas são arquivos `.kdl`**: 10 embutidos e os seus na pasta `temas`. **Criar o meu a partir deste** escreve o tema de agora num arquivo; salvou, o telinha aplica na hora. Guia em docs/THEMES.pt.md.
- 👓 **Mais fácil de ler**: a Atkinson Hyperlegible (feita pra baixa visão) vem junto, e cada um escolhe a fonte e o tamanho da letra só pra si.
- ⏹️ **Botão de parar**: ao vivo, a barra mostra "Ao vivo · 12 min" e um botão vermelho de parar do lado.
- ⬆️ **Atualizar é um botão**: saiu versão nova, aparece um botão Atualizar lá em cima (na sala e na tela inicial). Um clique baixa, outro reinicia já na versão nova e volta pra mesma sala.
- 🎮 **Transmitir o LoL não cai mais**: a captura de janela segue o jogo do cliente pra partida e de volta; janela que fechou espera até 10 minutos com a transmissão de pé em vez de encerrar.

<!-- detalhes -->

### Todas as mudanças

- **Temas** (`theme.zig`, `kdl.zig`, `src/assets/temas/`): leitor de KDL (nós, propriedades, blocos, comentários, textos crus, escapes), temas com cores em expressão (`alpha`, `mix`, `lighten`, `darken` e referência a outra cor do tema), degradê e desenho parado de fundo (grade, pontos, linhas), fontes (texto, títulos, código, tamanho), cantos, espessura das bordas e força do brilho. Os temas da 3.10 viraram arquivo com as mesmas cores. Pasta `temas/` na configuração, botão de recarregar, o arquivo do tema em uso é conferido quando o telinha volta ao foco (e a cada 2 s com a Aparência aberta; fora isso, nada fica olhando), erro diz o arquivo e a linha.
- **Fontes** (`fonts.zig`): Atkinson Hyperlegible Next (400/600/700, latim). Configurações → Aparência: Fonte do texto (a do tema, Inter, Atkinson, Fira Code), Tamanho da letra (90% a 140%), Reduzir movimento.
- **Sala**: barra de cima com o menu da sala (convite, link do navegador; trancar, limpar o chat, banidos e estatísticas pra quem é admin; sair), abas dos canais (bolinha de ao vivo, quantos tem, cadeado; a linha da aba em que você está anda até a nova; as que não cabem vão pro "+N"; o + abre o campo de canal novo ali embaixo, e a senha que um canal pede aparece no mesmo lugar), Atualizar, Convidar, ajuda e configurações. Painel do lado (Chat e Pessoas; desliza, passa por cima do palco em janela estreita, borda arrastável) com os cartões de quem está ao vivo (quantos assistem; o seu mostra quem está assistindo no mouse e tem o Parar), "Assistir todas", ao vivo em outros canais e quem está no canal. Barra do palco (o que está passando, Grade/Destaque, Assistir todas, Parar de assistir, Cinema). Palco vazio com dois cartões grandes (Compartilhar a minha tela, Chamar a galera) e o passo a passo. Barra de controles com nomes e divisões (voz, compartilhar, painel, sair), o número de mensagens novas no Chat e de gente ao vivo em Pessoas; fora da call, o Ouvir vira Entrar. O compartilhar começa com "Começar a transmitir".
- **Canais**: a aba e o `/join` levam o chat e a call juntos (`channel` com o byte 1, servidor 3.11+; no servidor mais velho, a call na hora e o chat 0,85 s depois, que ele recusa duas trocas em menos de 800 ms); `/call` continua mexendo só na call; clique direito na aba pra todo mundo (ir pra lá, só ler o chat, sair da call; as opções de OP/admin embaixo).
- **Layout** (`config.ini`: `panel_page`, `swap_sides`): Ctrl+J (chat), Ctrl+B (pessoas; os dois valem digitando), F1 (ajuda); Configurações → Aparência → Layout da sala (painel na esquerda, barra de controles embaixo/de lado/recolhida, refazer o tour); a borda do painel é desenhada dentro dele (por baixo, o arrasto não chegava).
- **Temas**: Husky (`husky.kdl`) é o padrão e o primeiro da lista; `effects gradient=0` deixa o tema chapado (degradê vira a cor de base, sem a linha neon) e `terminal=0` tira o ">" dos títulos e os cantos de visor; `theme_picked` no config (quem nunca escolheu e estava no pwnd vai pro Husky).
- **Tour e ajuda** (`tour_done`): o tour começa sozinho na primeira sala (escurece o resto e destaca Pessoas, o compartilhar, o chat, as abas e o convidar; Próximo, Pular, Enter, Esc); a ajuda tem os cinco passos, os atalhos, refazer o tour e o guia completo. A ajuda e o compartilhar aparecem subindo, com o fundo escurecendo.
- **Leveza**: cada quadro da sala tem um terço menos de vértices (sombras em 2 camadas no tema chapado e 4 nos outros, em vez de 6; cantos e círculos com o erro padrão do ImGui, 0,3 px, em vez de 0,12); a Fira Code e a Atkinson só entram no atlas quando o tema, a fonte escolhida ou um código no chat pedem; as animações param quando a diferença deixa de aparecer (1% numa cor, ¼ de pixel numa posição) em vez de pedir quadro por mais meio segundo; o primeiro quadro depois de parado anda um passo normal (contava o tempo dormido e a animação saltava: era o tranco do painel do chat abrindo). Medido contra a 3.10.4 no Xvfb: parado igual, assistindo igual (desenho um pouco menor), mouse mexendo na tela inicial um pouco menor.
- **Salas recentes** (`recent.zig`, `salas.txt` na pasta de configuração): as últimas seis salas em que você entrou, com o nome, o canal e a senha; um clique entra, o x tira. A tela inicial mede o cartão e, se mudou, desenha de novo na hora (parada, ficava fora do lugar até o mouse mexer).
- **Interface** (`fx.zig`, `ui.zig`): animações que vão até o alvo e param (a interface só pede quadro enquanto algo se mexe), degradês com cantos, sombras e brilho suaves; botões, interruptores, seleção em abas e anéis de foco novos, galeria de temas com miniatura, painéis e controles das telas de vidro, configurações e avisos animados.
- **Atualização**: botão Atualizar no topo (sala e tela inicial), reiniciar volta pra sala (ou hospeda de novo); sala numa versão mais nova faz o app procurar a atualização na hora.
- **Servidor**: `--versao-minima VERSÃO` (`$TELINHA_VERSAO_MINIMA`): app mais velho é recusado com a versão pedida e onde baixar (`deny_outdated`, o app novo mostra o botão de atualizar); app mais velho que o servidor recebe um aviso (`notice_outdated`).
- **Captura no Windows**: janela que fechou é seguida (jogos da Riot: cliente ↔ partida, a partida preferida; outros programas só pra uma janela do mesmo executável e com o mesmo título) e esperada por até 10 min; o DXGI também volta de um reset do driver (`DEVICE_REMOVED/RESET/HUNG`). Dica no compartilhar pros jogos da Riot (Sem bordas com dois monitores).
- **Da revisão**: o corte do SPS no VA-API lia valores enormes como int negativo e passava na conta do tamanho (quem transmite podia derrubar quem assiste pelo VA-API); o esforço (Leve/Equilibrado/Qualidade) agora chega no encoder do Media Foundation (ficava fixo no preset mais lento do AMF); o intervalo do vsync arredonda pra baixo (165 Hz não corta mais o vídeo de 60 pra 55, o modo econômico não corta o vídeo pela metade); esperas por relógio no encoder do MF e na captura WGC; threads do pool na prioridade normal; a taxa no MF/VA segue o fps de verdade.
- **Testes**: KDL, temas (todos os embutidos carregam e ficam legíveis, expressões, referências, exportar e ler de volta), fx, versão mínima e aviso de desatualizado, canal com a call junto (integração), salas recentes; testes de interface `parar_pelo_dock`, `temas_da_pasta`, `fonte_acessivel`, `versao_minima`, `layout_da_sala`, `tour_e_ajuda`, `salas_recentes`, `assistir_pela_lista`, `canal_com_servidor_antigo` (com o servidor 3.10), e os de canais e da sala refeitos pras abas e pro painel.

## 3.10.4

Transmissão que não perde a resolução, e pedido de log que sempre responde. Mesmo protocolo (7); atualize o servidor também: ele para de tratar o decoder de quem assiste começando como "não dá conta", responde pelos apps antigos no pedido de log e ganha o `--exigir-logs`.

### Destaques

- 📉 **PC ocupado não afunda mais a transmissão em 360p**: nos PCs em que o jogo divide a placa (Ryzen com vídeo integrado, como o 5600G e o 5700G), baixar a resolução não deixava o encode mais rápido, e a qualidade automática ia descendo até 360p e ficava lá. Agora ela primeiro cai pra 30 q/s na mesma resolução, e uma descida que não ajuda é desfeita.
- 🚦 **Toda transmissão começava com o pé esquerdo**: o primeiro quadro de um decoder novo leva 150-260 ms nas placas NVIDIA, e o app de quem assiste dizia que não estava dando conta. No começo de toda transmissão (e a cada troca de resolução) quem transmitia caía pra 30 q/s por 5 minutos, com taxa menor.
- 📋 **Pedido de log sempre responde**: se o log não vier, o dono da sala fica sabendo por quê (app anterior à 3.10, já mandando um, log vazio, desligado). O log que o dono pediu não é mais recusado por vir menos de um minuto depois do anterior. Opção nova no servidor, `--exigir-logs`: o app manda mesmo com a opção desligada, e o aviso ao entrar diz que a sala exige.

<!-- detalhes -->

### Todas as mudanças

- **Qualidade automática** (`autoq.zig`): com o fps automático a 60 que não
  cabe, primeiro vai pra 30 q/s na mesma resolução (acima de 1080p a resolução
  continua indo antes) e volta pra 60 quando folga. Cada descida é conferida na
  decisão seguinte: se o tempo por quadro não caiu pelo menos metade do que a
  conta dos pixels promete, volta pro degrau de antes, avisa ("baixar a
  resolução não aliviou o PC") e não desce de novo por 1 min (dobrando até 10
  min). No log da anajumita (Ryzen 7 5700G, AMF) o encode foi 34,9 → 28,1 →
  25,5 → 27,8 ms de 900p a 360p; no do renan (Ryzen 5 5600G), 768p → 360p em 108 s.
- **Quem assiste** (`client.zig`): por 1 s depois do primeiro quadro, ou de
  mudar o tamanho ou o codec, a fila do decoder pode esperar até 1 s em vez de
  150 ms antes de ser jogada fora (decoder novo abrindo não é ficar pra trás).
- **Servidor**: a mesma regra pros apps antigos: até 2 s depois do primeiro
  quadro de quem assiste ou de mudar o tamanho, o `keyreq` com motivo 3 só pede
  o IDR, e o motivo 2 é ignorado (era o "não decodifica a tempo" no log 2-3 s
  depois do começo de toda transmissão). A linha de entrada diz a versão do app
  (`renas entrou (…, telinha 3.1.0)`).
- **Quem transmite**: o tamanho pedido na transmissão anterior não vale mais
  como o primeiro da nova (entrava, o servidor mandava "tudo" logo depois, e o
  pedido de verdade esperava os 10 s de descer: 3 encoders e 3 IDRs no começo
  de toda transmissão).
- **Coleta de logs**: app anterior à 3.10.0 ignorava o pedido calado; agora o
  servidor responde por ele ("renas (telinha 3.1.0) não sabe mandar o log: peça
  pra atualizar"). Recusa vem com o motivo (o `log_request` ganha um byte de
  motivo, que o aviso 13 leva no `extra`). Log que o dono pediu no último
  minuto passa pelo limite de um por minuto, e quando o servidor recusa um log
  os donos ficam sabendo. `--exigir-logs` (`$TELINHA_EXIGIR_LOGS=1`, `srv_*` 128).
- **Windows 11**: o timer de 1 ms vale mesmo com o telinha coberto pelo jogo
  ou minimizado (`SetProcessInformation` com
  `PROCESS_POWER_THROTTLING_IGNORE_TIMER_RESOLUTION`, só transmitindo ou
  hospedando).
- **Testes**: unitários da qualidade automática (o caso da anajumita, fps antes
  da resolução), de integração da folga do decoder e da coleta de logs, de
  interface `qualidade_gargalo_fixo`, `qualidade_fps_antes_da_resolucao` e
  `exigir_logs`. Ganchos `TELINHA_ENCODE_LENTO=Nfixo` (os mesmos ms em qualquer
  resolução) e `TELINHA_FPS_AUTO_60`.
- **Documentação**: o PROTOCOL descreve os motivos, o `srv_*` 128 e a folga do
  decoder.

## 3.10.3

Qualidade que não despenca com jogo pesado. Mesmo protocolo (7); o servidor só ganha uma informação a mais no log.

### Destaques

- 🎮 **Jogo pesado não vira mosaico**: com o PC de quem transmite no limite, cada travadinha de uma fração de segundo era lida como internet ruim e a qualidade descia um pouco, sem nunca voltar. Em poucos minutos a transmissão chegava no mínimo (0,2 Mbit/s) e só melhorava fechando o jogo. Agora a qualidade volta assim que a travadinha passa.

<!-- detalhes -->

### Todas as mudanças

- **Controle de taxa** (`ratectl.zig`): cada soluço de mais de 100 ms abria
  um episódio de congestionamento novo com o teto na taxa já cortada, e a
  subida rápida ia só até 90% desse teto (abaixo da taxa atual); a sondagem
  lenta pedia 10 s sem soluço nenhum. Com um soluço a cada 4 s, 16,6 Mbit/s
  viravam 0,2 em 4 min com o link sobrando. Agora, se o atraso volta ao
  normal até 0,5 s depois de passar do limite, a taxa, o teto e o relógio da
  calma voltam como estavam; fila de verdade demora mais pra escoar e segue
  o caminho de antes (os testes de link estreito dão os mesmos números).
  Teste novo no `simlink.zig` com soluços periódicos e banda sobrando (falha
  na 3.10.2) e teste de interface `jogo_pesado_nao_derruba_taxa`, com o app
  de verdade lendo a confirmação atrasada (gancho `TELINHA_SOLUCO=ms/s`).
- **Windows**: as threads de rede (`rede`, `rede-envio`, `udp`) rodam um
  degrau acima do normal, pra confirmação do servidor não esperar a vez
  atrás do jogo.
- **Servidor**: a linha do log por minuto diz quanto chega de cada um que
  está transmitindo (`chegando de quem transmite: Fulano 4.20 Mbit/s`), pra
  separar transmissão que já chega fraca de espectador com problema.
- **Documentação**: o PROTOCOL descreve o soluço e corrige os tempos da
  sondagem (10 s e 20 s, não 15 e 30).

## 3.10.2

Surdo que faz sentido. Mesmo protocolo (7); servidor igual ao da 3.10.1.

### Destaques

- 🎧 **Surdo cala só a call**: o som das transmissões que você está assistindo continua tocando (antes o surdo calava tudo, até o vídeo do amigo). Os avisos sonoros também continuam.

<!-- detalhes -->

### Todas as mudanças

- **Som**: cada fila do mixer sabe se é voz da call; o surdo zera só essas
  (`Mixer.ringGain`, com teste). O microfone continua desligando junto com o
  surdo, como antes. Dica do botão e o guia dizem isso.

## 3.10.1

Correção da página do navegador. Mesmo protocolo (7); só o servidor muda de verdade (a página vai dentro dele).

### Destaques

- 🌐 **Controles da página do navegador somem sozinhos de novo**: aparecem quando o mouse mexe e somem 2,5 s depois que ele para (junto com o cursor), também em tela cheia e no modo cinema. Antes eles ficavam na tela enquanto o mouse estivesse em cima do vídeo, e pra sempre depois de clicar num botão.

<!-- detalhes -->

### Todas as mudanças

- **Página do navegador**: os controles saíam pelo `:hover` e pelo
  `:focus-within` do CSS (em tela cheia o mouse nunca sai do vídeo, e o
  clique deixava o foco preso no botão). Agora um timer por movimento do
  mouse (nada roda parado); o cursor some junto; no celular, o toque mostra e
  eles somem sozinhos em 4 s; com o teclado (Tab) a barra aparece.

## 3.10.0

A sala não cai mais sozinha, e o dono pode pegar o log da galera sem pedir. Conversa com a 3.8 e as anteriores (até a 3.1). Mesmo protocolo (7). **Quem hospeda servidor dedicado: atualize**, era o servidor que derrubava a sala.

### Destaques

- 🔌 **A sala não cai mais sozinha**: o servidor das versões 3.8.0 e 3.9.1 abortava de vez em quando com alguém transmitindo por UDP (uma conta de tempo entre duas threads dava negativa), e todo mundo era desconectado junto. Consertado, com teste.
- 🩺 **Pegar o log de quem está na sala** (servidor com `--coletar-logs`): quem entra é avisado, o log grava sozinho enquanto a pessoa está lá e o dono clica com o botão direito → *Pegar o log*. O relatório de quem travou chega sozinho. Quem não quiser desliga em *Configurações → Depuração*.
- 📣 **O servidor diz por que caiu**: se cair e voltar, escreve no chat "O servidor reiniciou depois de uma queda (motivo: …)", com o arquivo e a linha.
- ↔️ **Arrastar a barra de controles não fecha mais o app**: arrastar a alça travava o telinha (clicar funcionava).
- 🌐 **Página do navegador com a aba escondida não cai mais a cada minuto**: o navegador segura o timer da aba escondida, e o servidor achava que a página tinha morrido.

<!-- detalhes -->

### Todas as mudanças

- **Servidor**: o relógio do UDP (pedidos de reenvio, repetição da última
  mensagem) lia a hora antes de travar, e a thread que envia pra outro
  espectador podia gravar uma hora mais nova no meio; em ReleaseSafe (desde
  a 3.8.0) a subtração negativa vira "panic: integer overflow" e o processo
  reinicia. Todas as contas de tempo do servidor agora saturam em zero.
  Teste novo no `udp.zig` (falha com o código antigo).
- **Servidor**: compilado com símbolos (7 MB). Um panic grava o motivo e a
  pilha em `queda.txt`; na volta, o motivo vai pro journal, pro chat do canal
  padrão e fica em `ultima-queda.txt`. Morto sem panic (sinal, falta de
  memória) também avisa ("parou sem avisar").
- **Coleta de logs** (`--coletar-logs` / `TELINHA_COLETAR_LOGS=1`): mensagem
  nova `log_request` (47), recurso de servidor 64 e aviso 13. O app avisa ao
  entrar, liga o log de depuração enquanto está na sala (desliga ao sair, se
  não era seu), atende o pedido do dono pelo caminho de sempre (pra quem tem a
  coroa e pra pasta `--logs`, que por padrão fica do lado do estado) e manda
  sozinho o relatório do último travamento. Configurações → Depuração:
  "Mandar meu log quando a sala pedir"; desligado, o dono é avisado que não
  veio. Bot e navegador não recebem pedido.
- **Servidor**: a página do navegador tem 200 s de silêncio antes de ser
  tirada da sala (o app e o SDK continuam com 60 s); a página manda o ping
  também quando chega mensagem com a aba escondida.
- **Servidor**: painel de bot com folga pra rajada (4 seguidas, depois uma a
  cada 200 ms); duas mudanças que chegavam juntas pelo atraso da rede
  perdiam a última e o painel ficava com o estado velho.
- **Barra de controles**: as zonas desenhadas durante o arrasto pediam a
  camada da frente sem a janela (SIGSEGV no endereço 0x48).
- **QA**: `sala_aguenta_carga` (60 q/s por UDP com perda pra três pessoas, uma
  travando; `QA_CARGA_SEG=600` antes de lançar), `coleta_de_logs`,
  `servidor_avisa_queda`; a barra é arrastada de verdade pros três lados, a
  régua de volume do menu também, e a sala com o painel do bot parada não
  redesenha à toa. Regras em CONTRIBUTING: recurso de arrastar ganha teste de
  arrastar; tempo no servidor se subtrai com `-|`.
- **SDK**: `LOG_REQUEST` e `SRV_LOGS` no `wire.py`.

## 3.9.1

A 3.9.0 não chegou a sair (a CI pegou um conflito de nome entre o SDK novo e o bot Telão); esta é ela, consertada. Conversa com a 3.8 e as anteriores (até a 3.1). Mesmo protocolo (7); o painel de bot só aparece com servidor e app 3.9.

### Destaques

- 🎛️ **Controlar o bot de qualquer canal**: bots agora podem ter um painel fixo. O título aparece embaixo do nome dele na lista, e um clique abre os controles (tocar, pausar, pular, parar, repetir e "vem pra minha call"), mesmo você estando em outro canal. O bot de música já usa.
- ↔️ **Barra de controles onde você quiser**: arraste pela alça (ou clique nela) pra levar a barra de baixo pra esquerda ou pra direita; o botão de recolher deixa só o essencial flutuando e o vídeo ganha o espaço todo.
- 🖱️ **Menu do botão direito mais bonito**: volume da voz numa régua própria (com ímã no 100%), ícone em todos os itens, "Levar pro canal" no mesmo visual e só o que tira a pessoa em vermelho.
- 🔵 **Fotos de perfil redondas de verdade**: a borda dos avatares não serrilha mais.
- 🔗 **Convite https colado sozinho**: copiou o link de convite em qualquer lugar e abriu o telinha, o "Entrar numa sala" já vem preenchido (convites longos, com vários caminhos, não ficavam mais de fora).
- 🌐 **Página do navegador mais tela cheia**: modo cinema (só o vídeo, tecla `t`), chat que recolhe (`c`), tela cheia (`f`), controles flutuando em vidro e o visual pwnd.

<!-- detalhes -->

### Todas as mudanças

- **SDK**: os internos do painel têm nome próprio (`_bot_panel*`); um atributo
  `_panel` apagava o método `_panel` do bot Telão e o painel dele sumia.
- **Painel de bot**: mensagens novas `bot_panel` (45) e `panel_action` (46) e
  o recurso de servidor 32. O servidor guarda o último painel de cada bot,
  manda pra quem entra (logo depois da lista de membros), limita a uma
  mudança a cada 200 ms e avisa quando o bot sai; o clique chega no bot como
  o clique de um cartão da mensagem 0, com onde a pessoa está.
- **SDK 0.5.0**: `await bot.set_panel(embed)` (junta as mudanças seguidas,
  manda de novo ao reconectar) e `click.panel`; `click.reply` do painel
  responde só pra quem clicou.
- **Bot de música**: painel com o que toca, a fila, o volume e os botões; o
  botão "Here" leva o bot pra call de quem clicou; parado, "Radio" toca uma
  rádio e "Bring to my call" chama ele.
- **Lista de pessoas**: bot com painel mostra o título embaixo do nome;
  clicar nele abre os controles; no clique direito, "Abrir os controles".
- **Barra de controles**: embaixo, esquerda ou direita (alça com seis
  pontinhos: arrastar mostra os três lugares, clique troca de lado); recolher
  e abrir; fica salvo. Ela é uma janela própria, então recolhida por cima do
  vídeo o clique é dela. O palco perde menos margem com a barra recolhida.
- **Menus**: régua de volume desenhada no menu, submenu "Levar pro canal" no
  visual dos itens, separador antes do que tira a pessoa.
- **Avatares**: borda por um traço antialiasado e círculos com mais lados.
- **Convite colado**: o link https de convites longos passava do limite de
  512 bytes e era ignorado; agora cabe até 2 KB.
- **Página web**: modo cinema, chat recolhível (lembrados no navegador),
  atalhos `f`/`t`/`c`, ícones SVG no lugar dos símbolos, controles numa
  cápsula flutuante, cores do tema pwnd.
- **QA**: cenário `painel_do_bot_e_barra` (painel pela lista, pelo menu e de
  outro canal; barra nos três lados, recolhida e aberta; painel some quando o
  bot sai).

## 3.8.0

Conversa com a 3.7, a 3.6, a 3.5, a 3.4, a 3.3, a 3.2 e a 3.1. O protocolo agora é o 7; o app novo entra em servidor antigo e o servidor novo aceita app antigo (protocolo 6) por mais uma versão.

### Destaques

- 🛡️ **Sala mais segura**: o servidor prova quem é antes de qualquer coisa cifrada com a senha (quem conecta uma vez não consegue mais testar senhas fora do ar), senha errada espera cada vez mais, e conexões que não entram não ocupam mais o servidor. Banir pega a pessoa (não quem tem o mesmo nome) e o dono desbane pela lista.
- 🐢 **Um espectador travando não derruba a sala**: quem vive atrasando (PC ocupado com um jogo, Wi-Fi ruim) passa a receber menos quadros e fica à parte, sem baixar a qualidade de quem está dando conta.
- 🎬 **60 quadros por segundo sozinho**: com o encoder da placa de vídeo, a transmissão sai a 60 q/s; se alguém não dá conta de decodificar, desce pra 30.
- 🩺 **Diagnóstico de verdade**: clique na bolinha verde, amarela ou vermelha ao lado do nome e veja o caminho do vídeo etapa por etapa (imagem chegando, sua internet, seu PC, a tela; ou captura, encoder e envio, pra quem transmite), o que fazer e um botão pra copiar.
- 🔗 **Convite que funciona em qualquer lugar**: o convite agora é um link https que abre o telinha ou ensina a instalar; no Windows, links `telinha://` abrem no app, e um link clicado com o app aberto vai pra janela aberta.
- 📱 **Assistir pelo navegador melhor**: troca de canal, aviso de "tem gente ao vivo em #canal", a tela do celular não apaga, reconexão volta a assistir, botão à vista pra ligar o som, tela cheia no iPhone e aba escondida recebe só o som.
- 🔊 **Som mais limpo**: pacote perdido vira remendo do Opus, volume e silenciar sem estalo, limitador em vez de saturar, e o quadro avisa quando a transmissão não tem som.
- ✨ **Mais nitidez**: vídeo em pixels inteiros, tela grande reduzida num quadradinho sem serrilhado, e tela que muda devagar (texto, código) muito mais nítida.
- 🧭 **Pra quem chega**: "Fulano começou a transmitir" é clicável, clicar em quem está ao vivo assiste, o palco vazio mostra um cartão grande "Assistir", compartilhar tela com só três escolhas (o resto em "Avançado"), botão "Chamar" na linha do bot e menus de botão direito redesenhados.

<!-- detalhes -->

### Todas as mudanças

- **Segurança do servidor**: protocolo 7 (a identidade vai em claro antes de
  tudo e só depois vem o que é cifrado com a senha; `--so-protocolo-novo`
  recusa o 6). Porteiro antes da senha (teto de conexões entrando no total e
  por IP), senha errada com espera crescente, tetos de tamanho por tipo de
  mensagem antes de alocar, `file_get` com teto do que está na fila,
  `X-Forwarded-For` só pelo último salto, token de admin comparado em tempo
  constante e mandado só pro servidor dele. Ban pela chave do app (e pelo IP
  por 24 h), lista de banidos com desbanir. Arquivo de estado com nomes e IP
  escapados. Servidor compilado em ReleaseSafe; app e servidor PIE.
- **Servidor**: a lista de quem está na sala chega antes do histórico do chat;
  conexão morta derrubada em segundos; SIGTERM/SIGINT/SIGHUP fecham direito;
  `--atualizar-sozinho` (confere a cada 6 h, instala com a assinatura
  conferida e reinicia no mesmo processo só com a sala vazia há 2 min; se a
  nova cair, volta pra anterior); `--versao`; hora do log com segundos;
  posição do cursor não acumula na fila de quem está atrasado.
- **Espectador que não acompanha**: depois de 3 recomeços em 30 s fica à parte
  por 1 min (recebe só os quadros de referência, IDR no máximo a cada 10 s,
  não baixa a taxa nem o fps de quem transmite se for a minoria). Log diz
  "navegador" e "parou de confirmar os quadros".
- **Transmissão**: fps automático (60 com a placa, 30 sem; desce pra 30 quando
  alguém não decodifica a tempo); IDR pra quem começa a assistir sem esperar
  1 s; encoder sabe o ritmo real dos quadros; controle de taxa que guarda o
  teto do começo do episódio, volta em ~11 s, lembra o que coube na sala e não
  zera ao trocar fps; prévia sem trabalho quando ninguém assiste; cursor do
  Hyprland com cache; captura e encoder na prioridade normal com a placa;
  conversão de cor em 16 bits; NVENC sem reordenação (decoders de celular
  seguravam quadros).
- **Quem assiste**: decoder atrasado pula até um IDR que já chegou ou larga os
  quadros puláveis antes de pedir IDR; decoder da placa que perde referência
  pede IDR em vez de trocar pelo openh264; quadro só de vídeo reaproveita o
  desenho da interface; vídeo em pixels inteiros; redução com 4 amostras por
  pixel; esconder as telas pequenas no destaque.
- **UDP**: prazo de remontagem proporcional ao tamanho, NACK só dos buracos e
  reenvio em lotes, última mensagem da rajada repetida (tela parada), voz e som
  passam na frente de um IDR grande, UDP ruim volta pro TCP por 60 s, NACK sem
  estouro de buffer.
- **Som**: remendo de pacote perdido e ordem certa, saída parada religada fora
  da thread de rede, fila acima do alvo volta aos poucos, rampa no volume,
  limitador na mixagem, ícone de "sem som" e "o som não chegou", diferença
  entre som e imagem medida (no diagnóstico e no log).
- **Clipes e gravação**: clipe não zera ao trocar de tamanho (sai em partes),
  som do clipe e da gravação posicionado pela contagem de pacotes, gravação
  escreve no disco numa thread própria, fecha ao sair da sala, e o app espera
  o clipe terminar antes de fechar.
- **Diagnóstico**: janela de diagnóstico na bolinha de saúde; Depuração mostra
  por onde o vídeo passa e por quê; log com mediana, p95 e máximo por etapa e
  com o estado do som; relatório de travamento com placa, driver, sessão,
  deslocamentos e nome da thread; log enviado pela sala no ritmo da conexão.
- **Interface**: aviso de versão nova vira toast dentro da sala; menus de botão
  direito (pessoa, canal, mensagem) com cabeçalho, ícone em coluna e destaque;
  compartilhar com o avançado dobrado; botão "Chamar" pro bot fora da call;
  "Chamar a galera de fora" num botão só, com o link público de reserva; sem
  nome, o app usa o do usuário do sistema; reconexão com a senha do canal e
  por até ~10 min; abrir arquivo recebido por lista de tipos permitidos (e com
  a marca de "baixado da internet" no Windows).
- **Página web**: chips de canal, "ao vivo em #canal", reconexão que volta a
  assistir, tela acesa (pede de novo quando cai, a cada toque, e um vídeo mudo
  de reserva), aba escondida com som recebe só o som, avisa o servidor quando
  não dá conta (o fps automático desce pra 30), pílula pra ligar o som, cursor
  redesenhado só quando muda, altura estável no celular, tela cheia no iPhone,
  `#debug=1` com o caminho do vídeo, e a CSP libera mídia `blob:` (o caminho
  MSE do Firefox).
- **Windows**: links `telinha://` registrados; decoder do Media Foundation sem
  `Map` bloqueante; encoder sem esperar 1 s; cursor sem copiar a tela inteira;
  proxy do sistema na atualização; notificação que traz o app; versão certa
  no `.exe`.
- **Atualizador**: a versão vai dentro do arquivo assinado, só baixa da release
  certa (host fixo, teto de tamanho), guarda a anterior e volta sozinho se a
  nova não abrir; `install.sh` confere a assinatura; release publicada só com
  todos os arquivos.
- **SDK 0.4.0**: reconectando volta pro canal e pra call; identidade da sala
  fixada (o token não vai pra outro servidor); sala cheia, trancada ou fechada
  tenta de novo de tempos em tempos; o stderr do ffmpeg não trava mais; vídeo
  recodificado em ritmo constante.
- **Bots**: `!play` fora da call traz o bot; Música e Telão não respondem o
  mesmo comando em dobro; botão da busca do Telão consertado; units do systemd
  com prioridade baixa, teto de memória e proteção básica (nos docs).
- **Site**: bloco "recebeu um convite?", página `/j/` do convite, texto legível
  no celular, nada animando pra sempre.

## 3.7.0

Conversa com a 3.6, a 3.5, a 3.4, a 3.3, a 3.2 e a 3.1 (app antigo não mostra a coroa nem as ações de OP; num servidor antigo, o app novo mostra o menu do canal só pra quem criou, como antes).

### Destaques

- 👑 **OP de canal**: quem cria um canal é OP dele, com uma coroa azul do lado do nome. O OP dá OP pra outras pessoas do canal, põe senha, tranca, deixa invisível, muda o tópico, leva gente do canal pra outro e tira gente do canal (clique direito no canal ou na pessoa). Só quem criou apaga o canal e tira o OP dos outros.
- ↕️ **Chat do tamanho que você quiser**: arraste a linha de cima do chat pra deixar ele mais alto (a lista de gente encolhe); duplo clique volta ao automático. A borda do painel e essa linha acendem quando o mouse passa.
- 🙈 **Canal invisível não vaza mais o nome**: quem fica no canal via "Fulano foi pro #canal-secreto"; agora vê "Fulano foi pra outro canal".

<!-- detalhes -->

### Todas as mudanças

- **Servidor**: cada canal guarda até 16 OPs além de quem criou, pela chave do
  app, e grava no arquivo de estado (linha `op`; servidor antigo ignora). O OP
  passa pela trava, vê o canal invisível e faz o que quem criou fazia; a senha
  continua valendo pra todo mundo menos admin. Levar alguém, pra OP, só vale
  pra quem está no canal dele e pra um canal aberto (sem senha nem trava) ou
  em que ele também é OP. OP não mexe em admin nem em quem criou; em outro
  OP, só quem criou. Tirado do canal perde o OP. O canal padrão não tem OP.
- **Protocolo**: `chan_admin` 9 (dar/tirar OP), `chan_creator` = 64 na lista de
  canais, o byte de tipo do `members` marca OP e quem criou (do meu canal de
  texto e do da minha call), e o servidor anuncia `srv_chan_op` = 16.
- **Menu do canal**: diz se você criou ou é OP; pra admin, avisa que ele entra
  com senha, no trancado e vê os invisíveis (os outros, não). Uma segunda
  janela do app no mesmo PC com o token de admin entra como admin: era isso
  que fazia parecer que a senha e o invisível não funcionavam.
- **Painel**: o duplo clique na borda do painel voltava ao normal e o mouse
  parado em cima desfazia na hora; agora só redimensiona arrastando.
- **SDK 0.3.2**: `Member.op` e `Member.op_call`; `ChannelInfo.hidden`, `.op` e
  `.created`.

## 3.6.2

Conversa com a 3.6, a 3.5, a 3.4, a 3.3, a 3.2 e a 3.1.

### Destaques

- 🔁 **Atualizar não trava mais o app**: no Linux, com o log de depuração ligado, a versão nova travava logo ao abrir depois de se instalar sozinha (aconteceu na 3.6.0 e na 3.6.1; reabrindo na mão ela funcionava).

<!-- detalhes -->

### Todas as mudanças

- **Atualizador (Linux)**: a versão nova tirava do ambiente a variável com o
  processo antigo (`unsetenv`), e isso encurtava a lista do ambiente que o Zig
  guarda do começo do processo: a última entrada virava nulo e o primeiro
  `std.debug.print` (o log de depuração) caía nela. Agora o valor vira "0" (a
  lista fica do mesmo tamanho). O teste do atualizador reinicia com o log de
  depuração ligado e confere que o processo novo continua de pé.

## 3.6.1

Conversa com a 3.6, a 3.5, a 3.4, a 3.3, a 3.2 e a 3.1 (app antigo não mostra o "apagar canal", e num servidor antigo quem criou o canal continua entrando sem a senha).

### Destaques

- 🔒 **A senha do canal vale pra todo mundo**: quem criou o canal também digita a senha pra entrar (antes passava direto, e uma segunda janela do app no mesmo PC contava como "quem criou"). Só o admin da sala entra sem.
- 🗑️ **Apagar canal**: quem criou (ou o admin) apaga pelo clique direito no canal, com confirmação; quem estava nele volta pro canal padrão. Vazio, ele continua sumindo sozinho em 3 dias.
- 🖱️ **A seta não treme mais**: a seta da tela de entrada (e a de quem transmite, que aparece por cima do vídeo) é pintada uma vez com a borda suavizada e vai na tela em pixel inteiro. Acabou a ponta branca vazando do contorno.
- 🪟 **"O portal recusou a captura: CreateSession failed"** no Hyprland/Sway: quando o systemd do usuário perde o `WAYLAND_DISPLAY`, o telinha repassa as variáveis da sessão e tenta de novo sozinho.

<!-- detalhes -->

### Todas as mudanças

- **Servidor**: a senha do canal é conferida pra quem não é admin da sala,
  inclusive quem criou (ele continua mandando: troca e tira a senha, tranca,
  tira gente, apaga). O `hello` leva a senha do canal pedido (o app manda a
  última que usou nele), então cair e voltar não joga mais ninguém pro canal
  padrão. Ação nova `chan_admin` 8 = apagar canal (o padrão nunca; um fixo,
  só admin); recurso `srv_chan_delete` (8) no `welcome`.
- **SDK 0.3.1**: `Client(channel_password=...)`, e a senha de `join_channel` e
  `join_call` vai junto quando o bot reconecta.
- **Captura no Linux**: se o `CreateSession` do portal falha e o systemd do
  usuário não tem `WAYLAND_DISPLAY` ou `XDG_CURRENT_DESKTOP`, o app repassa
  as variáveis da sessão pro systemd e pro D-Bus (como o
  `dbus-update-activation-environment --systemd`) e tenta mais uma vez. FAQ
  com o que fazer se ainda falhar.
- **Interface**: a seta desenhada pela interface virou uma imagem pintada por
  distância até o contorno, no tamanho da escala, uma vez só (e de novo só se a
  escala mudar).

## 3.6.0

Conversa com a 3.5, a 3.4, a 3.3, a 3.2 e a 3.1 (app antigo mostra o painel de bot só no chat e não lista bots de outros canais). A 3.5.0 não chegou a sair pra atualização automática (o empacotamento travou): quem está na 3.4 recebe as duas juntas.

### Destaques

- 📺 **Bot de tela (Telão)**: `!watch link ou nome` passa o vídeo **na tela do bot**, com som, pra quem estiver na call assistir junto. O vídeo do YouTube (H.264) passa direto, sem recodificar: quase não gasta CPU na máquina do bot.
- 🎛️ **Painel de bot embaixo do vídeo**: o cartão que o bot marca como painel fica encaixado embaixo da transmissão dele, com os botões (pausar, pular, parar) funcionando pra quem está assistindo.
- 🧭 **Cara nova, mais fácil pra quem chega**: o tema pwnd (neon) é o padrão de quem instala; o palco vazio de quem entra numa sala mostra os três passos (chamar a galera, compartilhar a tela, eles clicam em Assistir); o convite virou o botão **Convidar** na barra de cima; as transmissões ganharam moldura de visor e os títulos do painel o jeito de terminal.
- 🤖 **Chamar um bot de qualquer canal**: os bots aparecem no painel mesmo estando em outro canal (*Bots em outros canais*), e o clique direito → **Chamar pra minha call** traz eles.
- 🎞️ **Vídeo com quadros B sem engasgar**: o decodificador por software (openh264) caía pra 2 ou 3 quadros por segundo em vídeo com quadros B (o jeito do YouTube); agora roda a 30 desde o primeiro quadro.

<!-- detalhes -->

### Todas as mudanças

- **Decodificador por software**: o openh264 segura a imagem nos perfis Main e
  High esperando reordenação, e a gente forçava a saída a cada quadro (os
  nossos encoders nunca usam quadros B). Com quadros B de verdade, isso
  bagunçava a ordem. Agora, se o SPS diz que os quadros saem fora de ordem
  (`max_num_reorder_frames` > 0 no VUI) ou chega uma fatia B, o decodificador
  deixa a ordem certa; os nossos fluxos continuam sem atraso nenhum.
- **SDK 0.3**: `telinha.video` com `Screen` (uma imagem parada: um quadro
  completo por imagem, reenviado pra quem começa a assistir) e `VideoPlayer`
  (arquivo ou link; H.264 passa direto, o resto o ffmpeg recodifica; o som vai
  como som da transmissão, no mesmo relógio da imagem). No `Client`:
  `start_stream`, `stop_stream`, `send_frame`, `send_stream_audio`, e os
  eventos `keyreq` e `pointer` (onde quem assiste apontou ou clicou, de 0 a 1).
  `Embed(panel=True)` marca o cartão como painel. Reconectou no meio de uma
  transmissão: volta a transmitir.
- **Telão** (`bots/telao`): `!watch`, `!search`, `!queue`, `!skip`,
  `!pause`, `!resume`, `!stop`, `!join`, `!leave` (com apelidos em português);
  pelo yt-dlp pede H.264 até a altura escolhida (720p padrão) com o som
  separado; fila, painel com o próximo da fila e o que está passando, e a tela
  some quando a fila acaba. Guia em *Bots → Bot de tela*.
- **Servidor**: os bots entram na lista de todo mundo, estejam em que canal
  estiverem (sem as marcas de "no meu canal" e "na minha call"; app antigo
  ignora quem não tem nenhuma das duas).
- **Interface**: tema pwnd como padrão pra configuração nova (quem já tem
  tema salvo continua com o seu); três passos no palco vazio, com **Copiar
  convite** e **Compartilhar tela**; **Convidar** com texto na barra de cima;
  cantos de visor em volta das transmissões e do husky do palco; etiqueta AO
  VIVO e borda na cor de destaque nos cartões de quem está ao vivo; títulos
  das seções do painel com `>`. Tudo parado: nada a mais pra redesenhar.
- **CI**: os testes do Telão rodam junto com os do SDK e do bot de música.

## 3.5.0

Conversa com a 3.4, a 3.3, a 3.2 e a 3.1 (app antigo mostra "limpou o chat" como aviso e não conhece canal invisível nem dono de canal).

### Destaques

- 🔇 **Windows: o som sem o próprio telinha, de verdade**. A captura por programa nunca tinha funcionado no Windows (a biblioteca de áudio procurava o dispositivo no lugar errado): agora "todo o som menos o telinha", "só esse programa" e "tudo menos o Discord" funcionam no Windows 10 2004 em diante, e o som da sala não fica mais mudo enquanto você transmite.
- 📱 **Assistir pelo celular**: no Firefox do Android (sem WebCodecs) o vídeo toca por outro caminho; no Chrome não pisca nem engasga mais; layout de celular, com o vídeo na largura toda e só o vídeo com o celular deitado.
- 🏠 **Canais que ficam**: o canal que você cria continua na lista mesmo vazio (e se o servidor reiniciar), e **quem criou manda nele**: senha, trancar, tópico, **canal invisível** e tirar alguém sem volta.
- 🖼️ **Imagem com prévia**: colar (Ctrl+V em qualquer lugar da sala) ou arrastar mostra a imagem antes de mandar; Enter manda, Esc desiste.
- 🟢 **Saúde da transmissão**: uma bolinha verde/amarela/vermelha no nome de quem transmite, com o porquê (sua internet, seu PC, o PC ou a internet de quem transmite).
- 🧭 **Quem chega no canal errado**: se tem gente ao vivo em outro canal, um botão leva pra lá e já começa a assistir.
- 🪶 **Modo econômico** pra PC fraco, **clima da sala** (o fundo muda de tom com a energia da sala, sem animação contínua), **painel do chat com largura ajustável** e **limpar o chat da sala** sem reiniciar o servidor.

<!-- detalhes -->

### Todas as mudanças

- **Som no Windows**: captura por processo pelo caminho da Microsoft
  (`ActivateAudioInterfaceAsync` no `VAD\Process_Loopback`, formato escolhido
  por nós, thread própria lendo os pacotes). O miniaudio 0.11.25 tentava
  achar o dispositivo virtual na lista comum e falhava em qualquer Windows.
  Antes do 10 2004 continua o jeito antigo (captura tudo e silencia a sala
  enquanto transmite), e o aviso "Transmitindo sem áudio" não aparece mais
  quando o som está indo.
- **Página do navegador**: sem `VideoDecoder`, o H.264 vira MP4 fragmentado (um
  pedaço por quadro) e toca num `<video>` pelo MSE, sempre perto do ao vivo; o
  atraso do decoder passou a ser medido pelo tempo (o decoder da placa do
  celular segura quadros de propósito, e o "fila maior que 6" pedia quadro
  completo sem parar); no toque, o canvas não usa mais o modo de baixa
  latência que pisca no Android; 100dvh, controles que aparecem no toque,
  campo do chat de 16 px (o iPhone dava zoom). A página também limpa o chat
  quando o admin limpa.
- **Canais**: criado por alguém, fica na lista vazio por 3 dias (ou até
  precisar da vaga) e vai pro arquivo de estado; o servidor guarda a chave do
  app de quem criou. Quem criou (ou o admin da sala) põe senha, tranca (e
  entra mesmo trancado), muda o tópico, deixa invisível (fora da lista de quem
  não está nele) e tira alguém sem volta (pela chave). Protocolo:
  `chan_mine`, `chan_hidden`, `chan_act_hide` e `chan_act_ban`.
- **Admin**: limpar o chat da sala (`admin` 8): o histórico de todos os
  canais, privadas inclusive, e os arquivos da sala; quem está na sala recebe
  o aviso 12 e o app apaga o que mostra.
- **Compartilhar**: no Windows as fontes viram cartões com miniatura ao vivo
  (monitor pelo BitBlt, janela pelo PrintWindow, uma por vez a cada 120 ms e
  só com o modal aberto); "só um pedaço da tela" abre o recorte assim que a
  transmissão começa; as opções rolam e os botões ficam sempre à vista.
- **Saúde da transmissão**: quem assiste olha o decoder daqui, a perda de
  pacotes da própria conexão e o atraso; quem transmite, a rede de subida, o
  encoder e quem assiste devagar. O porquê aparece do lado da bolinha.
- **Chat**: `/msg` sem ligar pra acento nem maiúscula; no menu de um bot,
  "Chamar pra minha call". A imagem colada ou arrastada é preparada numa
  thread e espera a confirmação.
- **Bot de música**: `!volume` não recomeça mais a música (o SDK 0.2.1 aplica o
  ganho nas amostras, entre dois ffmpeg, em vez de reiniciar com `-ss`: rádio
  e link voltavam pro começo); `!play` em privado de quem está numa call traz
  o bot pra lá; a barra do cartão começa do zero na música seguinte; "Ke$ha"
  acha "Kesha"; quando o YouTube recusa e o SoundCloud só tem remix ou cover,
  toca o mais próximo e avisa no rodapé.
- **Seta do mouse** (a da tela inicial e a de quem transmite) sem a lasca
  branca embaixo.
- **Modo econômico**: interface a 30 q/s, sem animações, sem efeito CRT, sem
  clima da sala. **Clima da sala**: a cor de baixo do palco é olhada a cada
  3 s e troca em meio segundo; parada o resto do tempo.
- **Log de depuração**: no Windows, thread sem nome aparece com a DLL onde
  começou (driver de vídeo, Media Foundation...), pra achar quem gasta CPU;
  as threads do pool têm nome.
- **Build**: as ferramentas que rodam durante o build usam a glibc do zig (o
  `crt1.o` do gcc 16 tem `.sframe`, que o zig 0.16 não linka).

## 3.4.0

Conversa com a 3.3, a 3.2 e a 3.1 (app antigo mostra o cartão como texto, sem botões).

### Destaques

- 🃏 **Cartões de bot**: em vez de texto puro, um bot responde com um cartão com capa, título, campos, uma barra de progresso que anda sozinha e até 5 botões que qualquer um da sala clica. O bot muda o cartão no lugar (o "tocando agora" vira "pausado" sem encher o chat). No app e no navegador.
- 🎵 **Bot de música novo**: toca link do YouTube, SoundCloud e Bandcamp (playlist também), link do Spotify, Deezer, Apple Music e Tidal (vira busca pelo nome), e busca pelo nome: `!play popular monster`, ou `!search` com botões pra escolher. Comandos em inglês (`!play`, `!queue`, `!skip`, `!np`...), e os em português continuam valendo.
- 📍 **O bot vai pra qualquer canal**: `/msg Música !join` de qualquer canal traz o bot pra sua call, e `!join jogos` manda ele pro #jogos.
- 🐍 **SDK 0.2**: `Embed` com botões que chamam a sua função, `edit()` pra mudar a mensagem, imagem e capa no `send`, e o bot sabe onde está quem falou com ele.

<!-- detalhes -->

### Todas as mudanças

- **Cartões** (protocolo): o cartão vai no fim do `chat` (até 8 KB; o servidor
  só confere tamanho e versão, quem desenha valida o resto). Mensagens novas:
  `chat_edit` (42), o autor muda a própria mensagem, no máximo a cada 200 ms; e
  `embed_action` (43), o clique, que vai só pro autor do cartão, no máximo a
  cada 120 ms por pessoa. Bot recebe junto onde está quem falou com ele ou
  clicou (canal e call), inclusive em privada. Ver docs/PROTOCOL.md.
- **No app**: barra da cor do cartão, capa (decodificada pelo mesmo decoder
  do vídeo, sem leitor de PNG/JPEG exposto à rede), título que vira link,
  Markdown, campos lado a lado, barra de progresso que anda sozinha (redesenha
  só a cada meio segundo, e só com o cartão na tela) e botões com ícones.
  Na página do navegador também.
- **Bot de música**: o "tocando agora" com capa, barra e os botões Pausar,
  Pular, Parar, Aleatório e Repetir, fechado como PLAYED/STOPPED quando acaba;
  `!search` com cinco resultados e um botão pra cada; `!queue`, `!np`,
  `!remove`, `!clear`, `!radios` com botões, `!leave`; o cartão de ajuda.
  Links pelo yt-dlp (opcional), playlists até 50 músicas. Quando o YouTube
  recusa o servidor ("Sign in to confirm you're not a bot"), toca a mesma
  música pelo SoundCloud e lembra por 30 minutos; `--cookies` pra ter o
  próprio YouTube. Arquivo da pasta mostra a duração, as tags e a capa
  embutida. Opções em inglês (`--folder`, `--name`...), as antigas continuam.
- **SDK**: `Embed`, `Button`, `Click` (`reply`, `whisper`), `Icon`, `Style`;
  `send(embed=, image=)`, `edit()`, `click()`, `ctx.reply_card()`; eventos
  `action` e `edit`; `Message.embed`, `author_channel`, `author_call`;
  `Player.play(headers=)`; `Bot(lang="en")` pras respostas do próprio SDK.
  Edições seguidas esperam a vez sozinhas (o servidor ignora a menos de
  200 ms) e imagens seguidas também (1,5 s).
- Os testes do bot de música rodam no CI contra o servidor recém-compilado.

## 3.3.0

Conversa com a 3.2 e a 3.1 (as mensagens novas são ignoradas por app e servidor antigos; mensagem privada e arquivo só vão pra quem entende).

### Destaques

- 🌍 **Assistir pelo navegador**: o servidor dedicado serve uma página que toca a transmissão, o som e a voz da call, sem instalar nada. Ele só repassa os mesmos quadros (nada é recodificado), então quem transmite não gasta nada a mais. Com `--web-tunel` o servidor ganha um link HTTPS por um túnel rápido da Cloudflare, sem conta; no app, um botão copia o link com a senha.
- 📎 **Arquivos na sala**: qualquer arquivo de até 256 MB, pelo clipe, arrastando pra janela ou com `/arquivo`. Sobe uma vez pro servidor e cada um baixa quando clicar, em segundo plano, sem atrapalhar vídeo, voz e chat.
- ↩️ **Responder citando** uma mensagem e **mensagem privada** (pelo menu da mensagem, da pessoa ou `/msg nome texto`).
- 🧪 **AV1 experimental** (NVIDIA RTX 40 em diante): mais nítido com a mesma banda, quando todo mundo que assiste decodifica. Desligado por padrão, em Configurações → Desempenho.
- 🤖 **Bots**: um SDK em Python pra fazer os seus (comandos, eventos, privada, música na call, arquivos) e um **bot de música** pronto (pasta, arquivos da sala, rádios). Aparecem com a etiqueta BOT e nunca viram admin.
- 🌐 **Site novo**, com a wiki inteira em português e inglês, busca e o guia de uso: https://rshacudevidro.github.io/telinha/

<!-- detalhes -->

### Todas as mudanças

- **Navegador**: `--web PORTA` sobe a página (WebCodecs: vídeo decodificado
  na placa; som e voz por um AudioWorklet com buffer curto; cursor desenhado
  na página) e um WebSocket que fala o mesmo protocolo. Quem entra pelo
  navegador é um membro normal (rota "navegador"): confirma cada quadro (o
  controle de atraso vale igual), diz o tamanho em que assiste e conversa no
  chat. Senha conferida em tempo constante; o navegador nunca vira admin.
  `--web-tunel` sobe o túnel rápido da Cloudflare (reinicia sozinho se cair)
  e divulga o link pra sala; `--web-link URL` pra quem tem domínio próprio.
  Ver docs/DEPLOY.pt.md.
- **Arquivos**: no servidor ficam no disco cifrados com ChaCha20 (a chave só
  existe na memória), com id sorteado; só baixa quem está no canal (ou os dois
  da conversa privada); somem depois de 2 h; 2 GB no total (`--arquivos`). O
  envio recua quando o atraso das confirmações sobe (como o LEDBAT). No app:
  barra de progresso, cartão no chat com baixar/abrir/pasta (executável só
  abre a pasta), downloads na pasta Downloads com `.parte` até terminar.
- **Resposta citando**: o trecho citado vem do histórico do servidor (ninguém
  forja citação) e quem foi respondido é avisado como numa menção.
- **Mensagem privada**: só os dois veem, em qualquer canal, fora do
  histórico; um app antigo (que mostraria pra todo mundo) não recebe.
- **AV1**: o NVENC na API 12 (o H.264/HEVC continua na 11.1, que roda em
  driver mais antigo); quem assiste decodifica pelo NVDEC (RTX 30 em diante)
  ou no navegador. Se o AV1 não abrir, a transmissão segue em HEVC/H.264.
  Clipes e gravações em AV1 saem em MP4 (av01).
- **Bots** (`sdk/python`, `bots/musica`): o bot se marca no `hello`
  (`feat_bot`) e aparece com a etiqueta BOT na lista e no chat (no app e no
  navegador); nunca vira admin, nem mandando o token do dono. No servidor
  dedicado, `--sem-bots` recusa todos e `--token-bots` pede um token só
  deles. O SDK fala o protocolo nativo (cifrado), reconecta sozinho, confere a
  identidade do servidor, toca som na call pelo ffmpeg (Opus estéreo de 20 ms,
  no ritmo) e manda/baixa arquivos; os testes dele rodam no CI contra o
  servidor recém-compilado. Guia, tutorial e referência no site.
- **Site** (GitHub Pages): gerado dos `.md` do repositório a cada push, com
  busca (Ctrl+K), índice da página, tema claro/escuro e o visual neon; docs
  novos de guia de uso, problemas comuns e bots.
- Os símbolos ▶ ⏸ ⏩ e afins agora carregam a fonte de emoji colorida (antes
  viravam "?").
- A pasta temporária de arquivos da sala criada pelo app não fica mais
  esquecida no /tmp.

## 3.2.0

Conversa com a 3.1 (as mensagens novas são ignoradas por app e servidor antigos).

### Destaques

- 🔄 **Atualiza sozinho** (Windows e Linux): saiu versão nova, o telinha mostra o que muda e instala com um clique (ou sozinho, se você quiser), depois de conferir a assinatura da release. As notas das versões antigas ficam no novo **histórico de versões** (Configurações → Sobre), e logo depois de atualizar aparecem as novidades.
- 🌐 **Mais jeitos de entrar de fora, sem serviço de terceiros**: além do UPnP, a porta no roteador abre também por NAT-PMP e PCP, e tem um guia de conexão, docs/CONNECTING.pt.md (abrir porta na mão, CGNAT, IPv6, VPN de jogo, túnel por SSH sem conta).
- 💬 **Canais, como no IRC**: um servidor, várias salas. Cada canal com o seu chat, e a **call** (voz e transmissões) é separada: dá pra ler um canal e continuar na call de outro. Canal pode ter senha, trava e tópico; os fixos sobrevivem a reiniciar.
- 🔐 **Identidade do servidor conferida**: o convite leva a impressão do servidor e o app confere antes de mandar qualquer coisa.
- 📝 **Markdown no chat**: blocos de código com botão de copiar, `código`, **negrito**, *itálico*, links; Shift+Enter quebra linha. Emoji colorido.
- 🖍️ **Cores e espessuras no pincel** (com marca-texto), esconder os desenhos dos outros, admin tira o pincel de alguém.
- 📊 **Estatísticas do servidor pro admin**: CPU, memória, banda, quem está atrasando e o gargalo provável, em português claro.
- ✨ **Tela inicial nova** com vitrine animada, e o quadro "chamando a galera de fora" mais limpo e com rolagem.
- 🎨 **Layout novo da sala**: barra no topo com quem está ao vivo, o palco no meio, uma cápsula de controles flutuante e um cartão só do lado com quem está na sala e o chat. Nada se sobrepõe, nem em janela pequena.
- 🖥️ **Botão de tela cheia** em cada transmissão; controles e cursor somem com o mouse parado.
- 🪟 **Windows**: Intel/AMD transmitem direto pela placa (processador de vídeo do D3D11 → Media Foundation), alt-tab não para mais a transmissão, janelas minimizadas aparecem na lista e a captura de som ficou mais firme.
- 🎙️ **Microfone baixo sobe sozinho** (ganho automático) e tem volume do microfone.
- 🛡️ **A sala aguenta** alguém entrando e saindo sem parar.
- 📜 **Log de depuração direto pro dono da sala**, e bem mais detalhe nele.

<!-- detalhes -->

### Todas as mudanças

- **Atualização sozinha**: a release traz o `SHA256SUMS` assinado com Ed25519
  (`SHA256SUMS.sig`, a chave fica com o CI); o app confere a assinatura com a
  chave pública que vem nele, baixa o executável da plataforma, confere o sha256
  e só então troca o próprio executável (Linux: rename atômico; Windows: o `.exe`
  em uso vira `.old`, apagado na próxima vez que abrir). "Reiniciar agora" abre
  de novo com os mesmos argumentos, depois que o antigo fecha (sala hospedada
  solta a porta antes). Se a pasta não deixa gravar (instalado como
  administrador), fica só o botão da página da release. Com o app aberto, checa
  de novo a cada 6 h. Opções: *Instalar as versões novas sozinho*, *Pular esta
  versão*.
- **O que muda, no seu idioma**: o aviso mostra todas as seções do changelog
  entre a sua versão e a nova (o `CHANGELOG` anexado à release, conferido pelo
  mesmo `SHA256SUMS`). Depois de atualizar, as *Novidades*; o histórico inteiro
  fica em Configurações → Sobre (os changelogs vão dentro do app).
- **Configurações na tela inicial** (engrenagem no canto): não precisa entrar
  numa sala pra trocar o idioma, a atualização etc.
- **NAT-PMP e PCP** (RFC 6886/6887) quando o roteador não responde ao UPnP: TCP e
  UDP, renovados na metade do prazo, devolvidos ao fechar; roteador que só fala
  PCP é reconhecido pelo erro de versão.
- **Guia de conexão** (`docs/CONNECTING.pt.md`, com link no app): IPv6, abrir a
  porta na mão passo a passo, como saber se é CGNAT e pedir IP público à
  operadora, Radmin/ZeroTier/Tailscale, túnel por SSH sem conta (Pinggy) e túnel
  reverso pra sua própria VPS. O comando do Pinggy entrou na lista do túnel
  próprio.
- **Texto desenhado no tamanho em que foi medido**: o ImGui arredonda o tamanho
  da fonte ao medir e o desenho não arredondava. O texto com markdown (chat,
  changelog) ficava com espaço sobrando entre as palavras e o sublinhado do link
  passava do texto.
- **A call é separada do canal de texto** (como no Discord): `/join` e o clique no
  nome do canal trocam só o chat; o fone de cada canal, `/call nome` ou o botão
  da cápsula entram/saem da call dele — onde ficam a voz e as transmissões (a
  sua transmissão vai junto pra call nova). Entrar na sala põe na call do canal
  de entrada; fora de call, o palco convida a entrar e transmitir entra
  sozinho. O painel mostra quem está no seu chat e, embaixo, quem está na sua
  call lendo outro canal. App antigo continua com chat e call juntos.
- **Admin dos canais**: clique direito num canal pra fixar, trancar (só admin
  entra), pôr senha (o painel pergunta quando alguém tenta entrar) ou tópico (no
  topo do chat); clique direito numa pessoa pra levar ela pra outro canal. Canais
  fixos com as configurações, banidos, silenciados e sem pincel ficam num arquivo
  de estado (`--estado`, do lado da chave por padrão) e voltam quando o servidor
  reinicia.
- **Identidade do servidor**: o servidor tem uma chave Ed25519 fixa e assina as
  duas metades de cada handshake logo depois dele (antes de o app mandar nome ou
  token de admin). O convite leva a impressão
  (`telinha://host!impressão#senha`) e o app exige ela; sem, lembra a primeira
  identidade vista naquele endereço e avisa (com o botão "Confiar na identidade
  nova") se ela mudar. A sala hospedada no app também tem chave fixa; o servidor
  dedicado usa `--chave` (padrão `/var/lib/telinha/servidor.key` ou
  `~/.config/telinha/servidor.key`, permissão 0600) e mostra a impressão.
- **Markdown no chat**: blocos de código entre ```` ``` ```` (fonte monoespaçada,
  a linguagem no canto, botão de copiar), `código`, **negrito**, *itálico*
  (inclinado na hora: a fonte não tem itálico) e links clicáveis. A caixa de
  mensagem é multilinha (Enter manda sem perder o foco, Shift+Enter quebra linha,
  cresce até ~7 linhas, 4000 bytes).
- **Emoji colorido** em nomes, chat e canais, com a fonte de emoji do sistema
  (Noto Color Emoji no Linux, Segoe UI Emoji no Windows) desenhada pelo
  FreeType. A fonte só é carregada quando aparece o primeiro emoji: quem não usa
  não gasta memória. Emoji compostos (família, tom de pele) aparecem na versão
  básica.
- **Clique direito numa mensagem**: copiar o texto ou responder (põe o `@nome` na
  caixa).
- **Escolher a imagem pelo seletor do sistema** no botão de anexar (portal no
  Linux, a janela de abrir arquivo no Windows); colar e arrastar continuam.
- **Pincel**: paleta embaixo da transmissão com 15 cores mais a sua, 4 espessuras
  (fina, normal, grossa, marca-texto), um botão pra esconder os desenhos dos
  outros (só pra você; também em Aparência) e a borracha dos seus. Cor e espessura
  vão em bits livres da mensagem de desenho (app antigo desenha na cor da pessoa).
  O admin pode tirar o pincel de alguém (os desenhos dela somem na hora; lembrado
  pela chave, como o silenciar) e devolver.
- **Canais (como no IRC)**: um servidor tem vários canais; cada um com o seu
  chat (histórico), lista de quem está nele, voz e transmissões (só dá pra
  assistir, apontar ou desenhar em quem está no seu canal). Troca pela lista de
  canais no painel da direita, pelo botão **+** (cria ou entra pelo nome), ou
  com `/join nome` (`/j`, `/canal`) no chat; `/canais` lista. A troca é na
  mesma conexão: a sua tela e a câmera vão junto (são anunciadas de novo no
  canal novo), e quem te assistia no canal velho para. Canal vazio some, a não
  ser que seja fixo. O servidor dedicado aceita `--canais "geral,jogos,..."`
  (canais fixos, o primeiro é o padrão; também `TELINHA_CANAIS`) e
  `--sem-canais-novos` (ninguém cria outros). A tela inicial ganhou o campo
  **Canal** (opcional), e o convite pode levar um:
  `telinha://host:7777/jogos#senha`. Reconectando, volta pro canal em que
  estava. App antigo continua funcionando (fica no canal padrão); app novo em
  servidor antigo só não mostra canais.
- **Estatísticas do servidor** pra quem entrou com o token de admin (botão de
  medidor no topo): CPU e memória do processo, banda saindo/chegando com
  gráfico de 2 minutos, gente (e quantos por UDP), canais, e por pessoa: canal,
  caminho, quanto recebe e manda, a fila de envio e se está atrasando ou
  recebendo metade. A parte "gargalos" explica o que está pegando (CPU do
  servidor, upload do servidor, a conexão de uma pessoa, alguém preso no
  TCP...). O servidor só mede com a janela aberta. Funciona no Linux e no
  Windows (e, com a sala dentro do app, avisa que os números são do app todo).
- **Tela inicial nova**: vitrine animada (uma telinha ao vivo com gente
  assistindo, reações subindo, mensagem do chat aparecendo) e um cartão com a
  escolha Entrar/Criar deslizando, campos com ícone e brilho no foco, e erro numa
  caixa. A animação só roda com o telinha em foco e alguém mexendo o mouse
  (congela depois de 12 s e o app volta a dormir), e dá pra desligar em
  Aparência. Em janela baixa o cartão rola.
- **O cartão "Criar sala" não treme mais**: a altura medida e a posição dele se
  corrigiam a cada quadro (posição em meio pixel).
- **"Chamando a galera de fora"** (sala vazia do anfitrião): link público e porta
  no roteador em dois cartões (um embaixo do outro em janela estreita), e a área
  toda rola — antes, em janela baixa, o fim ficava cortado sem ter como chegar.
  Abrir o "túnel próprio" rola até ele aparecer.
- **Layout novo da sala**: a barra lateral, a faixa da sala e o painel do
  usuário viraram uma barra no topo (sala, conexão, pílulas de quem está ao vivo
  — clique pra assistir — e cadeado/convite/chat/configurações na direita), o
  palco com as transmissões, uma cápsula flutuante (você, microfone, surdo,
  compartilhar, câmera, sair) e um cartão na direita com quem está na sala e o
  chat. Em janela estreita o cartão some (um botão traz de volta), as pílulas
  que não cabem viram "+N ao vivo" e a cápsula tira o seu nome e depois o texto
  do compartilhar. Tema padrão novo (azul tinta com destaque violeta). As
  reações do chat ficam embaixo da mensagem e quebram linha; as contagens
  apareciam erradas ("#") e foram consertadas.
- **Tela cheia** com botão na transmissão (além do clique duplo / F11); com o
  mouse parado um instante, os controles da transmissão e o cursor somem.
- **Windows, Intel/AMD sem passar pela CPU**: a captura DXGI recorta, escala e
  converte a tela pra NV12 no processador de vídeo do D3D11 e o Media
  Foundation codifica essa textura direto; a prévia também vai pela placa.
  Autoteste de cor contra a CPU ao abrir; qualquer falha (sem processador de
  vídeo, autoteste, encoder que não aceita textura, perdeu a tela) volta pro
  caminho da CPU. `TELINHA_SEM_D3DVP=1` desliga.
- **Alt-tab / jogo em tela cheia no Windows**: perder o acesso do DXGI (outro
  programa em tela cheia exclusiva, UAC, tela de bloqueio) é tentado de novo por
  30 s em vez de encerrar a transmissão, e se a transmissão parar sozinha o app
  recomeça (até 3 vezes por minuto).
- **Lista de janelas no Windows** mostra as minimizadas ("— minimizada");
  escolher uma restaura sem roubar o foco.
- **Som no Windows**: o WASAPI abre sem "hardware offloading" e tenta de novo
  com outras configurações (o erro "-2"); se capturar um programa só falhar,
  volta pra todo o som com aviso; aviso quando você exclui o som do próprio
  telinha sem querer. As mensagens da biblioteca de áudio vão pro log.
- **Microfone desmutando sozinho**: o silenciar do admin fica guardado pela
  chave da pessoa, então sair e voltar não tira mais.
- **Microfone baixo**: ganho automático (até +18 dB, medido só na fala pra não
  subir o ruído, desce rápido, nunca estoura) e volume do microfone (25–300%)
  nas configurações de voz.
- **A sala aguenta entra-e-sai**: quem ainda não disse o tamanho em que assiste
  não encolhe mais a transmissão de todo mundo; quem transmite só reduz depois
  de 10 s; pedidos de quadro-chave limitados a um por segundo; no máximo 6
  entradas a cada 30 s por pessoa (pela chave, ou pelo IP sem chave; não vale
  pro link público nem pra mesma máquina).
- **Memória minimizado**: a miniatura da própria tela não é mais pedida nem
  sobe pra placa com a janela minimizada (o driver da AMD juntava esses uploads
  sem trocar a tela: 200 MB → 900 MB em 90 s).
- **Log de depuração pro dono da sala**: terceira opção (além de gofile e
  webhook) que manda o log em pedaços pela própria conexão; o dono recebe em
  `logs-recebidos`, e o servidor dedicado com `--logs PASTA` (ou
  `TELINHA_LOGS`) guarda em disco. Um log por minuto, até 8 MB.
- **Log de depuração**: CPU por thread também no Windows (threads com nome),
  quadros-chave contados por motivo na linha da transmissão, teto de tamanho de
  quem assiste mudando, tempos da captura a cada 5 s, o som no começo (backend,
  saída, microfone padrão, se dá pra capturar um programa só), qual encoder do
  Media Foundation abriu (e quais recusaram), por que o microfone ligou/desligou
  e por que a transmissão parou.
- **Log de depuração no Windows**: não escreve mais por cima do começo do log
  das execuções anteriores (o arquivo ficava com pedaços de duas sessões), e as
  mensagens do código em C e das bibliotecas (miniaudio, encoder, captura)
  finalmente entram nele: num programa de janela elas se perdiam. Quando a
  captura do som falha, o log ganha um teste passo a passo do WASAPI (formato da
  saída e o código de cada tentativa); o motivo de o encoder recusar a textura
  também vai junto.
- **Convite colado no campo do nome** vai pro endereço da sala (antes a senha
  virava o nome, à vista de todo mundo); o servidor também troca um nome assim
  por "anônimo", mesmo de app antigo. O convite pego da área de transferência
  guarda a impressão do servidor (antes ficava só endereço e senha).
- **Rede congestionada com alguém pedindo quadro-chave**: o encoder ficava
  girando sem parar (um núcleo inteiro) até a rede folgar; agora espera o
  próximo quadro.
- **Qualidade automática subindo** dizia "o PC não estava dando conta"; agora
  diz que folgou. O mesmo aviso repetido (clicar várias vezes na câmera ocupada)
  renova o que já está na tela em vez de empilhar.
- **Servidor no systemd**: a chave da identidade vai pro `StateDirectory=` (com
  `DynamicUser` a identidade mudava a cada reinício).

## 3.1.0

Conversa com a 3.0 (os campos novos são opcionais).

### Destaques

- 🚀 **Direto pela placa de vídeo**: transmitir e assistir sem passar pela CPU na NVIDIA (Linux e Windows) e na Intel/AMD no Linux. Uma transmissão 1080p60 custa uns 20% de um núcleo pra quem transmite.
- 📡 **Vídeo, som e voz por UDP**: um pacote perdido não segura mais tudo que vem atrás, e a voz nunca espera o vídeo.
- 🎞️ **HEVC** na NVIDIA quando todo mundo que assiste consegue decodificar: menos banda pela mesma qualidade.
- 🖱️ **Cursor fora do vídeo** e **transmissão no tamanho de quem assiste**: menos placa de vídeo e menos rede pra todo mundo.
- ⌨️ **Atalhos globais**, **apertar pra falar**, **clipes de 5 s a 10 min**, print e desenho por cima da transmissão.
- 🌐 **Interface em inglês**, temas novos e o seu próprio CSS.
- 🐧 **Roda em distro Linux mais antiga**, com instalador de uma linha.

<!-- detalhes -->

### Todas as mudanças

- **Binário Linux roda em distro mais antiga**: compilado contra a glibc 2.31 (Ubuntu/Pop!_OS 20.04 em diante) e com a GLFW embutida, sem depender da GLFW da distro (a 3.3 do Ubuntu 22.04/24.04 era velha demais). X11 ou Wayland continua sendo escolhido na hora de rodar.
- **Instalador de uma linha no Linux** (`install.sh`): baixa a última versão,
  confere o SHA256, põe o telinha no menu de aplicativos e abre os convites
  `telinha://`.
- As estatísticas caem pra zero quando a imagem para ("sem imagem nova há N s"),
  em vez de mostrar o último valor. O relatório de travamento leva o commit e o ID
  da execução, anexa só o log daquela execução, e cada versão publica os símbolos
  certos.
- **Vídeo, som e voz por UDP**: um pacote perdido não segura mais tudo que vem
  atrás (no TCP, a voz ficava presa atrás de um quadro de vídeo, e perda no
  fim de uma rajada custava ~200 ms). Quem recebe pede de volta só o pedaço
  que faltou; som e voz não esperam ninguém. Com 5% de perda simulada nos dois
  sentidos, nada se perdeu de vez e o atraso ficou em ~50 ms. Se o UDP não
  passa (link público, firewall), fica no TCP sozinho; a porta no roteador
  (UPnP) abre o UDP também.
- **HEVC na placa de vídeo** (NVIDIA): mesma qualidade com bem menos banda
  (+4 dB num teste de texto rolando a 2 Mbit/s). A sala negocia: só vai em
  HEVC se todo mundo que assiste decodifica; entrou alguém que não, volta pro
  H.264 na hora, sem ninguém perder a imagem. Clipes e gravações em HEVC
  também.
- **Placa de vídeo pra assistir no Windows** com qualquer placa (Media
  Foundation/DXVA: Intel, AMD, NVIDIA), não só NVIDIA.
- **Placa de vídeo no Linux com Intel/AMD** (VA-API): decodificação bit a bit
  igual à do openh264/ffmpeg; codificação com um autoteste ao abrir (se o
  driver gerar lixo, o telinha percebe e fica no openh264).
- **Som de um programa só**: na janela de compartilhar, escolha entre todo o
  som do computador, só o da janela que está sendo compartilhada, um programa
  que está tocando agora (Spotify, navegador, jogo...) ou nenhum — dá pra
  trocar com a transmissão rolando.
- **Chat**: imagens (cole com Ctrl+V ou arraste o arquivo pra janela; abre em
  tela cheia com um clique), reações (curti, amei, haha, fogo, uau, triste) e
  menções (`@nome`) com Tab pra completar, destaque e notificação. A imagem vai como um
  quadro de vídeo: nada de leitor de PNG/JPEG exposto à rede.
- **Aviso de versão nova**: se alguém na sala estiver numa versão mais nova,
  você fica sabendo; e o app pode perguntar ao GitHub ao abrir (desligável).
  A mensagem de "versão diferente" agora diz quem precisa atualizar.
- Configurações e janela de compartilhar rolam em tela baixa (os botões do fim
  não somem mais).
- **Interface em inglês** (automático pelo idioma do sistema, ou escolhido nas
  configurações). Os textos que vêm do servidor (avisos do chat, motivos de
  recusa) também são traduzidos.
- **Configurações em páginas** (Geral, Aparência, Voz, Câmera, Desempenho,
  Depuração, Sobre), numa janela mais larga com barra lateral.
- **Ícone novo**: um husky espiando por cima da tela (um olho azul e um
  castanho).
- **Excluir programas do som**: compartilhando "todo o som", dá pra deixar
  programas de fora (o Discord, por exemplo, pra quem assiste não ouvir a
  própria voz de volta). No Windows o sistema só deixa excluir um processo
  por captura, então o telinha captura cada programa tocando e mistura.
- **Qualidade automática**: se o PC não dá conta do fps escolhido, a
  transmissão desce a resolução um degrau (1080p → 900p → 720p...) e volta
  sozinha quando sobra folga; quem transmite é avisado. Desligável em
  Desempenho.
- **Testar meu PC** (Desempenho): uns segundos medindo encoder na CPU e na
  placa e o decoder, com a resolução/fps sugeridos e um botão pra usar.
- **Relatório de travamento**: se o app cair, ele anota o motivo e a pilha;
  na próxima abertura pergunta se manda (gofile ou webhook, igual ao log).
- **Tema personalizado**: escolha fundo, painéis, destaque, texto, verde e
  vermelho (o resto sai delas), ou **cole um CSS** e o telinha lê as
  variáveis do `:root` (`--bg-dark`, `--neon-purple`...); dá pra copiar o
  tema como CSS, ou apontar pra um **arquivo .css** que o telinha acompanha
  (salvou o arquivo, o tema muda; uma thread olha a cada 1,5 s e só monta o
  tema se o conteúdo mudou). Fira Code nos temas pwnd, **tamanho da interface** (80% a
  150%) e **efeito CRT** opcional (linhas de tela antiga, sem cobrir o vídeo).
- **Atalho global pra salvar clipe** (Geral → Clipes): uma tecla ou botão do
  mouse que salva o clipe da transmissão em destaque com o jogo em foco
  (Windows e X11; no Wayland, com o telinha em foco).
- **Print de uma transmissão** (botão no quadro): PNG na resolução cheia,
  na pasta dos clipes.
- Gravação com a tela parada no fim não sai mais curta: o último quadro dura
  até a hora em que você parou (e o som vai até lá). Se o pedido de quadro
  completo pra começar a gravação se perder, é pedido de novo.
- **Duração do clipe** escolhível (15 s, 30 s, 1, 2 ou 3 min). Com clipe
  curto, quem assiste pede um quadro completo mais seguido, pro clipe começar
  perto do tempo pedido.
- **Transmitir só um pedaço da tela**: no quadro da sua transmissão, o botão
  de recortar deixa arrastar um retângulo em cima da própria tela (botão
  direito volta pra tela inteira).
- **Desenhar por cima da transmissão**: quem assiste (ou quem transmite) risca
  em cima do vídeo, todo mundo que está vendo aquela tela vê, e o traço some
  sozinho em alguns segundos (botão direito apaga os seus).
- **Apertar pra falar** (Configurações → Voz): a voz só sai com a tecla (ou
  botão lateral do mouse) apertada, valendo com o jogo em foco no Windows e
  no X11; no Wayland, com o telinha em foco.
- **Voz mais resistente a perda**: FEC do Opus (um pacote perdido é
  recuperado pelo seguinte).
- **Temas** (Configurações → Tema, troca na hora): Escuro (o de sempre),
  Claro, pwnd (preto com fúcsia e roxo neon e verde de terminal, cantos quase
  retos), pwnd claro, Nord e Drácula. O texto dos botões escolhe sozinho entre
  branco e escuro pelo contraste.
- **Log de depuração** (Configurações → Depuração): grava num arquivo tudo que
  ajuda a achar um problema de desempenho — sistema, processador, memória,
  placas de vídeo, driver, OpenGL, monitores, configurações (sem senhas) e, a
  cada 2 s, CPU do app e do computador (no Linux, por thread), memória, fps e
  tempo de quadro da interface, ping/fila/UDP da sala, e cada transmissão
  assistida (fps, resolução, banda, codec, decoder, tempo de decodificação,
  atraso) ou enviada (captura, encoder, tempo de codificação, banda alvo,
  congestionamento), além dos avisos, eventos e das mensagens internas de
  depuração. Um botão manda o log: pelo **gofile.io** (sem conta; volta um
  link pra copiar) ou por um **webhook** (Discord etc.: o arquivo chega no
  canal). Fica ligado entre aberturas até desligar; o arquivo é cortado se
  passar de 24 MB.

**Desempenho e memória** (medido antes/depois nos mesmos cenários):

- **Transmitir sem passar pela CPU no Windows** (NVIDIA): a textura do DXGI é
  recortada e escalada num kernel CUDA e vai direto pro NVENC. Qualquer falha
  volta pro caminho da CPU.
- **Transmitir sem passar pela CPU no Linux com Intel/AMD** (VA-API): o DMA-BUF
  do compositor vira uma superfície, a placa recorta, escala e converte pra NV12,
  e o encoder lê direto. Um autoteste de cor roda ao abrir; qualquer falha volta
  pra CPU.
- **Cursor fora do vídeo**: quem assiste desenha a seta. Mexer o mouse com a tela
  parada não manda nenhum quadro (precisa de todo mundo que assiste na 3.1).
- **Transmissão no tamanho de quem assiste**: se todo mundo vê você num
  quadradinho da grade, não vai 1080p. Sobe na hora em que alguém aumenta e desce
  3 s depois. A gravação sobrevive à mudança de resolução.
- **Transmitir sem passar pela CPU** (Linux + NVIDIA): o quadro que o
  compositor entrega na placa (DMA-BUF) é recortado, escalado e ganha o
  cursor ali mesmo, e vai pro NVENC por CUDA — nada é lido de volta pra
  RAM. Antes cada quadro 1080p custava uma leitura de 3-5 ms mais uma cópia
  de 8 MB pro encoder; medido em 1080p: 4,7 ms → 0,3 ms de CPU por quadro.
  A prévia da própria tela sai pequena, direto da placa. Se o encoder for
  outro (VA-API, software) ou o compositor mandar memória comum, continua
  como antes. A preparação da placa (shader, registro no CUDA, buffers) é
  feita numa thread à parte com um contexto GL compartilhado: feita na
  thread do PipeWire, ela segurava os buffers do portal por ~80 ms, o portal
  desistia do DMA-BUF e a captura morria ou trocava de caminho no meio.
  Se a captura muda de caminho no meio (a placa falhou, o compositor
  renegociou o formato), o quadro da placa e o quadro pela CPU têm sinais
  separados — antes, um quadro da placa podia ser lido como se estivesse na
  memória, e o app caía (SIGSEGV na escala do quadro).
- **Assistir sem passar pela CPU** (NVIDIA, Linux e Windows): o quadro do
  NVDEC vai direto pra textura que aparece (CUDA ↔ OpenGL), sem as duas
  cópias de 3 MB por quadro (placa → RAM → placa). Quem assiste 1080p60 com
  NVIDIA gasta uns 3% de um núcleo.
- **Interface não fica mais a 60 q/s parada**: o campo do chat com foco
  contava como "atividade" e impedia o laço de dormir (no log do usuário a
  interface redesenhava 60 vezes por segundo o tempo todo).
- Ninguém assistindo (e sem gravar): a captura nem lê o quadro do
  compositor (antes lia 60 vezes por segundo a 3-5 ms cada, pra jogar fora).
- Threads com nome no log de depuração (captura, encoder, decoder, rede,
  udp, sala-…), em vez de "telinha" seis vezes.
- **Atalhos** (página nova nas configurações): salvar clipe, microfone,
  surdo, transmitir/parar, print e um que liga/desliga todos os outros. Cada
  um aceita qualquer tecla, combinação (Ctrl+Shift+K) ou botão do meio/
  laterais do mouse, e vale com o jogo em foco (Windows e X11; no Wayland só
  com o telinha em foco).
- **Duração do clipe livre** (5 s a 10 min), além dos botões de 15 s a 3 min.
- Ctrl+M (Ctrl+D) configurado também como atalho do microfone (surdo): um
  aperto não liga e desliga ao mesmo tempo (o Ctrl+M de sempre dá lugar ao
  atalho).
- No inglês, os botões "30 q/s"/"60 q/s" saem como "30 fps"/"60 fps".
- Ícone novo (um husky neon espiando por cima de um terminal) e README em
  inglês, com a versão em português em `README.pt.md` e prints novos.
- **Menos placa de vídeo pra assistir**: a conversão de cor do vídeo sai no
  tamanho em que ele aparece na tela (um 1080p num quadradinho não converte
  1080p), e quem não está aparecendo (outro em destaque, minimizado) não
  converte nada; se o quadro crescer com a imagem parada, reconverte dos
  planos que já estão na placa. Duas transmissões em grade: 155% → 72% de
  CPU no teste com OpenGL em software (no PC de verdade isso é trabalho da
  placa).
- **Encoder da placa: leve, equilibrado ou qualidade** (Desempenho). O
  padrão agora é o equilibrado (preset P3 do NVENC, antes P4); o leve usa P1
  e desliga o AQ, que roda nos núcleos CUDA — os mesmos do jogo.
- **Limite de quadros da interface** (Desempenho; 60 por padrão): mexer o
  mouse num monitor de 144 Hz não redesenha 144 vezes por segundo.
- Som da transmissão fura a fila de envio (antes esperava atrás de um quadro
  inteiro: um IDR de 60 KB a 2 Mbit/s segurava ~240 ms de som no TCP).
- Minimizado, as transmissões não sobem mais pra GPU (só a que está numa
  janela flutuante).
- Encoders de placa Intel/AMD (VA-API no Linux, Media Foundation no
  Windows): a conversão pra NV12 agora é vetorizada e dividida entre os
  núcleos (era C escalar numa thread só), e no VA-API vai direto pra memória
  do driver, sem o buffer intermediário. 1080p no i5-2400S: 3,5 → 2,5 ms por
  quadro (essa CPU já está perto do limite da memória; em CPU mais nova o
  ganho é maior), mais a cópia de ~3 MB que sumiu.
- Quem assiste: o decode converte o quadro sem trava e a interface sobe pra
  GPU sem segurar o decode (buffer triplo), sem engasgos de um esperando o
  outro.

- Transmitindo sem ninguém assistindo: nada é codificado nem enviado (a
  captura cai pra 5 q/s, só pra prévia) — de ~312% pra ~23% de CPU no teste.
- Som, voz e quadros que chegam não redesenham mais a interface inteira (só o
  quadro já decodificado, e quem começa a falar); animações, avisos e contagens
  pedem o próximo redesenho em vez de redesenhar sem parar; minimizado não
  desenha. Assistindo uma tela parada com som: ~47% menos CPU.
- Sala parada: de ~246 pra ~65 despertares/s (UDP dorme até ter trabalho; ping,
  UPnP e saída de som acordam bem menos; a saída de som pausa depois de 5 s de
  silêncio, deixando placa e fone Bluetooth dormirem).
- A miniatura da própria tela só é gerada quando aparece, a 15 q/s, e a
  textura é atualizada no lugar; o cancelamento de eco não roda com a caixa
  muda; o chat só monta as linhas visíveis.
- Memória: a sala que você fecha é liberada de verdade (antes ficava com o
  histórico e as imagens); um contexto CUDA compartilhado em vez de um por
  transmissão (~37 MB a menos cada); a glibc devolve a memória depois de parar
  transmissão/câmera (antes crescia ~15 MB a cada liga/desliga); imagens do
  chat em miniatura (a inteira só na tela cheia) e no máximo 24 MB guardados;
  o buffer de clipes respeita o teto mesmo sem quadro-chave novo.
- Rede: a escritora junta numa chamada só o que já está na fila; buffers que
  cresceram por causa de uma mensagem grande voltam ao normal.
- Windows: o timer de 1 ms só fica ligado transmitindo ou hospedando.

## 3.0.0

Protocolo v6 (não conversa com a 2.x: todo mundo precisa atualizar).

**Consertos que vieram de uso de verdade**

- **Volume da transmissão funciona**: os botões por cima do vídeo (volume,
  mudo, destacar, parar) sumiam no clique porque eram desenhados só enquanto o
  mouse estava "em cima" do vídeo — e clicar num botão tirava o "em cima" do
  vídeo. Agora eles ganham o clique de verdade.
- **Fechar a sala derruba todo mundo na hora**, inclusive quem entrou pelo link
  público, com o aviso "o dono fechou a sala" (antes a conexão do túnel ficava
  pendurada e parecia que o link público era de mentira). O servidor espera a
  mensagem de despedida sair antes de fechar o socket.
- **Cada pessoa mostra por onde entrou**: rede local, internet (porta no
  roteador), IPv6 ou *via link público* — dá pra ver que o túnel é de verdade.
- **O programa morre ao fechar a janela** (antes, destrutores do driver da
  NVIDIA/PipeWire podiam travar a saída e o processo ficava vivo).

**Novidades**

- **Dono da sala é admin de verdade**: expulsar, banir (vale pra reconectar),
  silenciar, parar a transmissão de alguém, dar/tirar admin e trancar a sala
  (ninguém novo entra). Admin promovido não mexe em outro admin; ninguém mexe
  no dono. "Sair" de quem hospeda pergunta antes (fecha a sala pra todos).
- **Convite com vários caminhos**: `telinha://IP:porta,[IPv6]:porta,bore.pub:N#senha`.
  Quem entra tenta todos quase juntos e fica com o primeiro que responder como
  sala do telinha — quem tem IPv6 entra direto, quem não tem cai no link
  público sozinho.
- **Convite colado sozinho**: copiou um `telinha://…`, abriu o telinha, o campo
  já vem preenchido.
- **Câmera (webcam)** como uma transmissão a mais (PipeWire no Linux, inclusive
  MJPEG; Media Foundation no Windows). Escolha da câmera e 480p/720p/1080p nas
  configurações, trocando na hora sem derrubar quem assiste.
- **Zoom na transmissão**: roda do mouse aproxima, arrastar move, botão de
  *seguir o cursor* (o zoom anda junto com o mouse de quem transmite) e um
  minimapa. O transmissor manda a posição do cursor junto de cada quadro.
- **Ponteiro "olha aqui"**: liga o modo ponteiro e clica no vídeo — aparece um
  círculo com seu nome pra todo mundo que está vendo aquela transmissão.
- **Clipe dos últimos 30 s** (botão de tesoura) e **gravação em MP4**, sem
  recodificar nada: o H.264 que chega é guardado como veio (com o som). Vale pra
  quem assiste e pra própria transmissão. Pasta: Vídeos/telinha.
- **Janela flutuante** (picture-in-picture): uma transmissão numa janelinha por
  cima das outras, com volume; duplo clique volta. No Hyprland, regra de janela
  pelo título `telinha · …`.
- **Histórico do chat**: quem entra depois vê as últimas 50 mensagens (separadas
  por uma linha "mensagens de antes de você entrar").
- **Notificações do sistema** com o telinha em segundo plano: mensagem no chat,
  alguém ao vivo, alguém entrou (Linux: notificação do desktop; Windows: balão
  na bandeja + ícone piscando na barra de tarefas).
- **Windows: compartilhar só uma janela** (Windows.Graphics.Capture; PrintWindow
  de reserva onde não tiver), não só o monitor inteiro.
- **Windows: encoder na placa de qualquer marca** (Intel Quick Sync, AMD, NVIDIA)
  pelo Media Foundation quando não tem NVENC; openh264 se nada der. Encoder que
  ignora pedido de quadro-chave (alguns drivers) é recriado a cada pedido, pra
  quem entra depois não ficar com tela preta.

**Testes**

- **Testes de interface de verdade** (`tools/qa/run_qa.py`): o app roda em telas
  virtuais escondidas (Xvfb) e um robô clica nos botões pelo X11 e confere o
  estado que o app exporta (`TELINHA_QA=pasta`): volume da transmissão, fechar
  a sala, link público (com bore de mentira), menu de admin, câmera de teste,
  tela inicial, controles da sala, UPnP (roteador de mentira), reconexão,
  microfone de teste, convite colado, zoom e ponteiro, notificações, clipes e
  gravação (conferidos com ffprobe), janela flutuante, convite com vários
  caminhos e o `.exe` no wine (janela única, encoder). Nada aparece na sua tela,
  toca na sua caixa, abre seu microfone/câmera ou mexe no seu roteador.

## 2.1.0

- **Porta aberta no roteador (UPnP)**: conexão direta pra galera de fora, sem
  túnel no meio — menos atraso que o link público (que passa por outro
  continente) e sem o limite de banda dele. Detecta CGNAT da operadora e avisa
  (aí o link público é o caminho). No servidor dedicado: `--upnp`. A porta é
  renovada enquanto a sala está aberta, fechada quando ela fecha, e some
  sozinha em até 1 h se o app cair.
- **Espectador lento não derruba mais a qualidade de todo mundo**: a
  transmissão sai em duas camadas temporais e o servidor passa a mandar só
  metade dos quadros (os que os outros usam de referência) pra quem não está
  dando conta — por banda ou por CPU no decoder. Teste de carga com 8
  espectadores + 1 num link de 2 Mbit/s: a taxa da sala ficou em ~89% (antes
  caía pra 50%) e o lento com ~90 ms de atraso (antes ~360 ms), a 15 q/s.
- **Cancelamento de eco** (SpeexDSP) na voz: dá pra falar com caixa de som em
  vez de fone sem a sala se ouvir de volta. A referência é o que o mixer
  acabou de tocar; um detector de atraso acha onde o eco está (até 500 ms:
  caixa Bluetooth funciona) e alinha a referência; a deriva entre os relógios
  da caixa e do microfone é medida e compensada (reamostragem), o que vale uns
  15 dB a mais quando eles são dispositivos diferentes (ex.: microfone USB +
  placa onboard); e o resto de eco não abre o portão de voz. Testado de ponta
  a ponta num PipeWire isolado: o eco para de vazar em ~2 s de fala do outro
  lado. Liga/desliga nas configurações (ligado por padrão).
- Tela parada não deixa mais o espectador preso na imagem velha depois de um
  recomeço: o servidor pede o IDR sozinho (antes esperava o próximo quadro do
  transmissor, que com a tela parada não vinha).
- Sensibilidade do microfone muda na hora (antes só reabria o microfone em
  alguns casos e a mudança podia se perder); sons de aviso tocam mesmo com
  "surdo" ligado (dá pra ouvir o surdo ligando).
- Robustez: o servidor ignora `watch` de quem não existe (a lista não cresce
  sem limite), recusa entrada no meio do fechamento da sala, e descarta voz
  vazia; o mixer não abre a saída de som duas vezes quando duas transmissões
  chegam juntas; a captura do PipeWire aguenta grafos grandes (4096 portas).
- **Voz na sala, tipo Discord**: microfone com supressão de ruído (RNNoise) e
  ativação por voz, Opus 40 kbit/s. Anel verde em quem fala, ícones de
  microfone desligado e "surdo" na lista, botões de microfone/surdo no painel,
  volume da voz por pessoa (clique direito), escolha de microfone e
  sensibilidade com medidor nas configurações. O microfone começa desligado
  (opção pra entrar com ele ligado). A voz fura a fila do vídeo.
- Painel de baixo no estilo do Discord: faixa com "Compartilhar tela" e sair;
  microfone, fone e configurações no painel do usuário.
- Chat: o que se digitava logo depois do Enter perdia a primeira letra (a
  caixa perdia o foco e só voltava quadros depois). Agora ela continua ativa
  e é esvaziada no mesmo quadro do Enter.
- Atalhos Ctrl+M (microfone) e Ctrl+D (surdo); contorno verde na transmissão
  de quem está falando; sons de aviso sintetizados (entrou/saiu, ao vivo,
  microfone — dá pra desligar); volume da voz de cada pessoa lembrado pelo nome.

- Controle de atraso de ponta a ponta (protocolo v5): confirmação de cada frame
  nos dois trechos (transmissor → servidor → espectador). O atraso fica
  limitado mesmo atrás de túneis com buffer enorme (ngrok, bore…).
- Controle de taxa novo (`ratectl.zig`): desce de leve quando o atraso começa a
  crescer, pula quadro quando atrasa de verdade, sobe rápido até perto do teto
  e depois só sonda. IDR grande não derruba a qualidade.
- Espectador que não dá conta: recomeça de um IDR com espera crescente (a sala
  não enche de IDR) e pede taxa menor ao transmissor — até a metade se for só
  ele, o quanto precisar se for a maioria (ex.: upload de quem hospeda a sala).
- Fila do decoder por tempo (150 ms) em vez de 3 quadros: um IDR grande não
  causa mais recomeço; quadros atrasados são decodificados sem ir pra tela.
- Linux: `TCP_NOTSENT_LOWAT` em vez de buffer de envio fixo.
- `zig build loadtest`: teste de carga com link lento, maioria lenta e túnel ruim.
- Captura no Wayland por **DMA-BUF**: o compositor copia a tela GPU→GPU, sem
  ler a imagem de volta pra RAM no próprio loop de renderização (era isso que
  travava o mouse de leve enquanto compartilhava). A leitura acontece na thread
  do telinha, via EGL carregado em tempo de execução; sem EGL/suporte, volta
  pra memória compartilhada sozinho.
- O limite de fps agora vai no `maxFramerate`, que é o que o portal do
  Hyprland usa: antes ele copiava a tela na taxa do monitor (ex.: 144x/s)
  mesmo transmitindo a 30 fps.
- Memória compartilhada em 24 bits e 10 bits por canal (monitor HDR/10 bits)
  é aceita e convertida; antes a negociação falhava nesses casos.
- Erro claro se o compositor aceitar compartilhar mas não mandar nenhum quadro.
- `zig build captest`: diagnóstico da captura (método, formato, fps real,
  custo por quadro, salva um quadro em PPM).
- **Link público embutido**: *Criar link público* abre um túnel pelo protocolo
  do bore (bore.pub), sem instalar nada; o convite já sai com o endereço.
  Sala pública sempre tem senha (criada se faltar). Reconecta pedindo a mesma
  porta. Também no servidor dedicado: `telinha-server --publico`.
- A opção de áudio agora é lembrada entre execuções (era salva mas não lida).
- **NVENC com bem mais qualidade** (medida com PSNR no `zig build bench`):
  perfil High + CABAC + transformada 8x8, preset P4 (até 1080p60), taxa média
  = alvo (era 75%) e IDR com folga no VBV. Numa tela de código em 1080p: de
  ~37 para 57 dB, e o quadro completo que sai quando alguém entra na sala deixou
  de ficar borrado (34 → 45 dB). O decoder do openh264 agora solta a imagem na
  hora também em perfil High (FlushFrame).
- `zig build bench` mede qualidade (PSNR) x tempo por encoder/preset,
  inclusive com uma captura de tela de verdade.
- **Linux: áudio sem eco e sem silenciar o que você assiste.** A captura liga
  cada aplicativo direto numa entrada do telinha no grafo do PipeWire, menos o
  próprio telinha (antes: monitor da saída, que pegava tudo, e o app silenciava
  o que você assistia enquanto compartilhava áudio). `zig build audiotest`.

## 2.0.0

Reescrita completa.

- Interface nova estilo Discord (Dear ImGui): salas, chat, membros, várias transmissões em grade, destaque, modo cinema.
- Qualquer pessoa da sala transmite e assiste; Linux ↔ Windows nos dois sentidos.
- Vídeo H.264: NVIDIA NVENC/NVDEC quando disponível, openh264 (SIMD, multithread) como alternativa; conversão de cor de quem assiste num shader.
- Reconexão automática com retomada da transmissão e de quem você assistia.
- Áudio do computador junto com a tela (Opus, 10 ms, volume e mudo por transmissão).
- Pipeline em duas threads (captura ∥ encode), controle de banda adaptativo, descarte de atraso por espectador.
- Criptografia X25519 + ChaCha20-Poly1305 com a senha da sala na derivação das chaves.
- Captura: PipeWire/xdg-desktop-portal (Wayland), X11, DXGI (Windows); no Hyprland o cursor é desenhado pelo telinha pra não deixar o mouse com lag.
- Latência de ponta a ponta medida e mostrada nas estatísticas.
- Servidor dedicado estático (`telinha-server`, Linux x86_64/aarch64), Docker, systemd.
- Admin com expulsão, convites `telinha://`, configurações salvas.
- Testes de unidade e integração, benchmark, CI no GitHub Actions.

## 1.0.0

- Primeira versão: um servidor Linux (wlr-screencopy) e um visualizador Windows, JPEG por tiles.
