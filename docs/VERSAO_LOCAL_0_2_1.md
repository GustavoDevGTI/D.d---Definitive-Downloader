# Definitive Downloader 0.2.1 (local) — Coleções de mídias, resolução e aviso de link

> Numerada originalmente como 0.1.113. A série de vídeo e foto passou a ser 0.2 em 01/12/2026, a pedido do usuário. Nomes de arquivos gerados e pastas de backup citados abaixo mantêm o número original.

Versão local de 30/11/2026, sem release ou tag. Continua a 0.2.0 (extração de fotos e vídeos de páginas web), com três pedidos do usuário feitos no mesmo dia.

## Coleções de mídias

Vídeos e Fotos passa a ter as abas **Coleções**, **Capturar mídias** e **Downloads**, como Músicas.

- **Lista**:
  - mostra as playlists de mídias, cada uma com a cor dela e a contagem (mídias, fotos, vídeos, tamanho salvo e quantas estão na fila);
  - tem busca por nome;
  - **Mídias sem playlist** aparece quando houver alguma.
- **Nova playlist**: nome, cor (roda de cores das playlists, sem repetir a cor de outra playlist de mídias) e local (**Salvar em**). A pasta `<local>\<nome>` é reservada na criação, com `Nome (2)` se já existir.
- **Gerenciar** (por playlist):
  - **Editar nome e cor**: não muda a pasta nem os arquivos já salvos;
  - **Capturar para esta playlist**;
  - **Pasta de destino**: as próximas mídias e as que ainda não baixaram vão para `<novo local>\<nome>`; arquivos já salvos ficam onde estão. Bloqueada enquanto um item da playlist estiver baixando;
  - **Abrir pasta**;
  - **Excluir playlist**: as mídias continuam em Downloads, sem playlist, e os arquivos continuam nas pastas.
- **Playlist aberta**:
  - mídias na ordem em que entraram, com miniatura da foto salva, resolução, duração, tamanho e estado;
  - seleção só pela caixa da linha ou do cabeçalho;
  - clicar na linha de um arquivo concluído abre o arquivo;
  - ações: **Capturar mídias para esta playlist**, **Abrir pasta**, **Mover** (para outra playlist ou Sem playlist) e **Tirar da playlist**.
  - Mover ou tirar não move arquivos já salvos; só o que ainda não baixou passa a usar a pasta da playlist de destino.
- **Capturar para esta playlist**: abre Capturar mídias com a linha "Vai para a playlist …". **Baixar** envia para ela, e **Sem playlist** desfaz.
- Android: sem **Pasta de destino** e sem escolha de local nesta versão, como na 0.2.0.

## Resolução

- **Rótulos**: dimensões aparecem como 4K, 1440p, 1080p, 720p, 480p, 360p, 240p e 144p no lugar de `3840×2160`, na captura, em Downloads e em Coleções. Os pixels exatos ficam no tooltip.
  - O rótulo usa a altura equivalente em 16:9. Assim, 1920×800 e um vídeo vertical 1080×1920 contam como 1080p.
- **Escolha**: **Resolução** na captura oferece Original (maior disponível) e de 4K a 144p (4K, 1440p, 1080p, 720p, 480p, 360p, 240p, 144p). O pedido "244p" foi tratado como 144p, e 240p também entrou.
- **Em cada linha**: mostra o que será baixado, por exemplo `4K → 720p · ~45 MB`, com o tamanho estimado quando a plataforma informa.
- **Vídeos de plataforma (yt-dlp)**: o motor lista as resoluções oferecidas, com tamanho estimado, e baixa a maior até o limite (`format_sort res:N`). Se nenhuma couber, baixa a menor acima do limite. Não há conversão.
- **Vídeos diretos e fotos**: baixados no original e reduzidos pelo FFmpeg distribuído, sem distorcer e mantendo a orientação.
  - vídeo em H.264/AAC MP4;
  - foto JPEG/PNG/WebP no mesmo formato, BMP em JPEG.
  - O original é mantido, com aviso no registro, quando:
    - o arquivo já está no limite;
    - é GIF, AVIF ou WebP animado;
    - o resultado não ficaria menor;
    - a redução falhar (por exemplo, sem codificador H.264 no aparelho).
- **Depois do download**: o registro guarda a resolução real do arquivo salvo.
- **Banco 20**: `media_downloads.max_height` (0 ou um dos limites) e `note`, acrescentados por `ALTER TABLE` só quando ausentes, sem tocar em outros dados.

## Aviso de link copiado

- **Windows**:
  - **Notificação**: cada cópia recebida por Capturar links gera uma notificação do sistema no canto da tela, com "Link recebido" (ou "N links recebidos"), o endereço e quantos aguardam análise. A próxima cópia substitui o aviso anterior (mesma marca/grupo, removido antes do novo).
  - **Implementação**: nativa no runner (`windows/runner/link_notice.cpp`, C++/WinRT do SDK do Windows, `windowsapp.lib`/`winmm.lib`), sem pacote novo. O nome "Definitive Downloader" e o ícone ficam registrados em `HKCU\Software\Classes\AppUserModelId\DefinitiveDownloader.App`. O app não altera a AppUserModelID da janela nem o atalho.
- **Som**:
  - toque curto original, gerado para o projeto (`assets/sounds/link_notice.wav`, duas notas suaves), tocado pelo próprio app;
  - não é o som do Google Hangouts, que pertence ao Google e não pode ser distribuído aqui;
  - a notificação do Windows fica silenciosa para não tocar dois sons.
- **Android**: toca o mesmo som (`res/raw/link_notice.wav`, `playLinkNotice`), e o app mostra o aviso no canto superior direito. O Android só entrega a área de transferência com o app aberto.
- **Sem notificação do sistema**: em qualquer plataforma, o app mostra o próprio aviso no canto superior direito. Ele some sozinho e é substituído pelo próximo.
- **Fila**: cópias em sequência entram na fila e são analisadas uma por vez. O painel resume "analisando 1 · N na fila · N prontos · N com erro".

## Validação

- Motor Python: 56 testes passaram e 1 foi ignorado.
  - Novos:
    - rótulos 16:9;
    - limites válidos de 4K a 144p, recusando 244, 4320 e tipos errados;
    - resoluções e tamanhos a partir dos formatos;
    - foto 3840×2160 reduzida para 1280×720;
    - vídeo 1920×1080 reduzido para 854×480 e mantido quando já está no limite;
    - vídeo vertical reduzido para 720×1280;
    - GIF mantido.
  - Todos usam o FFmpeg do ambiente e arquivos gerados no teste.
- Dart:
  - `media_capture_test` com 4 testes novos:
    - resolução e plano do download;
    - limite enviado ao motor e resolução real registrada;
    - coleções (criar com cor e local, cor repetida recusada, editar sem mudar a pasta, pasta de destino com arquivo salvo preservado, mover, tirar, excluir mantendo as mídias, destino da captura limpo);
    - aviso de link do sistema ou do próprio app, um por cópia, com cópias em sequência na fila.
  - `media_capture_layout_test`: seletor de resolução e linha `480p → 360p`; Coleções a 320 e 1360 px (lista, playlist aberta, seleção pela caixa, mover, capturar para a playlist, voltar).
  - `layout_test`, `capture_layout_test` e os testes de schema e migração (organização, links, recuperação, Downloads, lista contínua, destinos, migração da biblioteca, repositório, escrita SQLite):
    - todos aprovados na rodada focada, exceto `layout_test`, que falhou a 320 px por causa do próprio teste;
    - com texto grande, o botão Nova playlist começa abaixo da dobra; o teste passou a rolar até ele e o `layout_test` foi aprovado depois, sozinho.
  - Análise estática completa sem problemas.
- Windows:
  - **Build e instalação**: motor, app (inclusive o código C++/WinRT) e instalador 0.2.1 compilados e instalados. Binários e som instalados conferem com o build.
  - **Backup e migração**: backup em `%LOCALAPPDATA%\DefinitiveDownloaderDev\backup-0.1.113-20261130-150057`. Banco passou de 19 para 20, com as duas colunas novas, integridade ok, as mesmas 2 coleções e 823 faixas.
  - **Ensaio no app instalado**, com Capturar links e links de exemplo:
    - a cópia foi capturada e analisada;
    - o Windows registrou a notificação "Link recebido · example.org/teste-dd" no nome Definitive Downloader;
    - três cópias seguidas empilharam na fila ("analisando 1 · 1 na fila · 2 com erro", porque as páginas de exemplo não têm mídia);
    - só a última notificação ficou no histórico ("example.com/terceiro").
  - A captura de tela da automação não mostra janelas de outros programas; por isso a notificação foi conferida pelo histórico do Windows. O som não foi ouvido pela automação.
  - Durante o ensaio, a automação abriu duas instâncias extras do app; elas foram fechadas normalmente e ficou uma.

## Limitações

- Não houve ensaio com páginas reais de vídeo nem com contas; a escolha de formato real por plataforma não foi exercitada fora dos testes.
- A redução de vídeos diretos é conversão (mais lenta que baixar). O tempo limite de 60 min do download vale também para ela.
- Android: Kotlin novo (`playLinkNotice`) não compilado, sem APK nem emulador, pelo adiamento de testes vigente desde a 0.1.111. O Android só lê a área de transferência com o app aberto.
- Notificações do Windows dependem do Não perturbe e das configurações de notificação do usuário. Sem elas, o aviso aparece só dentro do app quando o canal falha, não quando o Windows silencia.
- Playlists de mídias ainda não têm grupos (pastas), capa própria nem importação de arquivos locais.
