# Definitive Downloader 0.2.6 (local): motor musical mais rápido

Versão de 04/12/2026. O pedido do usuário foi aplicar todas as melhorias propostas para o tempo de espera do motor ("faça todas aquelas melhorias"). Não há release nem tag.

## Medição antes da mudança (código da 0.2.5)

- **Windows**, motor rodando do disco local:
  - checagem `health`: cerca de 0,5 s;
  - buscas: YouTube Music 2,9 s, SoundCloud 1,7 s, YouTube 1,6 s; Deezer deu 13,5 s uma vez, um caso fora da curva.
  - Os 3 a 10 s vistos antes eram culpa de rodar o motor pela unidade de rede Y:.
- **Python no processo**: `import main` levava 3,7 s, porque carregava yt-dlp e todos os provedores em qualquer operação.
- **Android**, Definitive_API_36, `android_music_search_test` com fontes reais:
  - `health`: 16,4 s;
  - buscas: Deezer 7,5 s, YouTube Music 4,0 s, SoundCloud 7,5 s, YouTube 2,7 s;
  - preparar Ouvir: YouTube Music 20 s, SoundCloud 25 s.
- **Decodificar os blocos Deezer** em Python puro, como no Android: 3,2 s para 3,4 MB no PC. Num celular, provavelmente mais de 10 s por faixa.

## Mudanças

1. **O motor só importa o que a operação usa** (`runtime/music_worker/main.py`). Cada provedor é importado dentro da operação que o usa, e `health` responde sem importar nenhum. Com isso, `import main` caiu de 3,7 s para 0,62 s.

2. **Motor pré-aquecido.** O processo é aberto antes do pedido, importa os provedores (`preload()`) e espera a linha da requisição. O modelo continua um processo por operação, então cancelar e pausar não mudam.
   - **Windows** (`WindowsMusicEngine`, `--warm`):
     - mantém 2 reservas, porque a Pesquisar consulta várias fontes ao mesmo tempo;
     - repõe as reservas depois de cada chamada e 3 s após a primeira tela;
     - o stderr de cada reserva é drenado desde o início.
   - **Android** (`AndroidMusicStart`, `DD_WARM=1`):
     - 1 reserva, já com o handshake de grupo e nonce feito;
     - reposta depois de cada operação bem-sucedida, quando o runtime já está preparado, o que evita preparo concorrente;
     - reservas mortas são descartadas;
     - `dispose()` mata o grupo da reserva.

3. **Buscas Deezer e SoundCloud em Dart** (`CatalogSearchEngine`, que envolve o motor):
   - **Deezer**: API pública, primeiro pelo ISRC exato (`/track/isrc:X`) e depois `/search` (até 8 resultados), no mesmo formato de candidato do motor.
   - **SoundCloud**: `api-v2.soundcloud.com/search/tracks` com o client_id público da página, guardado por 60 min. Faixas privadas ou incompletas são descartadas, como no motor.
   - A leitura dos scripts da página passou a usar a mesma expressão regular do motor, em vez de montar a página inteira com o parser HTML. Isso vale também para a importação de links SoundCloud.
   - **No Android, a busca SoundCloud continua no motor** (`dartSoundCloud` falso). Em Dart ela levou 12 s no emulador, nas duas medições (antes e depois da troca do parser), contra 7,5 s no motor. A causa não foi isolada; provavelmente é ler vários MB de scripts em modo debug. No Windows ela fica em Dart.
   - YouTube e YouTube Music continuam no motor (yt-dlp).

4. **Download Deezer em Dart** (`deezer_download.dart` e `deezer_audio.dart`):
   - O app pede `getUserData`, lê a página da faixa (`__DZR_APP_STATE__`, decodificando exatamente um objeto JSON, nunca executado), pede `media.deezer.com/v1/get_url` e recebe do CDN.
   - O cookie da conta vai só para www.deezer.com. Licença e CDN não levam conta nem seguem redirecionamento sozinhos: aceitam só `*.dzcdn.net`, no máximo 4 redirecionamentos, 80 MB, e conferem o Content-Length.
   - Os blocos são decodificados em streaming (Blowfish CBC a cada terceiro bloco de 2048 bytes), com tabelas geradas do pacote fixado e vetores conferidos com o motor Python. O resultado é gravado com criação exclusiva em `received.mp3`. Pausa e progresso usam o mesmo `throttle` e `TransferMeter` do app.
   - Nova operação do motor, **`finishAudio`**: só aceita uma pasta que contenha apenas `received.mp3` e um candidato Deezer válido. Ela roda o FFmpeg, confere a duração, embute a capa e grava as tags.
     - A sessão Deezer não passa mais pelo motor.
     - No Android ela está na lista de operações permitidas, e o nativo confere que a pasta é do app e contém só esse arquivo.
     - Limite de 3 min.
   - O caminho Python antigo (`download` com `deezerFull`) continua no motor, mas o app não o usa mais.

## Resultados

- **Windows**, disco local:
  - Deezer em Dart: 0,29 a 0,46 s;
  - SoundCloud em Dart: 1,3 s na primeira busca e 0,4 s com o client_id guardado;
  - YouTube Music: 1,7 s sem reserva e 1,2 s com reserva;
  - YouTube com reserva: 1,4 s;
  - `health` com reserva: 56 ms.
- **Android** (APK de teste em modo debug, Definitive_API_36, fontes reais):
  - `health`: 16,4 → 8,4 s;
  - Deezer: 7,5 → 2,3 s;
  - YouTube Music: 4,0 → 2,9 s;
  - YouTube: 2,7 → 2,1 s;
  - SoundCloud em Dart: 11,8 s e 12,0 s; de volta ao motor no Android: 7,3 s.
  - Rodada final, com a SoundCloud no motor: `health` 12,5 s, Deezer 2,0 s, YouTube Music 2,7 s, SoundCloud 7,3 s, YouTube 2,4 s.
  - O `health` variou entre 8,4 s e 12,5 s nas três rodadas, contra 16,4 s antes.
- **Decodificação Deezer em Dart**: 10 MB em 103 ms no PC. Em Python puro, 3,4 MB levavam 3,2 s.
- **`finishAudio` no emulador**: 21 a 25 s para uma faixa de cerca de 3 min. É o FFmpeg recodificando e a capa sendo baixada, o mesmo trabalho que o download Python já fazia.

## Testes

- Análise estática sem problemas.
- Motor Python: 61 testes aprovados (1 pulado, pacote Android opcional), incluindo o novo `test_finish_audio_accepts_only_the_received_deezer_file`.
- `test/dart_catalog_engine_test.dart` (novo, área matching), 9 testes, todos aprovados (10 casos com a checagem do Android):
  - vetor conhecido do Blowfish e vetores gerados pelo motor Python;
  - decodificação igual com pedaços de 137, 2048 e 65536 bytes;
  - cookie só na Deezer;
  - licença e CDN sem conta;
  - MP3_128 sem alta qualidade;
  - recusas de CDN alheio, arquivo incompleto, pasta ocupada, link e sessão inválidos;
  - estado da página com chaves dentro de textos;
  - `finishAudio` sem sessão;
  - buscas Deezer por ISRC e SoundCloud sem faixas privadas, com o resto indo ao motor.
- Essencial + áreas matching, mobile, imports, downloads e worker:
  - 172 aprovados e 3 falhas por tempo esgotado ou pasta temporária presa, com o build do motor e o emulador rodando ao mesmo tempo;
  - repetidos sozinhos: `soundcloud_source_test` aprovado e `collection_composition_layout_test` com 4 de 4 aprovados.
- Nativos Android no Definitive_API_36:
  - `android_smoke_test` aprovado;
  - `android_music_engine_test` com fontes reais: 2 de 2 aprovados.
    - O teste agora também roda `finishAudio` no Android com MP3 real e capa Deezer (21,1 s) e recusa pasta com outro arquivo.
    - SoundCloud: 2 arquivos, pausa durante o recebimento e cancelamento durante o processamento, sem grupos restantes.
    - A primeira rodada falhou numa comparação de caminho do próprio teste (`/data/user/0` contra `/data/data`), já corrigida.
  - `android_music_search_test` com fontes reais: aprovado nas três rodadas.
- Motor Windows empacotado: recusa `finishAudio` com pasta inválida usando a mensagem nova.
- Pacotes: instalador `dist/Installer/Definitive-Downloader-0.2.6-Setup-Windows-x64.exe` e APKs de teste `dist/Android/Definitive-Downloader-0.2.6-Android-*-teste.apk`.

## Limitações

- **Download Deezer real pelo app instalado (Windows 0.2.6)**, com a conta do usuário: "Cornfield Chase" (Hans Zimmer) concluído, 2,49 MiB, 127 s.
  - Tags de título, artista e álbum, capa embutida e a fonte `deezer.com/track/1137370842`.
  - Download Deezer real no Android ainda não testado.
- Os tempos Android são do APK de teste em modo debug, mais lento que o de release. Não houve teste em celular físico.
- O preparo de Ouvir (YouTube e SoundCloud) continua no yt-dlp do motor. A reserva aquecida reduz só a abertura do processo.
