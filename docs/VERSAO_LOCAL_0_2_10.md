# Definitive Downloader 0.2.10 (local): Android fechando na primeira abertura

Versão de 17/12/2026, publicada na release v0.2.10 (`docs/RELEASE_0_2_10.md`).

## Pedido

"Quando tento abrir o app no Android ele fecha automaticamente sem nem abrir a primeira vez" (APK 0.2.9 ARM64 publicado, instalação nova).

## Causa

- O APK de release passa pelo R8 em modo completo (padrão do AGP 8+/9), e o projeto não tinha `proguard-rules.pro`.
- O `youtubedl-android` 0.18.1 descompacta o Python e o FFmpeg com o **commons-compress 1.12**. Ao ler um zip, o `ExtraFieldUtils` cria 13 classes por reflexão (`Class.newInstance()`).
- Sem regra de keep, o R8 tornou essas 13 classes abstratas e sem construtor (conferido no `classes.dex` do APK publicado).
- Na abertura, a checagem `health` do motor chama `AndroidMusicAssets.prepare` → `YoutubeDL.init`. Numa instalação nova, ele descompacta o Python e o inicializador estático do `ExtraFieldUtils` falha: `ExceptionInInitializerError` / `class g9 is not a concrete class`.
- É um `Error`, não uma `Exception`: escapava do `catch (Exception)` do executor de `AndroidMusicChannel` e o Android encerrava o processo.
- **Por que os testes anteriores não pegaram**: o APK de release era testado atualizando uma instalação existente no emulador. Com o Python já descompactado, essa leitura do zip não acontece.

## Correção

- `android/app/proguard-rules.pro` (novo): `-keep class com.yausername.** { *; }` e `-keep class org.apache.commons.compress.archivers.zip.** { *; }`, ligado ao `release` em `android/app/build.gradle.kts`.
- `AndroidMusicChannel`: o executor do motor captura `Throwable`. Uma falha futura do motor vira erro da operação ("O motor musical Android não concluiu a operação."), sem fechar o app.
- `AndroidMusicProcess.execute`: também captura `Throwable` para encerrar o processo do motor antes de repassar a falha.
- Dart e Windows: sem mudança de código.

## Testes

- **Reprodução** no `Definitive_API_36` (Android 16, x86_64 com tradução ARM64), instalação limpa do APK 0.2.9 ARM64 publicado: o app fecha com `FATAL EXCEPTION: pool-4-thread-1` → `ExceptionInInitializerError` → `class g9 is not a concrete class`.
- **APK 0.2.10, instalação limpa** (desinstalado antes, sem dados):
  - ARM64: abre na tela inicial e continua aberto; nenhum crash do app.
  - x86_64: abre; a checagem `health` conclui e o motor deixa um processo pré-aquecido.
  - Pesquisa "Coldplay" pelo app (x86_64): artista com 25 mais tocadas e 49 resultados no total.
- **Análise estática** (Flutter 3.47.8): sem problemas, no build Android e no Windows.
- **Windows**: o instalador 0.2.10 atualizou a 0.2.9 instalada (registro `DisplayVersion` 0.2.10); o app abriu e iniciou os 2 processos pré-aquecidos do motor.
- **Não rodado**: a regressão Dart offline e os testes nativos, porque o código Dart não mudou.
- **Não validado**: celular físico.
- No emulador, o motor do APK ARM64 não roda (o processo Python traduzido carrega um `libandroid.so` ARM64 pelo `LD_LIBRARY_PATH`). É limitação da tradução ARM do emulador, não do app; o motor foi validado no APK x86_64.

## Ambiente de build

- Compilado em outra máquina: Flutter 3.47.8, AGP 9.1, JDK Zulu 21, SDK Android 36, Inno Setup 6.7.0.
- **A chave de assinatura de teste mudou** (é a chave de depuração desta máquina). Quem tem uma versão anterior instalada precisa desinstalar antes de instalar a 0.2.10. Decisão do usuário.
- O motor musical do Windows (`music_engine`) é o mesmo da 0.2.9: o código em `runtime/music_worker` não mudou, e o pacote foi copiado da instalação 0.2.9 em vez de recompilado com PyInstaller.
- No Windows PowerShell 5.1, rodar `build_android.ps1` com `*>` aborta na mensagem "Picked up JAVA_TOOL_OPTIONS" do Java no stderr. Rodar com `powershell -File` e redirecionar fora do PowerShell, ou usar o PowerShell 7.
