# Definitive Downloader 0.2.8 (local): player voltou a tocar a playlist

Versão de 04/12/2026, logo depois da 0.2.7 (`docs/VERSAO_LOCAL_0_2_7.md`). Não há release nem tag.

## Relato

O usuário clicou para tocar a playlist Chill, que tem Cornfield Chase baixada. O player mostrou "Nenhum arquivo disponível nesta playlist". Antes, ao tocar uma faixa, ele já tinha mostrado "Não foi possível ouvir esta fonte", sem que eu conseguisse reproduzir.

## Causa

- `PlayerLibrary.collection` rodava a consulta em `database.run`, que é um `Isolate.run`, e montava os itens chamando `local(...)`, um método da instância. Por isso o fechamento levava junto o próprio `PlayerLibrary`.
- Desde a 0.2.4, `PlayerLibrary` guarda `stream` (endereço do motor para Ouvir), e por ele chega ao motor.
  - **Windows 0.2.6**: o motor passou a guardar as reservas aquecidas, com `Process` e `Future`.
  - **Android 0.2.5**: o motor passou a guardar `ready`, um `Future`.
- Esses objetos não podem ir para outro isolate, então `Isolate.run` falhava com "object is unsendable".
  - Tocar a playlist (`playCollection`) mostrava "Nenhum arquivo disponível".
  - Ouvir uma faixa baixada (`listenTrack`, que também chama `collection`) mostrava "Não foi possível ouvir esta fonte".
- **No Android, o defeito também estava na release publicada 0.2.5.**
- Não aparecia nos testes porque os fakes e o diagnóstico `--check-player` criam um `PlayerLibrary` sem `stream`. Eu também conferi com uma cópia do banco usando um `PlayerLibrary` sem `stream`, e lá funcionou.

## Correção

- Em `collection`, só linhas simples atravessam o isolate (`LibraryRepository.readTrack`, estático). Os `AudioItem` são montados depois, fora dele.
- As outras consultas do `PlayerLibrary` (`found`, `preferences` e `savePreference`) não usam a instância. O teste novo também as cobre.

## Testes

- Teste novo em `music_player_test`, "tocar a playlist com o motor aquecido: nada do motor atravessa o isolate do banco":
  - banco real, faixa concluída com arquivo e um `stream` que guarda um `ReceivePort`, que não pode ir para outro isolate (como o motor aquecido);
  - com só a `collection` antiga, falha com "Illegal argument in isolate message: object is unsendable";
  - com a correção, passa.
- Áreas player e ui_player + `music_search_test` + `architecture_test`: 35 testes aprovados. Análise sem problemas.
- Regra para o código: closures enviadas a `database.run` ou `Isolate.run` não devem usar membros de objetos que alcancem o motor, o player ou a rede. Devem devolver dados simples e montar o resto fora do isolate.
