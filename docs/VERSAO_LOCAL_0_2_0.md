# Definitive Downloader 0.2.0 (local) — Extração de fotos e vídeos de páginas web

> Numerada originalmente como 0.1.112. A série de vídeo e foto passou a ser 0.2 em 01/12/2026, a pedido do usuário. Nomes de arquivos gerados e pastas de backup citados abaixo mantêm o número original.

Versão local de 30/11/2026, sem release ou tag. Em Vídeos e Fotos, o projeto tem duas frentes: extrair mídia de páginas web e extrair mídia de aplicativos. Esta versão faz a primeira. Construída sobre as mudanças ainda não validadas da 0.1.111, sem alterá-las.

## Capturar mídias

- Cole o link de uma página e use **Analisar link**. O app lista as fotos e os vídeos encontrados, cada um com miniatura, tipo, dimensões ou duração e site.
- Seleção só pela caixa da linha ou do cabeçalho, como nas playlists. Também há **Só fotos** e **Só vídeos**.
- Ações:
  - **Baixar**: sem playlist;
  - **Nova playlist de mídias**: cria a playlist e baixa;
  - **Adicionar a playlist**: baixa numa playlist de mídias já existente;
  - **Descartar selecionados**.
- Análises de várias páginas se acumulam numa lista só. A mesma mídia vinda de duas páginas aparece uma vez.

## Captura de links (área de transferência)

- O botão **Capturar links** liga a leitura da área de transferência. Cada link copiado depois disso, em qualquer programa, é lido sem colar no app e analisado em seguida, um de cada vez.
- O painel mostra cada link com o estado: aguardando, analisando, quantas mídias ou o erro.
- **Parar captura de links** desliga a leitura. O que já estava copiado ao ligar não é capturado.
- No Android, o app consulta só o horário da última cópia (`clipboardStamp`) e lê o texto apenas quando há cópia nova. O aviso de "colado" do sistema aparece só nesses casos.
- Até 100 links por sessão e 20 por cópia.

## Pasta de destino

- **Sem playlist**:
  - um item vai para `<pasta padrão>\<nome da mídia>`;
  - vários itens da mesma página vão para `<pasta padrão>\<título da página>`, uma pasta por página.
- **Playlist de mídias**: pasta `<local>\<nome da playlist>`, reservada na criação. Os itens adicionados depois vão para a mesma pasta.
- **Pasta padrão**: no Windows, começa na pasta Downloads. **Alterar pasta padrão** muda para todas as próximas capturas (preferência `media_output_root`).
- **Pasta só para esta captura**: **Alterar pasta**, na linha Salvar em, vale só para o que for enviado a partir dessa análise; **Usar padrão** desfaz.
- O app nunca grava numa pasta que já existe nem numa pasta prometida a outro download: usa `Nome (2)`, `Nome (3)` etc. Arquivos com o mesmo nome viram `Nome (2).jpg` e assim por diante, sem substituir nada.
- Android: nesta versão, as mídias ficam na pasta de mídia do app, sem escolha de pasta, porque a publicação em pastas do sistema (SAF) para mídias ainda não existe.

## Downloads de Vídeos e Fotos

- Os downloads de mídia aparecem na aba Downloads de Vídeos e Fotos, em vez da lista vazia anterior.
- Linhas de uma playlist de mídias recebem a cor dela: fundo suave, borda esquerda e ponto colorido. Downloads sem playlist ficam nas cores normais.
- Filtro por playlist: Todas, Sem playlist ou uma playlist.
- Ações:
  - **Iniciar**;
  - **Parar**: interrompe o item atual e deixa os da fila parados;
  - **Tentar de novo**: só os selecionados com erro ou parados;
  - **Remover da lista**: só o registro, o arquivo fica;
  - **Abrir pasta**.
- Um item por vez, com progresso. Se o app fechar no meio, o item volta como Parado.
- Cada arquivo concluído entra também no histórico de Arquivos (`download_history`, categoria `media`).

## Motor (`runtime/music_worker/capture_media.py`)

- `mediaAnalyze`:
  - vídeos pelo yt-dlp, que conhece as plataformas e o `<video>` de páginas comuns;
  - fotos e vídeos diretos pelo HTML da página (`og:image`, `img`/`srcset` maior, `picture`, `poster`, links para arquivos de imagem/vídeo), lido até 5 MB, sem rodar scripts.
  - Ignora ícones, sprites, pixels de rastreio, SVG/ICO, imagens menores que 64 px e `data:`.
  - Até 120 itens e resposta abaixo de 28 KB, para caber na linha do protocolo (32 KB).
  - Plataformas com login (X, Instagram, TikTok, Facebook) usam a mesma janela e a mesma sessão do cofre da captura de áudio.
- `mediaDownload`:
  - foto ou vídeo direto: download HTTP limitado a 50 MB (foto) ou 2 GB (vídeo);
  - o conteúdo é conferido pela assinatura do arquivo (JPEG, PNG, GIF, WebP, AVIF, BMP; MP4/MOV, WebM/MKV), e a extensão vem do conteúdo, não do endereço;
  - vídeo de plataforma: yt-dlp com o melhor vídeo e áudio, juntados em MP4 pelo FFmpeg distribuído.
  - Pasta temporária vazia obrigatória.
- Segurança:
  - uma mídia encontrada na página só pode apontar para a rede interna (localhost, 10.x, 192.168.x etc.) se estiver no mesmo servidor da página. Cada redirecionamento é conferido de novo;
  - miniaturas seguem a mesma regra no app;
  - nenhum cookie do navegador é lido.
- Tempo limite no app: 90 s para analisar e 60 min para baixar (sem contar o tempo parado). Pausa e cancelamento funcionam como no download de música.
- Android: o nativo aceita `mediaAnalyze` e `mediaDownload`, com a pasta temporária conferida dentro do app.

## Banco (schema 19)

- `media_playlists`: nome, cor única da paleta das playlists de música, local e pasta reservada.
- `media_downloads`: playlist opcional (`ON DELETE SET NULL`), tipo, origem, página, endereço da mídia, título, dimensões, duração, pasta, arquivo, estado, erro, tamanho e datas.
- A migração só cria as tabelas (`IF NOT EXISTS`) e não toca em faixas, arquivos ou histórico.

## Validação

- Análise estática: sem problemas nos arquivos alterados.
- Motor Python: 49 testes passaram e 1 foi ignorado.
  - `test_capture_media` (novo, 10 testes, servidor HTTP local com conteúdo gerado) cobre:
    - fotos da página sem ícones, pixel, SVG, `data:` e repetidas, com o maior `srcset`;
    - endereço que já é uma foto;
    - assinatura conferida, com uma imagem falsa recusada;
    - vídeo direto;
    - endereço interno de outro servidor e redirecionamento para ele recusados;
    - pasta vazia e tipos inválidos;
    - página sem mídia;
    - pedido de login;
    - resposta dentro do limite do protocolo.
  - Ensaio do caminho real do yt-dlp numa página local com `<video>`: o vídeo veio pelo extrator e foi baixado em MP4, e o pôster veio como foto.
- Dart:
  - `media_capture_test` (novo, 7 testes): links copiados; validação das mídias; cores; pasta da página e da mídia única com numeração; nomes repetidos; histórico de Arquivos; playlist com cor e pasta própria; pasta só desta captura; parar, tentar de novo, remover sem apagar o arquivo e recuperação após fechar o app; captura de links lendo só cópias novas, inclusive pelo horário da cópia no Android.
  - `media_capture_layout_test` (novo, 320 e 1360 px): captura, seleção só pela caixa, nova playlist e Downloads com a cor da playlist.
  - Testes do schema e das migrações (organização, links, recuperação, Downloads, lista contínua, destinos e migração da biblioteca): 59 aprovados.
  - `layout_test` e `capture_layout_test` atualizados para a nova tela: 11 aprovados.
- Corrigidos durante os testes:
  - corrida em que **Parar** apertado entre pegar o item da fila e começar a transferência não o parava;
  - estouros a 320 px na linha de seleção, na linha do download e no filtro, e na altura com o teclado aberto.

## Limitações

- Não houve ensaio com páginas reais nem com contas.
- O Kotlin novo (`clipboardStamp` e a liberação das operações) não foi compilado nesta etapa. Não houve APK nem emulador, seguindo o adiamento de testes vigente desde a 0.1.111.
- Windows: motor, aplicativo e instalador 0.2.0 gerados e instalados em 30/11/2026, a pedido do usuário. Motor com `capture_media` empacotado, e binários instalados idênticos aos do build. Backup da biblioteca antes da migração em `%LOCALAPPDATA%\DefinitiveDownloaderDev\backup-0.1.112-20261130-142919`. Na primeira abertura o banco passou do schema 18 para o 19, com as duas tabelas novas, integridade ok e as mesmas 2 coleções e 823 faixas. O pacote inclui as mudanças da 0.1.111, ainda sem validação. Captura em páginas reais não foi ensaiada.
- A extração de mídia de aplicativos fica para a próxima frente.
- Playlists de mídias ainda não têm renomear, excluir ou trocar de pasta depois de criadas.
- Páginas que montam as imagens só por JavaScript podem mostrar menos fotos, porque o HTML é lido sem rodar scripts.
