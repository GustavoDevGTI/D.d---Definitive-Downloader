# Paridade completa Android — execução por funcionalidades

Pedido de 05/11/2026: todas as funções já operacionais do app devem funcionar no smartphone. A 0.1.49 é a base técnica; não encerra a implementação mobile. Esta lista é o acompanhamento de execução e será atualizada por evidência, sem marcar telas ou contratos como integrações concluídas.

Estados: **validado** (cenário Android executado), **parcial** (parte implementada ou validação faltante), **pendente** (integração faltante). “Validado” não significa todo aparelho/catálogo.

Orientação posterior de 06/11/2026: testes humanos no APK somente depois de implementar a paridade das funções já operacionais no desktop. Até lá, continuar com testes automatizados essenciais/focados e emulador isolado; não pedir login, desbloqueio de sessão ou conferência manual de cada APK. Ensaio de conta real e aparelho físico são evidências distintas, sem marcá-los como aprovados por fixtures. O fluxo Spotify/PKCE antigo foi substituído pelo serviço de playlists públicas, conforme a seção 4.

## 1. Base Android e uso por toque

- [x] Projeto Android, APK versionado, marca, SQLite nativo e cofre — validado no emulador API 36.
- [x] Coleções/Downloads com teclado, telas em pé/deitadas e player interno a Músicas — widgets e rodada nativa.
- [x] Seleção de MP3 pelo sistema, cópia numerada, conservação do original e persistência após reabrir — validado com fixture local.
- [x] Player Android próprio: tocar arquivo local, fila, avançar/voltar, aleatório, repetir faixa/lista e volume — smoke nativo.
- [ ] Validar capas escolhidas por documentos, CSV real, texto ampliado, tablet e gestos de seleção/reordenação no aparelho.
- [ ] Testar todo o editor por toque: títulos, referência/ID, numeração, revisão e posições protegidas, sem depender de Ctrl/F2/clique direito.

## 2. Motor de fontes musicais — prioridade de implementação

- [x] Runtime Android CPython/FFmpeg/QuickJS, módulos portáveis travados por hash, processo/grupo próprios e codecs executados no emulador; nenhum EXE Windows.
- [x] SoundCloud: busca pública nativa, revalidar ID/duração/versão, áudio completo público, MP3 validado, capa/tags. Ensaio real sem conta com duas ocorrências da mesma faixa; não comprova todo catálogo.
- [x] YouTube Music: busca pública e download de áudio de catálogo com revalidação, MP3 completo e capa/tags — LEAP/Sick Sense, 4.801.742 bytes, sem conta. Regras de versão/explícita seguem o domínio; não é cobertura de todo catálogo.
- [ ] YouTube — parcial: núcleo compartilhado de link manual/aprovação implementado no Android; falta ensaio nativo separado de links manuais/videoclipes.
- [ ] Deezer — parcial: busca pública executada no Android e backend portátil dos blocos validado por vetor conhecido. Conexão/cofre/obtenção completos implementados no núcleo, mas ainda sem ensaio de sessão/arquivo real no Android.
- [ ] Preservar referência original, origem efetiva, tentativas por provedor e mensagens sanitizadas em todos os adaptadores.
- [ ] Fonte indisponível/DRM/prévia nunca pode produzir conclusão simulada; ouvir não confirma nem baixa.

## 3. Fila completa e integridade de arquivos

- [x] MP3 direto no Android: fila real com servidor HTTP local de fixture, 65.244 bytes, medições, tags e duração nativa. Não é obtenção de plataforma nem prova de todos os servidores públicos.
- [ ] Iniciar, pausar/limitar, parar e tentar novamente na UI — parcial: fila HTTP e pausa/retomada pelo controlador passaram no Android; SoundCloud teve pausa durante recebimento/cancelamento no processamento, sem grupo próprio restante. Falta rodada dos botões de parada/retry e demais estados no aparelho.
- [x] Extras prontos entram no final e são baixados na mesma execução: teste Android com link direto durante a primeira transferência, seguido de quatro conclusões.
- [x] Reordenar slots livres no Android: durante transferência e após substituição com lacuna; concluída conserva bytes/posição. Falhas/pausa/proteções também têm contratos focados compartilhados; nomes/IDs continuam protegidos.
- [x] Recuperação manual Android: arquivo do teste removido, revisão no primeiro clique, aprovação sem download e novo clique para obter. ID, posição e caminho conservados.
- [ ] Duplicatas — parcial: popup por toque com nova versão/Fazer para todos e exclusão autorizada passou no Android; mídia não substituída ficou idêntica e diário vazio. Manter/cancelar/interrupção contam com testes compartilhados, mas ainda sem rodada nativa separada de todos esses cenários.
- [ ] Publicação/histórico — parcial: cópias SoundCloud e fila HTTP Android tiveram duração/tags, conclusão SQLite e M3U8. Na 0.1.55, três force-stops reais e quatro processos com HTTP de fixture passaram: publicação anterior ao commit reconciliada sem rede; recebimento parcial retomado por comando; revisão persistida e reposição somente após escolha e novo comando. Histórico, posições, ausência de cache completo e M3U8 final conferidos. Janelas adicionais de publicação/substituição e demais provedores/contas continuam pendentes.
- [ ] Busca, filtros, ordenação, seleção, colunas ajustáveis/reset e listas contínuas com grande volume no dispositivo.

## 4. Contas e importação — fluxo atual (0.1.111)

- [ ] Spotify público — implementado via `ManagedSpotifyPlaylists`: o app envia o link por HTTPS ao Worker Cloudflare, que consulta a CheckLeaked/RapidAPI e devolve metadados completos. No fluxo padrão não há login Spotify no D.d, cliente OAuth, SDK ou callback/PKCE a cadastrar. Falta o ensaio completo com uma playlist real no Android nesta rodada; os cenários sintéticos não validam o provedor.
- [ ] Spotify privado/indisponível — o serviço público não o lê. O app orienta tornar a playlist pública e repetir a importação. Validar o modal e a repetição no Android; não apresentar esse caso como autenticação Spotify pendente nem prometer importação privada. Trackhop é alternativa configurável, fora do fluxo padrão e sem hospedagem própria declarada.
- [ ] Deezer — implementado login privado do app com usuário/e-mail e senha, captura automática de ARL e validação no motor antes de guardar no cofre. Nenhum campo ARL manual ou leitura de perfil do navegador. Login social fica desativado; conta criada com Google precisa ter senha Deezer. Fixture HttpOnly/origem/limpeza passou anteriormente; login e arquivo reais no Android continuam sem comprovação.
- [ ] Oferta Deezer — após importar playlist Spotify/Deezer desconectado, permitir **Deixar para mais tarde** sem perder a playlist. Repetir a oferta na próxima importação enquanto desconectado. Abertura manual mostra Cancelar; conferência manual exige conectar, retomada automática respeita o adiamento. O fluxo sintético atualizado da 0.1.105 passou; validar com conta real depois.
- [ ] Importar integralmente playlists públicas Deezer, YouTube, YouTube Music e SoundCloud — leitores compartilhados implementados, lendo páginas durante a importação. Falta completar ensaios Android reais por origem, inclusive metadados/contagem e cancelamento. YouTube Music público continua sem login obrigatório.
- [ ] Nova playlist vazia ou com link opcional; mistura de listas, faixas e arquivos locais — implementado; completar os cenários por toque com manter/substituir/cancelar duplicatas.
- [ ] Conferência automática, candidata exata antes das alternativas, destaque/filtros, usar versão, informar fonte manual e referência exata — implementado; evidência de fixtures não substitui comparação com catálogo real.
- [ ] Captura com sessão — X, Instagram, TikTok e Facebook têm janela privada sob demanda e sessão no cofre; Bluesky/Pinterest são públicos. A 0.1.110 validou páginas sem conta e fixtures nativas, mas não autenticou uma conta real nem comprovou que o conteúdo restrito é liberado. Threads continua sem extrator.

## 5. Biblioteca, pastas e integração com Android

- [ ] Gestão completa de playlists/grupos/capas e pastas associadas por toque, preservando mídias nas operações apropriadas.
- [ ] Pastas públicas/SD — parcial: destino direto SAF implementado na 0.1.54, além da exportação independente da 0.1.53. Seletor, publicação/hash/M3U8, retry sem nova rede, player/capa/tags pela URI e MP3 importado passaram em Documents no emulador. Revogar/reselecionar passou. Na 0.1.55, force-stop antes do commit e diário preparado após renomeação real recuperaram a publicação sem nova rede/cache; recusas de limpeza de symlink/MP3 completo também passaram. SD físico, nuvem, falta de espaço e demais janelas de interrupção seguem pendentes.
- [ ] Abrir pasta/localização — parcial: navegador de mídia do app com subir/abrir/compartilhar por FileProvider e exportar cópia. Navegação/exportação passaram no emulador; falta exercício separado do aplicativo receptor para Abrir/Compartilhar e gerenciadores de diferentes fabricantes.
- [x] Receber links e MP3 pelo Compartilhar: intents reais, revisão da coleção, cancelamento sem alterações e MP3 copiado/numerado sem download passaram automaticamente no Android. Caixa relacional limitada conserva recebidos; fluxos de múltiplos arquivos/restauração e duplicatas recebidas continuam com cenários nativos adicionais pendentes.
- [ ] Ausência/perda de permissão — parcial: revogar impede acesso sem marcar arquivo como apagado; selecionar a mesma pasta recupera o vínculo. Destino ausente durante publicação repetiu só escrita após voltar. Exclusão externa exigiu revisão+escolha+novo clique, inclusive após reabrir o processo na 0.1.55. SD removido e espaço insuficiente reais pendentes. Proteção de conteúdo público desconhecido da exportação e substituição exata do destino primário também passaram; interrupção da própria substituição/SD ainda sem ensaio nativo.

## 6. Ciclo de vida e execução em segundo plano

- [x] Serviço de primeiro plano para trabalho ativo, notificação e controles de fila: HTTP completou duas ocorrências com Activity encerrada. Pausa/retomada pelo mesmo controlador das notificações passou; timeout e force-stop ainda exigem cenários próprios abaixo.
- [x] Serviço/sessão de mídia e player em segundo plano: MediaPlayer e motor persistem fora da Activity; avanço automático e transportes passaram com Activity encerrada/reaberta. Notificações de mídia e downloads coexistem; testes concedem permissão somente ao pacote isolado.
- [ ] Foco de áudio/fones já têm tratamento básico nativo; validar chamadas, desconexões e competição com outro áudio em aparelho físico.
- [ ] Ciclo de vida — parcial: encerrar/reabrir a Activity duas vezes conservou o mesmo Dart/MediaPlayer/fila e encerrou o serviço ao finalizar. Rotação/force-stop/morte do processo/fones e limites temporais do sistema ainda têm cenários próprios pendentes; não há autorestart de trabalho.
- [ ] Persistência após encerramento — parcial: force-stop/reabertura reais passaram para publicação SAF, recebimento parcial e revisão de reposição; sem obtenção automática, sem duplicar histórico/publicação e com limpeza do staging parcial da tentativa retomada. Morte pelo OS em todas as janelas, reinício do aparelho, timeout e serviço de mídia ainda exigem cenários próprios.

## 7. Critério de conclusão

Uma função só muda para validada após seu fluxo real no Android, com testes essenciais + focados. A regressão completa fica para impacto amplo suspeito ou release. Contas/provedores reais são ensaios separados, sem segredos em logs. Nada é removido do escopo para tornar o checklist verde.

Transferir entre contas, backup, IA, captura de outras categorias e formatos especiais que ainda são planejados no Windows permanecem no plano de produto; não são capacidades já entregues que possam ser anunciadas como portadas agora.

## Entregas atuais e validação adiada

A 0.1.105 retomou o Android com smoke, fila, contas sintéticas, pastas e documentos SAF, segundo plano e recuperação após force-stop. A 0.1.110 publicou Windows e Android ARM64 e acrescentou captura, destino por playlist, login social restrito e Status Saver. Os detalhes e limites estão em `RELEASE_0_1_105.md` e `RELEASE_0_1_110.md`; evidências antigas não foram estendidas automaticamente a código novo.

- [x] Status Saver com arquivos de fixture e seletor SAF real no emulador na 0.1.110: extração, descarte do vídeo mudo, playlist e limpeza temporária.
- [ ] Status Saver com WhatsApp real/Business, seletor de fabricantes diferentes e telefone físico.
- [ ] Destino individual de playlist e substituição de mídia do destino anterior no Android após as correções 0.1.111.
- [ ] Adição da captura com duplicatas: manter, substituir, Fazer para todos e cancelar por toque após a 0.1.111.

Pedido de 30/11/2026: nenhuma suíte, emulador ou teste humano nesta etapa de correções. Os cenários preparados na 0.1.111 aguardam execução posterior; não são resultados aprovados. A lista de contas/provedores reais está consolidada em `VALIDACAO_PENDENTE_0_1_111.md`.