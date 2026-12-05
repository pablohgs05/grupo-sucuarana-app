# Regressões de PDF em testes de estresse

Este documento descreve as correções propostas após análise de um PDF longo
gerado em Android. **Não versionar PDFs, fotos, nomes, documentos ou dados
operacionais de testes de campo**. O teste automatizado utiliza apenas dados
sintéticos.

## Fonte dos problemas

- Texto arbitrário com pontuação fora de WinAnsi aparecia com glifos ilegíveis
  ao utilizar as fontes PDF Helvetica embutidas.
- Narrativas extensas podiam terminar em uma palavra isolada na página seguinte.
- A última equipe de uma lista curta podia ficar sozinha na página posterior.
- Fotografias de alta resolução eram incorporadas sem otimização ao PDF.

## Mudanças

1. O conteúdo é preservado integralmente no relatório/SQLite. Quatro
   variantes **Liberation Sans** 2.1.5 (SIL OFL 1.1,
   `app-mobile/assets/fonts/OFL.txt`), com as mesmas métricas da Arial usada
   no modelo institucional do cliente, são incluídas como assets da APK e
   embutidas no PDF, **sem internet**. Acentos, travessões, aspas
   tipográficas, marcadores e setas cobertos pela fonte são preservados.
   Símbolos de status viram texto (`✅`/`✔` → `[OK]`, `❌` → `[X]`,
   `⚠` → `[ATENCAO]`); demais emojis são omitidos no PDF; outros símbolos
   raros recebem `[U+XXXX]`. O texto original não muda na persistência.
2. Cada parágrafo de narrativa é um único bloco justificado, com recuo na
   primeira linha, que continua na página seguinte quando necessário
   (`TextOverflow.span`). Antes, os parágrafos eram fatiados a cada ~260
   caracteres, o que quebrava linhas no meio da frase.
3. Equipes e recursos aparecem em lista com marcador, como no modelo. Blocos
   curtos (até 600 caracteres) ficam juntos; blocos maiores podem fluir entre
   páginas, porque um bloco inseparável maior que a página não pode ser
   diagramado.
4. Ao adicionar imagens, o seletor solicita dimensões de até 1800 × 1800 px
   e qualidade 80. As cópias armazenadas pelo app são independentes da foto
   original da galeria.
5. Fotos grandes já existentes são redimensionadas/comprimidas na geração
   do PDF em um isolate, sem alterar o anexo persistido. PNG com canal alfa
   conserva a transparência quando reprocessado; imagens pequenas não
   sofrem recompressão.

6. Identidade visual do modelo do cliente (PR #72): brasão oficial na capa,
   no cabeçalho de todas as páginas e no bloco de assinatura; seção 1 e
   dados da operação como "Rótulo: valor"; fotos com legenda
   `Anexo NN – ...` embaixo, normalmente duas por página, sem o nome interno
   do arquivo; campo opcional "Cargo/função do responsável" na capa e na
   assinatura.

## Restrições e testes

- Otimizar imagens envolve um custo temporário de memória durante o decode;
  não garante funcionamento com qualquer volume de fotos/qualquer Android.
- Não alterar regras de obrigatoriedade, números, signatures ou dados
  fornecidos pelo cliente.
- `flutter test --coverage`, `flutter analyze` e a validação página a
  página do PDF devem passar.
- Testar novamente com APK da PR, relatório fictício longo e fotos sintéticas.
  Verificar legibilidade, paginação, tempo de geração, consumo de memória e
  funcionamento offline.
- A checklist real de force stop, reinicialização e preservação dos anexos
  permanece no M10.

## Segurança

Não ativar sincronização para dados reais. O backend de demonstração ainda
exige autenticação, autorização e persistência adequada antes da produção.
