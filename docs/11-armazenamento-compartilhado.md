# Armazenamento compartilhado — alternativas para validação do cliente

Situação atual: SQLite e anexos no dispositivo; exportação e compartilhamento
manual de PDF. A sincronização experimental não deve ser ativada em builds de
campo porque a API de desenvolvimento ainda não possui autenticação adequada.

## Recomendação em avaliação (18/12/2026)

- Manter o fluxo offline-first, sem depender de conexão para salvar ou gerar PDF.
- Se a necessidade for apenas arquivar PDFs finalizados, avaliar Google Drive
  institucional com acesso individual e controlado. Se o Grupo for elegível
  ao Google Workspace para organizações sem fins lucrativos, a oferta gratuita
  indica 100 TB de armazenamento compartilhado e drives compartilhados.
- Se for preciso consultar, editar e sincronizar registros estruturados entre
  dispositivos, avaliar API autenticada e banco persistente (por exemplo, uma
  combinação de PostgreSQL e Drive institucional para arquivos).
- Definir titularidade institucional, permissões por função, dados mínimos,
  retenção, backups e recuperação de acesso antes de usar dados reais.
- Não compartilhar senha de conta institucional, não embutir credenciais de
  serviço no APK, não habilitar links públicos. Confirmar escopos OAuth
  e a arquitetura de upload autenticado; contas de serviço não possuem cota
  própria de armazenamento no Drive.
- Para sincronização futura: fila local, identificador estável, idempotência,
  confirmação de upload, repetição segura e tratamento de conflitos. A numeração
  oficial ainda depende de uma regra do cliente.

## Perguntas pendentes

1. O histórico completo é acessível a todos ou só à coordenação?
2. O grupo possui Google Workspace institucional e é elegível ao programa
   para organizações sem fins lucrativos?
3. É necessário compartilhar somente PDFs ou também dados editáveis e anexos?
4. Qual a regra de aprovação, numeração e retenção?
5. Qual o volume esperado de relatórios e arquivos?

Fontes oficiais (consultadas em 18/12/2026):
- https://www.google.com/intl/pt-BR/nonprofits/offerings/workspace/
- https://support.google.com/nonprofits/answer/15503706?hl=pt-BR
- https://developers.google.com/workspace/drive/api/guides/handle-errors

Nenhuma integração de nuvem é habilitada por esta decisão em avaliação.
