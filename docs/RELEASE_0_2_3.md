# Definitive Downloader 0.2.3 — Windows e Android

Junta as versões locais 0.1.111 e 0.2.0 a 0.2.3 (a série de vídeo e foto passou a ser 0.2):
- extração de fotos e vídeos de páginas web;
- Coleções de mídias com cor e pasta próprias;
- escolha de resolução de 4K a 144p;
- Capturar links com aviso e som;
- envio de links de outros apps no Android;
- correções na revisão de duplicatas das playlists de música.

Instalador Windows x64 e APK Android ARM64 da mesma versão.

## Vídeos e Fotos

A seção Vídeos e Fotos tem agora **Coleções**, **Capturar mídias** e **Downloads**, como Músicas.

### Capturar mídias

- Cole o link de uma página e use **Analisar link**. O app lista os vídeos (pelo yt-dlp, que conhece as plataformas e o `<video>` de páginas comuns) e as fotos (pelo HTML da página, sem rodar scripts), com miniatura, resolução, duração e site.
- Seleção só pela caixa da linha ou do cabeçalho, com **Só fotos** e **Só vídeos**.
- Ações:
  - **Baixar**: sem playlist;
  - **Nova playlist de mídias**;
  - **Adicionar a playlist**;
  - **Descartar selecionados**.
- **Pasta de destino**:
  - sem playlist, cada mídia vai para `<pasta padrão>\<nome da mídia ou da página>`;
  - a pasta padrão começa em Downloads e pode ser trocada, ou valer só para uma captura;
  - o app nunca grava numa pasta existente nem substitui arquivo: usa `Nome (2)`.
- Plataformas que pedem conta (X, Instagram, TikTok, Facebook) usam a mesma janela de login e o mesmo cofre da captura de áudio.
- **Segurança**:
  - a assinatura do arquivo recebido é conferida;
  - uma mídia só alcança a rede interna se estiver no mesmo servidor da página, conferido a cada redirecionamento;
  - limites de 50 MB por foto e 2 GB por vídeo.

### Resolução

- Dimensões aparecem como 4K, 1440p, 1080p, 720p, 480p, 360p, 240p e 144p, e não em pixels. Os pixels exatos ficam no tooltip.
- **Resolução** na captura oferece Original ou de 4K a 144p. Cada linha mostra o que vai sair, por exemplo `4K → 720p · ~45 MB`.
- Vídeos de plataforma baixam a maior resolução oferecida até o limite, sem conversão. Quando a plataforma não tem formato até o limite, o vídeo é reduzido pelo FFmpeg.
- Fotos e vídeos diretos são reduzidos pelo FFmpeg. O original fica, com um aviso no registro, quando o reduzido não ficaria menor, ou quando é GIF, AVIF ou WebP animado.

### Coleções de mídias

- **Lista**: playlists de mídias com cor única, contagens, tamanho salvo e busca, além de **Mídias sem playlist**.
- **Criar**: nome, cor e local.
- **Gerenciar**:
  - editar nome e cor;
  - capturar para a playlist;
  - pasta de destino (só para o que vem);
  - abrir pasta;
  - excluir: as mídias ficam sem playlist e os arquivos não são apagados.
- **Playlist aberta**: miniaturas, abrir arquivo, mover para outra playlist e tirar da playlist. Arquivos já salvos nunca são movidos.
- **Downloads**: linhas de playlist ganham a cor dela, e as demais ficam na cor normal.
- **Banco**: schema 20, com duas tabelas novas e duas colunas. A migração não toca em faixas, arquivos ou histórico.

### Capturar links

- **Windows**: com **Capturar links** ligado, cada link copiado em qualquer programa entra na fila de análise, e a notificação do Windows confirma no canto da tela com o som do app. Um link novo substitui o aviso anterior.
- O som é um toque curto original do projeto. O toque do Google Hangouts não pode ser usado, por pertencer ao Google.
- **Fila**: vários links numa mesma cópia entram em ordem e são analisados um por vez. O limite é de 50 por cópia e 200 por sessão.
- **Android**: o sistema só deixa o app que está na tela ler a área de transferência. Para mandar links sem sair do outro app:
  - compartilhe com **Capturar mídias (D.d)**;
  - ou, com a captura ligada, copie o link e toque na notificação **Capturar link copiado**.
- Uma janela invisível recebe o link, confirma com mensagem e som e fecha. A janela que lê a área de transferência só abre pela notificação do próprio D.d.

### Android

- **Pasta**: as mídias ficam na pasta de mídia do app, sem escolha de pasta nesta versão.
- **Correções** feitas a partir dos testes no emulador:
  - a pasta temporária do download passou para dentro da pasta de destino, porque o nativo Android recusava a pasta temporária do sistema;
  - abrir uma foto ou um vídeo usa o tipo certo, e não o de MP3;
  - leituras da área de transferência com o app em segundo plano são ignoradas, para não confundir cópias antigas com novas.

## Músicas: duplicatas e estrutura (0.1.111)

- **Revisão de duplicatas**: capturar um áudio e adicioná-lo a uma playlist passa pela mesma revisão dos links:
  - manter a existente;
  - substituir pela recebida;
  - Fazer para todos, restrito ao lote;
  - cancelar sem alterar nada.
  - A captura não vira download automático.
- **Substituição depois de trocar a pasta da playlist**: aceita a mídia registrada nos destinos anteriores pelo vínculo exato no histórico. Continua recusando arquivo externo, compartilhado ou sem vínculo, e atualiza as M3U8 dos destinos envolvidos.
- **Estrutura**: a fila de conferência (`PlaylistPreparation`) e a escolha das fontes de importação (`LibraryImportSources`) saíram do controlador da biblioteca, sem mudar o comportamento.

## Validação

- **Análise estática**: sem problemas.
- **Regressão Dart offline** com todos os arquivos de teste. A primeira rodada (4 testes em paralelo): 340 passaram, 4 opcionais foram ignorados e 4 falharam.
  - Duas falhas eram do teste de arquitetura: a tela principal e a tela de Coleções de mídias acessavam `dart:io`, proibido na camada visual. Corrigido: a decisão de plataforma e a leitura da foto salva foram para a camada de dados.
  - Três testes estouraram o tempo de espera sob carga e passaram quando repetidos com menos paralelismo. Um deles (`media_capture_test`) teve a espera ampliada de 8 para 30 s.
  - **Rodada final**, com o código desta release e o paralelismo padrão: 344 testes Dart passaram, 4 opcionais foram ignorados e nenhum falhou. Os testes do motor incluídos na regressão (27) também passaram.
- **Motor Python**: 57 testes passaram e 1 foi ignorado. Cobrem:
  - análise de página;
  - assinatura do arquivo;
  - bloqueio de endereço interno;
  - redução real de foto e vídeo pelo FFmpeg;
  - plataforma sem formato até o limite;
  - limite da resposta do protocolo.
- **Android**, testes nativos no emulador dedicado `Definitive_API_36`, sem contas reais:
  - **Mídia**: análise de página local, download numa playlist com limite de 480p (fotos 1920×1080 e 1080×1920 e vídeo 720p, todos em 480p), coleção, horário da cópia e som. Aprovado.
  - **Links**: compartilhamento com "Capturar mídias (D.d)" trazendo 2 links em ordem; cópia de 2 links e toque na notificação trazendo os outros 2; análises concluídas e notificação removida ao desligar. Aprovado.
  - Uma janela "não está respondendo" da System UI do emulador chegou a roubar o foco e bloquear a área de transferência; fechada, os testes passaram.
- **Windows**: instalado no computador de desenvolvimento.
  - O ensaio com Capturar links no app instalado registrou a notificação "Link recebido" no nome do app.
  - Três cópias seguidas entraram na fila, e só a última notificação ficou.
  - A biblioteca migrou do schema 18 para o 20 com backup, mantendo coleções e faixas.
- **Não validado**:
  - páginas reais de vídeo e fotos e contas nas plataformas;
  - o Telegram e outros apps de verdade no Android (o teste usou o mesmo intent da tela de compartilhar);
  - o som do aviso, que não foi ouvido pela automação;
  - os fluxos com contas e provedores reais listados em `docs/VALIDACAO_PENDENTE_0_1_111.md`.

## Numeração

A extração de vídeo e foto abriu a série 0.2. As versões locais que tinham sido numeradas como 0.1.112 a 0.1.115 passaram a ser 0.2.0 a 0.2.3. Esta release é a 0.2.3 (Android versionCode 117). Quem tem uma das 0.1.11x instalada atualiza normalmente.

## Pacotes

Instalador Windows x64 e APK Android ARM64, com assinatura de teste. As somas SHA-256 estão em `SHA256SUMS.txt`. O APK x86_64 (emuladores) é só para uso interno e não é publicado.
