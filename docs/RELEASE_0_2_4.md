# Definitive Downloader 0.2.4 — Windows e Android

Nova aba **Pesquisar** em Músicas e **Ouvir** para YouTube, YouTube Music e SoundCloud. Instalador Windows x64 e APK Android ARM64 da mesma versão.

## Pesquisar

- **Abas**: Músicas fica com **Coleções · Capturar áudio · Pesquisar · Downloads**.
- **Busca**: digite uma música ou um artista. O app pesquisa ao mesmo tempo em Deezer, YouTube Music, SoundCloud e YouTube (vídeos), até 8 resultados por fonte.
  - Os resultados com todas as palavras digitadas vêm primeiro.
  - Uma fonte fora do ar aparece só como aviso curto.
- **Artista**: quando o texto é o nome exato de um artista, aparece o cabeçalho dele (foto e fãs) com as **Mais tocadas** da Deezer (até 25) e **Selecionar todas**.
- **Cada resultado**: capa, artista, álbum, duração e fonte, com **Ouvir** e **Abrir no site**. Seleção só pela caixa da linha ou do cabeçalho, e filtro por fonte.
- **Ações**:
  - **Nova playlist**: o nome sugerido é o artista ou o texto pesquisado, e o local é escolhido como na captura;
  - **Adicionar a playlist**: com a mesma revisão de duplicatas de "Adicionar links";
  - **Baixar em seguida**: manda as faixas novas para Downloads;
  - **Descartar resultados**.
  - As faixas entram na ordem em que foram marcadas, e cada uma fica fixa na versão escolhida.
- **Nada muda sem você mandar**: pesquisar e ouvir não alteram a biblioteca.

## Ouvir YouTube, YouTube Music e SoundCloud

- **O que toca**: antes só a Deezer tinha "Ouvir" (prévia de 30 s). Agora as outras três fontes tocam a música inteira no player do app, sem baixar e sem adicionar a nenhuma playlist.
- **Como**: o motor pede à plataforma o endereço do áudio a cada escuta (operação `streamUrl`), preferindo m4a direto. Uma cópia já baixada daquela versão continua tendo prioridade.
- **SoundCloud**: a plataforma só entrega HLS com MP4 fragmentado, que nem o player do Android nem o player de áudio do Windows tocam. O motor junta os pedaços, sem recodificar, num arquivo temporário da pasta temporária do app. Esse arquivo é apagado na próxima escuta e nunca entra na biblioteca.
- **Espera**: leva alguns segundos para começar; no Android, a preparação do YouTube é mais lenta (limite de 3 minutos).
- **Termos do YouTube**: o YouTube proíbe tocar o conteúdo fora do player dele. O app já baixava de lá; o usuário foi avisado antes de aprovar.

## Validação

- **Análise estática**: sem problemas.
- **Regressão Dart offline** com todos os arquivos de teste: 346 passaram, 4 opcionais foram ignorados e 5 falharam.
  - As 5 falhas foram tempo de espera esgotado ("a operação local não terminou no limite do teste") numa rodada mais lenta que a anterior.
  - Repetidos sozinhos, os 3 arquivos (`collection_composition_layout_test`, `layout_test`, `selection_sweep_test`) passaram: 12 testes.
- **Motor Python**: 60 testes passaram e 1 foi ignorado, incluindo `test_stream_audio` (páginas aceitas e recusadas por fonte, endereço direto sem baixar, ao vivo e protegido recusados).
- **Pesquisa**: `music_search_test` e `music_search_layout_test` (320 e 1360 px) aprovados.
- **Windows instalado**, conferido pela tela do app:
  - "Imagine Dragons Believer" trouxe 26 resultados com capas;
  - Ouvir tocou no YouTube Music e no SoundCloud;
  - a biblioteca continuou íntegra.
- **Android**, testes nativos no emulador dedicado `Definitive_API_36`, sem contas reais. Rodados depois que a Galeria publicou a v0.9.30 e com todos os outros emuladores desligados, como pedido. Os 9 passaram:
  - **Pesquisa com fontes reais** (novo):
    - Deezer 8, YouTube Music 8, SoundCloud 6 e YouTube 3 resultados;
    - artista com 25 mais tocadas;
    - Ouvir no YouTube Music preparou em 14 s e tocou;
    - Ouvir no SoundCloud virou cópia temporária em 12 s e tocou.
  - **Mídias**: análise de página, redução a 480p, coleção, horário da cópia e som.
  - **Links de outros apps**: compartilhar com "Capturar mídias (D.d)" e toque na notificação de captura.
  - **Os já existentes**: Status do WhatsApp (seletor de pastas do sistema conduzido por adb), captura de áudio, contas, smoke, fila e motor.
  - **Status do WhatsApp**: na primeira tentativa, logo depois de o emulador ligar, o motor não iniciou ("Não foi possível iniciar o motor musical Android"); o smoke em seguida passou, e a repetição do Status do WhatsApp também.
  - **Links e pesquisa** não chegaram a rodar na primeira passada, por um erro no meu script de teste (as opções `-GrantNotifications` e `-LiveSources` foram passadas como texto); corrigido o script, passaram.
- **Não validado**:
  - contas reais nas plataformas;
  - o Telegram e outros apps de verdade no Android;
  - o som do aviso;
  - os fluxos de contas e provedores listados em `docs/VALIDACAO_PENDENTE_0_1_111.md`.

## Pacotes

Instalador Windows x64 e APK Android ARM64, com assinatura de teste. As somas SHA-256 estão em `SHA256SUMS.txt`. O APK x86_64 (emuladores) é só para uso interno e não é publicado.
