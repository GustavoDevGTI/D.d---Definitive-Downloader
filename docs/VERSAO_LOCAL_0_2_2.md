# Definitive Downloader 0.2.2 (local) — Mídias no Android

> Numerada originalmente como 0.1.114. A série de vídeo e foto passou a ser 0.2 em 01/12/2026, a pedido do usuário. Nomes de arquivos gerados e pastas de backup citados abaixo mantêm o número original.

Versão local de 30/11/2026, sem release ou tag. A pedido do usuário ("faça funcionar no android e teste"), a captura de fotos e vídeos (0.2.0), as Coleções de mídias e a resolução (0.2.1) foram levadas ao Android e testadas no emulador `Definitive_API_36` (emulator-5560). O pedido encerra, para esta frente, o adiamento de testes Android vigente desde a 0.1.111.

## Correções encontradas pelo teste nativo

- **Pasta temporária do download de mídia**: ficava na pasta temporária do sistema, que no Android cai fora das pastas em que o nativo deixa o motor escrever. O nativo recusava a operação antes de começar e só aparecia "O motor musical Android não concluiu a operação.". Agora a pasta temporária fica escondida (`.dd-media-*`) dentro da pasta de destino, como já acontecia no download de música, e a etapa final é uma renomeação no mesmo volume. Vale também para o Windows.
- **Vídeo de site sem a resolução escolhida**: quando a plataforma não oferece um formato até o limite (por exemplo, um `<video>` só em 720p com 480p escolhido), o motor baixava a menor acima do limite sem avisar. Agora esse arquivo também é reduzido pelo FFmpeg até o limite. Se já couber no limite, nada muda; YouTube e outras plataformas com o formato pedido continuam sem conversão. Isso substitui o "sem conversão" da 0.2.1 para esse caso.
- **Nome do arquivo reduzido**: passa a ser `<nome>-reduced.<ext>`, e qualquer sobra anterior com esse nome na pasta temporária do motor é removida antes. Evita que duas reduções na mesma pasta usem o mesmo nome.
- **Abrir arquivo no Android**: usava sempre o tipo de MP3 (`audio/mpeg`), então fotos e vídeos abririam no app errado. Agora o tipo vem da extensão (`MimeTypeMap`), e MP3 continua como antes.
- **Captura de links no Android em segundo plano**: o Android esconde a área de transferência enquanto o app está em segundo plano. Essas leituras (horário 0 ou sem texto) agora são ignoradas sem esquecer o que já tinha sido visto. Assim, ao voltar ao app, um link copiado antes de ligar a captura não aparece como novo.

## Testes

- **Nativo** (`integration_test/android_media_capture_test.dart`, Definitive_API_36): passou. Usa um servidor HTTP local no próprio app, com conteúdo sintético: PNG 1920×1080 e 1080×1920 desenhados pelo Flutter e um MP4 1280×720 gerado pelo FFmpeg (`integration_test/support/media_fixture.dart`).
  - Análise no aparelho: o vídeo veio pelo extrator (yt-dlp) e as 2 fotos pelo HTML.
  - Download numa nova playlist de mídias com limite de 480p:
    - Retrato 1080×1920 virou 480×854.
    - Paisagem 1920×1080 virou 854×480.
    - O vídeo, só disponível em 720p, foi reduzido para 854×480.
    - Os três itens ficaram concluídos, na pasta da playlist e sem aviso.
  - Coleção: tirar uma mídia da playlist e excluir a playlist deixou as 3 mídias sem playlist e os arquivos no lugar.
  - Captura de links: o horário da cópia do Android mudou (0 → horário real) depois de copiar, e o link foi lido.
  - Som: `playLinkNotice` tocou pelo canal nativo sem erro. O aviso do app é usado no Android.
  - Até chegar à aprovação, as rodadas anteriores falharam por causa dos problemas acima. Um diagnóstico dentro do pacote de teste mostrou que o FFmpeg do Android reduz PNG e codifica H.264.
- **Build Android**:
  - 0.2.2 compilada, com Kotlin novo (`clipboardStamp`, `playLinkNotice`, tipo ao abrir) e análise estática sem problemas.
  - `dist/Android/Definitive-Downloader-0.1.114-Android-arm64-v8a-teste.apk` (SHA-256 `0563bbff9401955f5b345aed89e6698ffd06f2bd43186d9a3eac607c1f021fa6`) e x86_64 interno (`353f1872c21f60758f6e766127f86f5fa2693a0346700731fcbd7144bb5bba1c`).
  - O primeiro build depois da queda da sessão gerou um APK corrompido (build incremental interrompido). A pasta `build/app` do estágio local foi apagada e o build refeito do zero passou nas conferências de manifesto, ABI e assinatura.
- **Motor Python**: 57 testes passaram e 1 foi ignorado. Novo: vídeo de plataforma sem formato até o limite reduzido para 854×480.
- **Dart**: `media_capture_test` e `media_capture_layout_test`, 15 aprovados. Inclui a captura de links ignorando a área de transferência escondida e uma cópia nova depois disso.
- **Windows**:
  - Motor, app e instalador 0.2.2 gerados e instalados; binários conferem com o build.
  - Banco continua no schema 20, íntegro, com as mesmas 2 coleções e 823 faixas. Sem migração nesta versão.

## Limitações

- A tela do Android não foi conduzida no emulador. O teste nativo exercita motor, banco, arquivos, área de transferência e som, e as telas foram conferidas por testes de layout a 320 px.
- Não houve teste com páginas reais nem com contas no Android.
- No Android, a área de transferência só é lida com o app aberto, e as mídias ficam na pasta de mídia do app, sem escolha de pasta (sem SAF para mídias).
- Os outros testes nativos Android (áudio, Status Saver, fila) não foram repetidos. Esta versão mexe no tipo do arquivo ao abrir, que vale para MP3 do mesmo jeito, mas não altera os fluxos de música.
