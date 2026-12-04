# Definitive Downloader 0.2.5 (local) — abertura no Android e filtro da Pesquisar

Versão de 03–04/12/2026, publicada na release v0.2.5 (`docs/RELEASE_0_2_5.md`).

## Android parado no logo (bug da 0.2.4)

- **Relato do usuário**: a 0.2.4 não deixava acessar o app no Android.
- **Reprodução** no Definitive_API_36 com o APK de release (x86_64, mesmo código do arm64 publicado), atualizando sobre dados existentes:
  - primeira abertura depois de atualizar: mais de 1 minuto no logo;
  - aberturas seguintes: 12,7 s até a primeira tela, com "Launch timeout has expired" do Android.
- **Causa**: `main.dart` esperava `createMusicEngine()`, e no Android isso rodava a checagem `health` do motor Python antes de `runApp`. Depois de uma atualização, essa checagem inclui descompactar o Python, o FFmpeg e o pacote do motor (`YoutubeDL.init` e `AndroidMusicAssets.prepare`).
  - O limite de 65 s não protegia a abertura: enquanto o nativo prepara o motor, o pedido de cancelamento não interrompe essa preparação.
  - Num celular mais lento, isso vira minutos parado no logo.
  - O defeito existia desde que o motor Android entrou (0.1.50). A 0.2.4 trouxe um pacote de motor novo, o que obriga a descompactar de novo ao atualizar.
- **Correção**:
  - `AndroidMusicEngine.start()` devolve o motor na hora e faz a checagem em segundo plano (`ready`);
  - `createMusicEngine()` usa `start()` no Android;
  - enquanto a checagem roda, `available` fica otimista, e `call()` espera a checagem (com a etapa "Preparando o motor musical") antes de executar;
  - se a checagem falhar, a operação é recusada com o motivo, e `available` passa a falso;
  - `installed()` continua esperando a checagem (testes nativos).
  - A checagem `health` passou a ter 10 minutos de limite, porque agora não segura a tela.

## Mudança no filtro

- **Filtro de fonte em Músicas → Pesquisar**: o usuário achou a caixa feia (fundo cinza preenchido, maior que o resto da linha). O `DropdownButton` solto deu lugar ao mesmo campo do filtro **Mostrar** das coleções (`DropdownButtonFormField` contornado, rótulo **Fonte**, texto de 12 px, 168 px de largura). A primeira opção passou de "Todas as fontes" para **Todas**, como em Mostrar.
- A chave do campo inclui o filtro atual, para que **Descartar resultados** volte a mostrar "Todas".

## Testes

- Análise estática sem problemas.
- Filtro:
  - `music_search_test`, `music_search_layout_test` (320 e 1360 px) e `layout_test`: 13 testes aprovados;
  - conferido no Windows instalado (0.2.5).
- Abertura Android:
  - `android_music_engine_test` com dois testes novos: abertura sem esperar o motor (a operação aguarda a checagem) e checagem que falha (operação recusada com o motivo);
  - essencial + área mobile: 49 testes aprovados.
- **APK de release no emulador**, atualizando a 0.2.4 instalada para a 0.2.5 (x86_64):
  - primeira abertura depois de atualizar: 11,4 s, contra mais de 1 min na 0.2.4;
  - aberturas seguintes: 3,2 s e 3,0 s, contra 12,7 s.
  - Pesquisa "Coldplay" pelo app: artista com 25 mais tocadas e resultados do motor (Deezer 8, YouTube Music 8, YouTube 8), ou seja, o motor ficou pronto em segundo plano.
  - O SoundCloud não trouxe resultados nessa busca e não mostrou aviso; não investigado.
- Pacotes:
  - `dist/Android/Definitive-Downloader-0.2.5-Android-arm64-v8a-teste.apk` (SHA-256 `fb04a78062b4300f79065fcf16819fb6a5d2d93179f56c0243f8feb1d67a8d41`) e x86_64 interno;
  - o instalador Windows 0.2.5 foi gerado antes da correção do Android. A correção não muda o Windows, mas uma release precisa gerar o Windows de novo com o mesmo código.
- Não testado em celular físico. A primeira abertura depois de atualizar ainda leva uns 11 s no emulador, por causa da instalação e da otimização do app pelo Android, sem o motor no caminho.
