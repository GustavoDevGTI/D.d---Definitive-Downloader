# Definitive Downloader 0.2.3 (local) — Links de outros apps no Android

> Numerada originalmente como 0.1.115. A série de vídeo e foto passou a ser 0.2 em 01/12/2026, a pedido do usuário. Nomes de arquivos gerados e pastas de backup citados abaixo mantêm o número original.

Versão local de 01/12/2026, sem release ou tag. Pedido do usuário: no Android, ligar Capturar links, ir ao Telegram e pegar links. Também pediu que vários links copiados juntos entrem em sequência.

## Por que não é automático no Android

Desde o Android 10, só o app que está na tela pode ler a área de transferência. Com o D.d em segundo plano, o Android entrega a área de transferência vazia. Ao voltar ao D.d, só a última cópia era lida. A leitura totalmente automática só seria possível como serviço de acessibilidade ou teclado próprio, vias invasivas que não foram adotadas. Foram feitos os dois caminhos que o Android permite. O usuário aprovou os dois.

## Compartilhar com "Capturar mídias (D.d)"

- Novo destino na tela de compartilhar do Android, separado de "Definitive Downloader", que continua indo para a caixa de entrada da música.
- No Telegram, por exemplo, você seleciona um link ou várias mensagens, toca em Compartilhar e escolhe **Capturar mídias (D.d)**. Os links entram na fila de Capturar mídias, na ordem do texto, sem sair do Telegram.
- Uma janela invisível (`LinkReceiverActivity`, tarefa própria, fora dos recentes) recebe o texto, mostra "Link enviado para Capturar mídias" (ou "N links…"), toca o som do app e fecha.
- Funciona com a captura ligada ou desligada e com o app fechado. Os textos esperam numa lista privada pequena (`MediaLinkStore`, até 50 textos de até 16 KB) até o app abrir e pegá-los.

## Notificação "Capturar link copiado"

- Com Capturar links ligado, o Android mostra a notificação **Capturar link copiado** ("Toque aqui depois de copiar um link."). Ela some ao desligar.
- Depois de copiar um link no Telegram, um toque na própria notificação abre uma janela invisível (`ClipboardLinkActivity`). Ela lê a cópia no instante em que ganha o foco, coloca os links na fila, toca o som e fecha, e o Telegram volta.
- O toque é na notificação inteira, e não num botão, porque o Android pode mostrá-la recolhida. O canal usa importância padrão, sem som nem vibração, para não cair no grupo "Silenciosas", onde os botões ficam escondidos. "Abrir o D.d" é o botão secundário.
- A janela que lê a área de transferência não é exportada: só a notificação do próprio D.d a abre, e nenhum outro app pode fazer o D.d ler a área de transferência. A janela do compartilhamento é exportada, como todo destino de compartilhar, mas só recebe o texto enviado.
- Android 13+: a permissão de notificações é pedida ao ligar a captura. Sem ela, o painel avisa que o compartilhamento continua funcionando e que a permissão libera o botão.
- O painel de captura no Android explica o uso em uma frase curta, conforme a notificação esteja disponível ou não.

## Vários links de uma vez

- Uma cópia ou um compartilhamento com vários links coloca todos na fila, na ordem em que aparecem, e eles são analisados um de cada vez. Vale no Windows e no Android.
- Limites ampliados: 50 links por cópia (antes 20) e 200 por sessão de captura (antes 100).
- Os links que chegam de outro app não geram aviso duplicado no D.d, porque o Android já confirmou com a mensagem e o som.

## Testes

- **Nativo** (`integration_test/android_media_links_test.dart`, Definitive_API_36): passou. Um roteiro dispara o compartilhamento pelo `am start` (o mesmo intent da tela de compartilhar) e depois abre a área de notificações e toca na notificação, como uma pessoa faria. O conteúdo é sintético, de um servidor local no próprio app.
  - A notificação apareceu ao ligar a captura.
  - O compartilhamento de um texto com 2 links trouxe os dois, em ordem.
  - Depois de copiar 2 links de uma vez, o toque na notificação trouxe os outros 2, em ordem.
  - Os 4 foram analisados (1 mídia cada). Ao desligar, a notificação sumiu.
- **Primeira rodada**: o toque não alcançou a ação, porque a notificação estava no grupo silencioso, recolhida. Isso levou à mudança para o toque na própria notificação.
- **Segunda rodada**: falhou por causa do emulador. Uma janela "Application Not Responding" da System UI segurava o foco, e o Android negava a área de transferência a qualquer app (`ClipboardService: Denying clipboard access … not in focus`). O teste de mídia, aprovado antes, falhou pelo mesmo motivo. A janela foi fechada em "Wait"; o roteiro agora fecha essa janela sozinho antes de testar.
- `android_media_capture_test` repetido e aprovado nesta versão.
- **Dart**: `media_capture_test`, `media_capture_layout_test` e `layout_test`, 22 aprovados. O novo teste cobre:
  - links pegos ao abrir o app;
  - vários links de um compartilhamento em ordem;
  - sem aviso duplicado;
  - notificação ligada e desligada com a captura;
  - captura sem permissão de notificações.
- Análise estática completa sem problemas.
- **Build**:
  - APK 0.2.3 compilado: `dist/Android/Definitive-Downloader-0.1.115-Android-arm64-v8a-teste.apk`, com o Kotlin final de notificação.
  - Windows 0.2.3 instalado; binário confere com o build, schema 20 íntegro com 2 coleções e 823 faixas.

## Limitações

- O Telegram real não foi usado: o compartilhamento foi disparado pelo mesmo intent que a tela de compartilhar envia.
- Em alguns aparelhos, o Android mostra o aviso "D.d colou da área de transferência" quando o toque na notificação lê a cópia. É um aviso do sistema.
- Telegram e outros apps podem compartilhar só o texto da mensagem; links escondidos atrás de texto formatado só chegam se estiverem no texto compartilhado.
- Os outros testes nativos Android (música, Status do WhatsApp, fila) não foram repetidos.
