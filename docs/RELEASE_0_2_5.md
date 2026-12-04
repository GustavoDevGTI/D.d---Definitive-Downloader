# Definitive Downloader 0.2.5 — Windows e Android

Corrige o Android parado na tela do logo na 0.2.4 e melhora o filtro de fonte da Pesquisar. Instalador Windows x64 e APK Android ARM64 da mesma versão.

## Android: o app abre sem esperar o motor

- **O problema na 0.2.4**: o app só mostrava a primeira tela depois que o motor musical terminava de iniciar.
  - Logo depois de atualizar, essa espera inclui descompactar o motor, o que em celular pode levar minutos com o logo parado e parecer travado.
  - No emulador: mais de 1 minuto na primeira abertura depois de atualizar e 12,7 s nas seguintes.
- **Agora**: o app abre na hora, e o motor se prepara em segundo plano.
  - Pesquisar, baixar ou ouvir pedidos antes de ele ficar pronto esperam com "Preparando o motor musical", em vez de falhar.
  - Se o motor não iniciar, a operação mostra o motivo.
- **No emulador**: 11 s na primeira abertura depois de atualizar e cerca de 3 s nas seguintes.

## Pesquisar: filtro de fonte

- A caixa cinza do filtro deu lugar ao mesmo campo contornado do filtro Mostrar das coleções, com o rótulo **Fonte** e a opção **Todas**.

## Validação

- **Análise estática**: sem problemas.
- **Regressão Dart offline**, todos os arquivos de teste: 351 passaram, 4 opcionais foram ignorados e 2 falharam.
  - Uma falha foi tempo esgotado sob carga; na outra, o Windows recusou apagar uma pasta temporária "em uso por outro processo".
  - Repetidos sozinhos, os dois arquivos (`audio_capture_test`, `media_capture_layout_test`) passaram: 17 testes.
- **Motor Python**: 60 testes passaram e 1 foi ignorado.
- **Abertura sem esperar o motor**: dois testes novos em `android_music_engine_test`.
- **APK de release no emulador** `Definitive_API_36`, atualizando a 0.2.4 instalada:
  - tempos acima;
  - pesquisa "Coldplay" pelo app com resultados do motor (Deezer, YouTube Music e YouTube, 8 cada).
- **Testes nativos** no mesmo emulador, com os emuladores de outros projetos desligados: smoke, motor (1 opcional ignorado) e pesquisa com fontes reais aprovados.
  - YouTube Music e SoundCloud prepararam em 25–27 s e tocaram.
  - O SoundCloud trouxe 6 resultados.
  - A busca de vídeos do YouTube falhou uma vez nesse teste ("a fonte musical não concluiu a operação"), sem impedir a aprovação; na pesquisa pelo app, a mesma fonte trouxe 8.
- **Windows**: filtro conferido no app instalado.
- **Não validado**:
  - celular físico;
  - contas reais nas plataformas;
  - na pesquisa "Coldplay" pelo app, o SoundCloud não trouxe resultados nem aviso (no teste nativo trouxe 6); não investigado.

## Pacotes

Instalador Windows x64 e APK Android ARM64, com assinatura de teste. As somas SHA-256 estão em `SHA256SUMS.txt`. O APK x86_64 (emuladores) é só para uso interno e não é publicado.
