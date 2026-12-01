# Validação posterior às correções 0.1.111

Estado em 30/11/2026: a implementação foi solicitada agora; os testes foram explicitamente adiados. Esta lista não é comprovação de funcionamento. Não solicitar contas ou começar testes enquanto esse adiamento estiver vigente.

## Rodada offline, quando retomada

Uma execução do núcleo essencial e das áreas `capture`, `collections`, `imports`, `matching`, `connections`, `storage` e `ui_collections` pelo `tools/test_project.ps1`, sem repetir os mesmos arquivos entre áreas. Conferir especialmente:

- Capturar o mesmo áudio duas vezes e adicionar à mesma playlist: manter/substituir, Fazer para todos e cancelar. Confirmar IDs, referência exata, autorização manual e ausência de download automático.
- Duplicatas com uma faixa antiga tocando: retirar somente a ocorrência substituída do player; manter o restante da fila.
- Mudar o destino depois de concluir arquivos, reservar outro destino e substituir a ocorrência antiga: remover somente o arquivo escolhido, preservar os demais, restaurar pelo diário em falha e atualizar as M3U8 dos destinos envolvidos.
- Recusar arquivo externo, original importado, arquivo compartilhado e caminho sem vínculo no histórico.
- Fila de conferência: importar outra playlist, pausar/retomar sem reiniciar o trabalho concluído, excluir somente a playlist ativa e manter as demais na fila; download pronto em paralelo à conferência somente de pendentes.
- Oferta Deezer adiada na importação, retomada automática silenciosa e conferência manual pedindo conexão.

Regressão completa fica para suspeita de impacto amplo ou publicação. Nenhuma chamada real ao gateway deve fazer parte dos testes offline.

## Contas e provedores reais — execução posterior separada

| Fluxo | Verificação necessária | Evidência ainda ausente |
| --- | --- | --- |
| Spotify público | Colar link, completar metadados/contagem pelo gateway, receber oferta Deezer e abrir a conferência; não exigir OAuth Spotify do usuário. | Nova rodada real do fluxo integrado no Android e Windows desta versão. |
| Spotify privado/indisponível | Orientação para tornar pública e tentar novamente; não importar lista parcial nem perder uma coleção existente. | Ensaio manual do modal e da repetição. |
| Deezer | Login por e-mail/usuário e senha na janela privada; botões sociais inativos; captura automática do ARL, validação antes do cofre, reabrir sessão e obter um arquivo completo. | Conta real nos dois sistemas; fixture de cookie não é login real. |
| Conta Deezer criada com Google | Recuperar/definir a senha no serviço e usar essa senha no D.d; o app não simula o login Google bloqueado. | Ensaio com esse tipo de conta, sem copiar cookies do navegador nem pedir ARL manual. |
| YouTube/YouTube Music e SoundCloud | Importação completa, faixa exata antes das alternativas, download real e referência correta. YouTube Music público sem login obrigatório. | Cobertura atual por provedor nos dois sistemas; ensaios antigos isolados não cobrem todo catálogo. |
| X, Instagram, TikTok e Facebook | Conteúdo que peça conta, login na janela privada, nova análise com a sessão, arquivo real; sessão recusada apagada, sair e cancelar sem efeitos. | Login e liberação de conteúdo com conta real; as páginas sem conta da 0.1.110 não comprovam isso. |
| WhatsApp/Business, Android | Escolher a pasta real pelo SAF, status com/sem som, seleção, MP3 e playlist, original intacto e limpeza de cache. | WhatsApp real, Business e seletor de telefone físico; a 0.1.110 usou fixture. |

Registrar sistema, versão do app, origem, resultado e limites. Nunca incluir ARL, cookies, senha ou chaves em logs/documentos. Teste que falhou deve manter sua pendência; login visual não equivale a arquivo completo validado.

Threads permanece fora das fontes implementadas, pois ainda precisa de extrator. Isso é desenvolvimento planejado, não um teste de login pendente.
