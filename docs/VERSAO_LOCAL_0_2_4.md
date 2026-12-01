# Definitive Downloader 0.2.4 (local) — Pesquisar e Ouvir

Versão local de 01/12/2026, sem release ou tag. Dois pedidos do usuário:
- uma área para pesquisar músicas antes de Downloads;
- ouvir no app as músicas do YouTube, YouTube Music e SoundCloud, além da prévia da Deezer.

## Músicas → Pesquisar

- **Abas**: Músicas fica com Coleções · Capturar áudio · **Pesquisar** · Downloads. Downloads passou da posição 2 para a 3 (atalho do Início e navegação interna ajustados).
- **Busca**: o campo "Música ou artista" (`LinkEntryPanel`, como importação e captura) pesquisa ao mesmo tempo em Deezer, YouTube Music, SoundCloud e YouTube (vídeos) pela operação `search` que o motor já tinha. Cada fonte traz até 8 resultados.
- **Ordem**: em cada fonte, os resultados com todas as palavras digitadas no título ou no artista vêm primeiro.
- **Fonte com erro**: aparece só como aviso curto, e as outras continuam.
- **Artista**: quando o texto é exatamente o nome de um artista no catálogo público da Deezer, aparece o cabeçalho do artista (foto, fãs) e a seção **Mais tocadas** (até 25), com **Selecionar todas**.
- **Linha**: capa, título, artista, álbum, duração e fonte. **Ouvir** em todas as fontes e **Abrir no site**. Seleção só pela caixa da linha ou do cabeçalho, e filtro por fonte.
- **Ações**:
  - **Nova playlist**: o nome sugerido é o artista ou o texto pesquisado, e o local é escolhido como na captura;
  - **Adicionar a playlist**: pelo mesmo caminho de "Adicionar links", com a revisão de duplicatas;
  - **Baixar em seguida**: inicia os downloads só das faixas novas;
  - **Descartar resultados**.
  - As faixas entram na ordem em que foram marcadas, e cada resultado vira fonte fixa daquela versão.
- **Nada muda sem você mandar**: pesquisar e ouvir não alteram a biblioteca. Os resultados ficam na tela enquanto o app estiver aberto, sem nada no banco.
- **Código**: `lib/features/music_search/` (domínio, serviço, controlador e tela). Sem mudança de schema.

## Ouvir YouTube, YouTube Music e SoundCloud

- **Antes**: só a Deezer tinha "Ouvir", porque o catálogo público dela entrega uma prévia pronta de 30 s. As outras fontes não têm prévia pública.
- **Operação nova `streamUrl`** (`runtime/music_worker/stream_audio.py`):
  - confere a página exata da fonte;
  - pede ao yt-dlp o endereço do áudio, preferindo m4a ou mp3 direto e deixando HLS como último recurso;
  - devolve o endereço sem baixar nada;
  - recusa transmissão ao vivo, conteúdo protegido e endereço não HTTPS.
- **Player**: toca o endereço como áudio remoto (`PlayerLibrary.found` / `MusicPlayerController.listenFound`). É a música inteira, e não uma prévia. Como o endereço expira em algumas horas, é pedido de novo a cada vez. Uma cópia já baixada daquela versão continua tendo prioridade.
- **SoundCloud**: a plataforma só oferece HLS com MP4 fragmentado (`init.mp4` + `.m4s`). O MediaPlayer do Android recusa (erro -1007), e o player de áudio do Windows (media_kit, pacote só de áudio) também não tocou ("Não foi possível reproduzir o áudio" no app instalado). Nos dois sistemas o motor junta os pedaços, sem recodificar, num m4a temporário numa pasta `dd-listen-*` da pasta temporária do app (no Android conferida pelo nativo).
  - O player toca esse arquivo, e a cópia anterior é apagada a cada nova escuta (e as que sobraram, na primeira escuta depois de abrir o app).
  - Nada entra na biblioteca nem em Downloads.
- **Tempo limite**: a operação tem 3 minutos no app, porque no Android a verificação de assinatura do YouTube roda no QuickJS e é mais lenta.
- **Termos do YouTube**: o YouTube proíbe tocar o conteúdo fora do player dele. O app já baixava de lá, e o usuário foi avisado antes de aprovar.

## Testes

- **Dart**:
  - `music_search_test`, 5 testes:
    - nome de artista;
    - ordem dos mais próximos;
    - cada seção só com a própria fonte;
    - artista com as mais tocadas e prévia;
    - busca sem alterar a biblioteca;
    - fonte com erro;
    - filtro;
    - adicionar na ordem marcada;
    - nova playlist com local próprio.
  - `music_search_layout_test` a 320 e 1360 px: artista, seções, aviso de fonte, seleção só pela caixa, nova playlist, aviso central e playlist aberta. Os testes de tela pegaram e foi corrigido o estouro da linha "Baixar em seguida" em tela estreita.
  - `layout_test` (4 abas em Músicas), `architecture_test`, `music_player_test`, `player_navigation_test`: aprovados.
  - Análise estática sem problemas.
- **Motor**: 60 testes passaram e 1 foi ignorado. Novos (`test_stream_audio`):
  - páginas aceitas e recusadas por fonte;
  - endereço direto devolvido sem baixar;
  - ao vivo, protegido e endereço inválido recusados.
- **Real no Windows** (motor do ambiente de desenvolvimento, internet):
  - busca nas quatro fontes (Deezer 8, YouTube Music 8, SoundCloud 6, YouTube 3);
  - `streamUrl` devolveu m4a direto no YouTube e no YouTube Music;
  - SoundCloud devolveu HLS, e a cópia local resultou num m4a de 2,4 MB.
  - Uma página do SoundCloud digitada à mão estava bloqueada na região; as páginas vindas da busca funcionaram.
- **Real no Android** (`integration_test/android_music_search_test.dart`, Definitive_API_36, só com `-LiveSources`): aprovado.
  - As quatro fontes responderam e o artista trouxe 25 mais tocadas.
  - YouTube Music preparou em 13 s e tocou mais de 2 s no MediaPlayer.
  - SoundCloud virou cópia temporária em 11 s e também tocou.
  - Rodadas anteriores, até a aprovação:
    - estouro do limite genérico de 65 s;
    - SoundCloud recusado pelo MediaPlayer;
    - a conferência da cópia comparava `/data/user/0` com `/data/data`, os dois nomes da mesma pasta no Android; agora compara os caminhos resolvidos.

- **Windows instalado** (0.2.4, conferido pela tela do app):
  - "Imagine Dragons Believer" trouxe 26 resultados com capas e o filtro por fonte funcionou.
  - **Ouvir** num resultado do YouTube Music tocou no player (0:17 de 3:24).
  - No SoundCloud, a primeira tentativa mostrou "Não foi possível reproduzir o áudio": o player de áudio do Windows também não lê o HLS fragmentado. A cópia temporária passou a valer também no Windows; depois de reinstalar, tocou (0:13 de 3:19).
  - Biblioteca no schema 20, íntegra, com 2 coleções e 823 faixas.
- **Pacotes**: instalador `dist/Installer/Definitive-Downloader-0.2.4-Setup-Windows-x64.exe` e APK `dist/Android/Definitive-Downloader-0.2.4-Android-arm64-v8a-teste.apk` (SHA-256 `ee6b67bc960ce51e416882d27e4f41330fc2853f2a0bee79723e07c7cf7e74ee`), com o mesmo código. O teste nativo do Android rodou antes da última mudança, que só passa a pasta temporária também no Windows e não altera o caminho do Android.

## Limitações

- Cada fonte traz no máximo 8 resultados; "Mais resultados" não foi feito, porque o motor não pagina a busca.
- No SoundCloud o artista fica vazio, porque o nome de quem publicou não é usado como artista.
- Ouvir depende da internet e da plataforma. O tempo para começar varia: no emulador foram 11–17 s.
