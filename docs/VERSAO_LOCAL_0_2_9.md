# Definitive Downloader 0.2.9 (local): indicador de carregamento

Versão de 04/12/2026, logo depois da 0.2.8 (`docs/VERSAO_LOCAL_0_2_8.md`). Não há release nem tag.

## Pedido

"A prévia do SoundCloud demora muito de tocar": o usuário pediu uma regra para que esperas de vários segundos mostrem que algo está carregando, sem deixar o usuário perdido. O mesmo vale para o botão Ouvir da candidata na Conferência.

## Antes

- O player só desabilitava os botões enquanto carregava.
- A barra continuava em "Selecione uma música" (ou na faixa anterior) até o áudio chegar.
- O botão Ouvir clicado não mudava.
- Ouvir SoundCloud ou YouTube leva segundos, porque o motor prepara o endereço do áudio. No SoundCloud, ele ainda junta os pedaços do HLS num m4a.

## Regra (AGENTS.md, Design)

- Toda ação com espera de segundos mostra progresso imediatamente, no controle clicado e no local onde o resultado aparece.
- O controle fica desabilitado durante a espera.
- A espera mostra o motivo quando ele é previsível.

## Implementação (Windows e Android, interface compartilhada)

- **`MusicPlayerController`**:
  - `loadingTitle` (título · artista), `loadingLabel` (motivo) e `loadingKey`, que identifica o botão que iniciou a espera;
  - `waiting` (carregando ou em buffering);
  - `loadingTrack`, `loadingCandidate` e `loadingFound`;
  - `waitLabel(kind)`:
    - SoundCloud: "Preparando o áudio do SoundCloud. Pode levar alguns segundos…";
    - YouTube/YouTube Music: "Preparando o áudio do YouTube. Pode levar alguns segundos…";
    - Deezer: "Carregando a prévia…";
    - arquivo local: "Abrindo o arquivo…";
    - playlist: "Abrindo a playlist…".
  - Os textos de espera se apagam quando o áudio abre ou quando falha.
- **`LoadingIcon`** (componente compartilhado em `listening_actions.dart`): o ícone vira um indicador circular do mesmo tamanho.
- **Onde aparece**:
  - Ouvir da Conferência e de Informações (`ListeningActions`): indicador e "Carregando…", com o botão desabilitado;
  - botão de ouvir da linha da faixa;
  - Ouvir da Pesquisar;
  - barra do player: título do que está carregando, motivo no subtítulo e play como indicador, também durante buffering.
- Esses botões passaram a ouvir o player (`ListenableBuilder`), porque `PlayerScope` não reconstrói ninguém quando o estado do player muda.

## Testes

- `listening_actions_test`, teste novo com carregamento segurado:
  - o botão Ouvir e o play da barra mostram o indicador (2);
  - aparecem "Carregando…", o título · artista e o motivo;
  - o botão fica desabilitado;
  - ao terminar, tudo volta ao normal e a faixa aparece;
  - os textos de SoundCloud, YouTube e arquivo local estão conferidos.
- Player, pesquisa, interação de faixas e layouts desktop/mobile: 49 testes aprovados. Análise sem problemas.
- **Não mudou**: o tempo do SoundCloud em si. O motor ainda prepara o áudio inteiro antes de tocar.
