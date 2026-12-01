# Definitive Downloader 0.1.111 — pendências da revisão

Entrega local de 30/11/2026, sem release/tag. O usuário pediu implementar as correções e deixar os testes para depois. Não declarar esta entrega validada por contas reais, fixtures, emulador ou regressão.

## Captura e duplicatas

Adicionar a playlist usa a mesma revisão de duplicatas dos links: manter existente, substituir pela recebida, Fazer para todos restrito ao lote ou cancelar sem alterações. O diálogo é compartilhado entre desktop e mobile. A confirmação para substituir uma faixa em reprodução remove essa ocorrência do player antes da substituição, como na adição de links.

O lote da captura mantém o identificador da mídia, a referência, `WEB_AUDIO`, a autorização manual e o modo de extração. Áudios diferentes da mesma página continuam distintos pelo identificador da captura. A captura não vira um download automático nem entra na execução ativa. Foi removida a API de append sem revisão que esse fluxo usava.

## Substituição após mudar de pasta

`PlaylistMediaOwnership` verifica o vínculo exato faixa/caminho/nome/pasta no histórico, a exclusividade do arquivo e o nome de pasta reservado por esta playlist, incluindo os destinos anteriores e nomes numerados. O destino atual não revoga esse vínculo. Arquivo externo, sem histórico ou compartilhado com ocorrência fora da substituição continua recusado; originais importados não são alvos.

A remoção continua reversível pelo diário existente. Não há alteração de schema, movimentação dos arquivos concluídos, renumeração da playlist nem exclusão por prefixo. As M3U8 dos destinos atual e anteriores com mídias registradas também são atualizadas após a substituição.

## Estrutura

- `PlaylistPreparation`: fila de conferências, requisitos de conta, pausa, cancelamento, progresso/estimativa e espera antes de excluir uma playlist. O controlador da biblioteca continua com a apresentação dos resultados e atualização das telas.
- `LibraryImportSources`: escolha do leitor de playlist, política de contas, composição de links e transcrição. Não escreve na biblioteca nem controla a seleção visual.
- `PlaylistMediaOwnership`: comprovação de vínculo para substituição e localização dos sidecars administrados.

As APIs usadas pelas telas de conferência foram preservadas. A divisão é por responsabilidade; não usa arquivos `part` para esconder o tamanho do controlador.

## Acompanhamento e validação posterior

O checklist Android agora descreve o gateway Cloudflare/CheckLeaked no fluxo padrão Spotify, removendo exigências obsoletas de OAuth/PKCE. Preserva os limites reais dos ensaios anteriores. As contas e os provedores reais estão em `VALIDACAO_PENDENTE_0_1_111.md`.

Foram preparados cenários de regressão nos testes existentes de captura e duplicatas: manter/substituir para todos, cancelar sem mutação e substituir mídia do destino anterior com restauração pelo diário. Execução adiada por pedido do usuário, incluindo emulador e testes humanos. Compilação/análise estática, quando executadas, serão registradas separadamente e não contam como testes de comportamento.

Preparação Windows: formatação concluída e análise estática final sem problemas. Compilação Release x64 concluída com `-SkipTests`; a primeira tentativa de link retornou LNK1104 no executável temporário do estágio e a repetição passou sem alteração de código. O motor é o mesmo da 0.1.110. Nenhuma suíte Dart/Python, emulador ou conta real foi executada nesta entrega. APK não recompilado; o núcleo alterado é compartilhado, mas isso não declara validação Android.

Instalador local gerado em `dist/Installer/Definitive-Downloader-0.1.111-Setup-Windows-x64.exe`. Instalação Windows atualizada silenciosamente: registro 0.1.111, binário 0.1.111+112 e `data/app.so` idêntico ao pacote compilado por SHA-256. O app ficou fechado; a biblioteca não foi aberta nem submetida a conferência/download. Sem push, tag ou release.
