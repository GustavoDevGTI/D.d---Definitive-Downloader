# Definitive Downloader 0.2.7 (local): Ouvir YouTube Music e SoundCloud fora da Pesquisar

Versão de 04/12/2026, logo depois da 0.2.6 (`docs/VERSAO_LOCAL_0_2_6.md`). Não há release nem tag.

## Relatos do usuário

1. **"YouTube Music tá sem prévia"**: na Conferência, uma candidata do YouTube Music ("Once Upon a Time", Evgeny Grinko) mostrava só Abrir referência e Copiar link.
   - **Causa**: desde a 0.2.4, o player toca a música inteira de YouTube, YouTube Music e SoundCloud pelo endereço do motor (`streamUrl`), mas só a Pesquisar usava isso. `canListenTrack` e `canListenCandidate` ainda seguiam a regra da 0.1.48, que tratava essas fontes como sem áudio interno.
   - **Correção**: `PlayerLibrary.streams(kind)` informa quando a fonte toca pelo motor, ou seja, quando há `stream` e a fonte é YouTube, YouTube Music ou SoundCloud. Com isso, Conferência, linhas da playlist e Informações mostram **Ouvir** (música inteira, nunca "prévia").
   - Ouvir continua sem aceitar correspondência e sem iniciar download.
   - Sem o endereço do motor, nada muda: continua só referência e copiar link.

2. **"Tentei reproduzir a música e deu erro"** (player com "Não foi possível ouvir esta fonte"): não reproduzido.
   - Pelo diagnóstico do player do app instalado (`--check-player`), tocaram:
     - o MP3 Deezer baixado na 0.2.6 (127 s, modo local);
     - as prévias Deezer das faixas prontas da coleção Chill (2329637005, 3371083251, 1137370842).
   - A coleção Chill foi lida no banco só para leitura: só Cornfield Chase tem arquivo; as demais estão prontas, sem arquivo. Falta saber qual faixa ou botão deu o erro.

3. **"Sempre que uma nova versão é lançada ela substitui a versão antiga"**:
   - O Windows já tinha uma única instalação real, que a 0.2.6 substituiu (mesmo AppId).
   - O segundo "D.d" do menu Iniciar era a cópia de teste "D.d Installer Verification" 0.1.96, que `tools/test_windows_installer.ps1` deixou ao rodar com `-SkipUninstall`. Ela foi removida pelo próprio desinstalador (`DdbInstallerProbe`).
   - Ficaram só "Definitive Downloader" e o atalho de desinstalar. A biblioteca e o app não foram tocados.
   - Regra: não deixar cópias de teste registradas e instalar sempre por cima da versão atual.

## Testes

- `music_player_test` com um teste novo: com endereço do motor, YouTube Music e SoundCloud oferecem Ouvir na conferência e na faixa, e fonte sem vínculo continua sem Ouvir. O teste antigo, sem endereço do motor, continua sem Ouvir.
- Áreas player e ui_player + architecture: 29 testes aprovados.
- Análise dos arquivos alterados sem problemas.
- O Ouvir dessas fontes usa o mesmo caminho validado na 0.2.4 (Pesquisar), inclusive no Android. Não houve teste nativo novo.
