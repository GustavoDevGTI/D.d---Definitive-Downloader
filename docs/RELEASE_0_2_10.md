# Definitive Downloader 0.2.10 — Windows e Android

Corrige o Android fechando sozinho na primeira abertura da 0.2.9. Instalador Windows x64 e APK Android ARM64 da mesma versão.

## Antes de instalar no Android

- **Desinstale a versão anterior primeiro.** A assinatura de teste do APK mudou nesta versão, e o Android recusa instalar por cima ("App não instalado").
- Quem instalou a 0.2.9 do zero não perde nada, porque ela não chegava a abrir. Quem vinha atualizando desde versões anteriores perde a biblioteca do app no Android ao desinstalar; as músicas salvas em pastas públicas continuam lá.
- O Windows atualiza por cima normalmente.

## Android: o app fecha na primeira abertura

- **O problema na 0.2.9**: numa instalação nova, o app fechava logo ao abrir, sem mostrar nada.
- **A causa**: a otimização do APK de release removia partes da biblioteca usada para descompactar o motor musical (Python e FFmpeg). Na primeira abertura, ao preparar o motor, essa biblioteca falhava e derrubava o app inteiro.
  - Quem atualizava por cima de uma versão antiga não via o problema, porque o motor já estava descompactado. Por isso os testes da 0.2.9, feitos atualizando, não pegaram o defeito.
- **Agora**:
  - a otimização preserva essa biblioteca, e o motor se prepara normalmente na primeira abertura;
  - se o motor falhar por outro motivo, a operação mostra o erro e o app continua aberto.

## Validação

- **Análise estática**: sem problemas (Android e Windows).
- **Defeito reproduzido** no emulador `Definitive_API_36` (Android 16) com o APK 0.2.9 ARM64 publicado, em instalação limpa: o app fecha com `ExceptionInInitializerError` ao descompactar o motor.
- **APK 0.2.10, instalação limpa** no mesmo emulador:
  - ARM64: abre e continua aberto, sem nenhum erro do app;
  - x86_64: o motor musical fica pronto, e a pesquisa "Coldplay" pelo app trouxe o artista com 25 mais tocadas e 49 resultados.
- **Windows**: instalador 0.2.10 atualizou a 0.2.9 instalada; o app abriu e o motor musical iniciou.
- **Não rodados**: regressão Dart offline e testes nativos, porque o código Dart não mudou (só a configuração do APK e o tratamento de erro do motor no Android).
- **Não validado**: celular físico; contas reais nas plataformas.

## Pacotes

Instalador Windows x64 e APK Android ARM64, com assinatura de teste. As somas SHA-256 estão em `SHA256SUMS.txt`. O APK x86_64 (emuladores) é só para uso interno e não é publicado. O motor musical do Windows é o mesmo da 0.2.9.
