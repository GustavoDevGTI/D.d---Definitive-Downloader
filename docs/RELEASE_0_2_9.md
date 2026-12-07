# Definitive Downloader 0.2.9 — Windows e Android

Reúne as versões locais 0.2.6 a 0.2.9: motor musical mais rápido, download Deezer feito pelo próprio app, Ouvir de YouTube Music e SoundCloud fora da Pesquisar, o player voltando a tocar playlists e indicador de carregamento em toda espera. Instalador Windows x64 e APK Android ARM64 da mesma versão.

## Player volta a tocar playlists (Android 0.2.5 e Windows)

- **O problema**: tocar uma playlist mostrava "Nenhum arquivo disponível nesta playlist", e ouvir uma faixa baixada mostrava "Não foi possível ouvir esta fonte".
  - No Android, o defeito estava na 0.2.5 publicada.
  - No Windows, apareceu nas versões locais 0.2.6 e 0.2.7, sem release.
- **A causa**: a leitura das faixas no banco roda em outra linha de execução (isolate) e levava junto, sem precisar, a ligação com o motor musical, que não pode ser enviada para lá.
- **Agora**: só os dados das faixas atravessam, e o resto é montado depois. Um teste reproduz o defeito antigo e passa com a correção.

## Indicador de carregamento

- Ouvir no SoundCloud ou no YouTube leva alguns segundos, porque o motor prepara o áudio. Antes, nada mudava na tela durante essa espera.
- **Agora**, no botão clicado (Ouvir da Conferência, de Informações, da linha da faixa e da Pesquisar):
  - o ícone vira um indicador girando;
  - o texto passa a "Carregando…";
  - o botão fica desabilitado, para um segundo clique não começar outra escuta.
- **Na barra do player**:
  - aparece o título do que está carregando;
  - o motivo da espera, por exemplo "Preparando o áudio do SoundCloud. Pode levar alguns segundos…";
  - o play vira o indicador, também quando o áudio para para carregar.
- O tempo de preparo do SoundCloud em si não mudou.

## Ouvir YouTube Music e SoundCloud em mais lugares

- Desde a 0.2.4, o player toca a música inteira de YouTube, YouTube Music e SoundCloud, mas só na Pesquisar.
- **Agora** o botão **Ouvir** aparece também na Conferência, nas linhas da playlist e em Informações.
- Ouvir continua sem aceitar a correspondência e sem iniciar download.

## Motor musical mais rápido

- **Só carrega o que usa**: cada operação importa apenas o provedor de que precisa. A checagem inicial não importa nenhum.
- **Motor pré-aquecido**: o app deixa processos do motor já abertos esperando o próximo pedido (2 no Windows, 1 no Android). Continua um processo por operação, então pausar e cancelar funcionam como antes.
- **Buscas Deezer em Dart**, no próprio app, sem abrir o motor. A busca SoundCloud também é em Dart no Windows; no Android continua no motor, onde foi mais rápida.
- **Tempos medidos no emulador Android** (APK de teste em modo debug):
  - checagem inicial: 16,4 s → 8 a 12 s;
  - busca Deezer: 7,5 s → 2,0 s;
  - YouTube Music: 4,0 s → 2,7 s.
- **No Windows**: busca Deezer em 0,3 a 0,5 s; checagem com motor aquecido em 56 ms.

## Download Deezer pelo próprio app

- O app recebe e decodifica o áudio Deezer sozinho (em 10 MB, 0,1 s no PC; antes, em Python, 3,4 MB levavam 3,2 s). O motor só finaliza o arquivo (conversão, capa e tags) pela nova operação `finishAudio`.
- **Segurança**:
  - a sessão da conta vai só para www.deezer.com e não passa mais pelo motor;
  - licença e servidor de áudio recebem pedidos sem conta e só em `*.dzcdn.net`, com limite de redirecionamentos e de tamanho;
  - o motor só aceita finalizar uma pasta que contenha apenas o arquivo recebido.
- **Teste real no Windows** com a conta do usuário: uma faixa baixada com título, artista, álbum e capa.

## Validação

- **Análise estática**: sem problemas.
- **Regressão Dart offline**, todos os arquivos de teste: 364 passaram, 4 opcionais foram ignorados e 1 falhou.
  - A falha foi em `layout_test` (900x820): uma espera curta do teste pela seleção total, sob carga.
  - Repetido sozinho, `layout_test` passou: 26 testes, com o essencial.
- **Motor Python**: 61 testes passaram e 1 foi ignorado (pacote Android opcional).
- **Testes nativos** no emulador `Definitive_API_36`, sem emuladores de outros projetos ligados:
  - **abertura**: banco, MP3 local, tocar a playlist, avançar, voltar e volume. A primeira rodada falhou no volume, por tempo, com o emulador sobrecarregado; com o emulador reiniciado, passou.
  - **motor com fontes reais**: 2 de 2, incluindo download real do SoundCloud, pausa, cancelamento e `finishAudio` com MP3 real e capa Deezer (8,2 s);
  - **pesquisa com fontes reais**: aprovado. Tempos: checagem 17,5 s; Deezer 2,4 s; YouTube Music 3,1 s; SoundCloud 8,0 s; YouTube 2,5 s.
- **APK de teste no emulador**, atualizando a 0.2.5 instalada:
  - abriu direto na tela inicial em 2,6 s;
  - biblioteca preservada;
  - a playlist "Entre linhas" tocou a faixa baixada pelo botão de tocar, o que falhava na 0.2.5.
- **Windows**: download Deezer real com a conta do usuário (0.2.6) e instalação da 0.2.9 por cima da anterior, deixando uma única instalação.
- **Não validado**:
  - celular físico;
  - download Deezer real no Android;
  - o indicador de carregamento no app instalado (coberto por teste de interface, não visto no app).

## Pacotes

Instalador Windows x64 e APK Android ARM64, com assinatura de teste. As somas SHA-256 estão em `SHA256SUMS.txt`. O APK x86_64 (emuladores) é só para uso interno e não é publicado.
