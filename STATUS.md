# Status do projeto

**Atualizado em:** 2026-12-19
**Fase:** MVP offline-first (M0–M9 prontos), preparando a versão 1.0 para uso real

## Entregue

- Fluxo offline completo: criar, retomar, revisar e apagar relatórios no SQLite local.
- Anexos guardados na área privada do app, com legenda e ordem.
- Fotos pela câmera do app (o original não vai para a galeria) ou pela galeria.
- Localização (GPS), modelo do aparelho e demais metadados removidos da foto
  ao anexar e de novo ao montar o PDF.
- PDF no modelo institucional do cliente, com brasão, pré-visualização,
  compartilhamento e impressão. PDFs compartilhados são apagados do cache.
- Nome "Suçuarana Relatórios", ícone e abertura com o brasão.
- Backup automático do Android desligado (os dados não vão para a conta Google).
- Bloqueio de print e gravação de tela na build de release (as builds de teste
  continuam permitindo print para relatar problemas).
- Relatórios e fotos cifrados no aparelho (AES-256-GCM). A chave fica no
  Android Keystore (`flutter_secure_storage`). Dados de versões anteriores são
  cifrados na primeira abertura, e a cópia antiga em texto é removida.
- App trancado com a digital/PIN do próprio aparelho ao abrir e depois de
  2 minutos em segundo plano. Aparelho sem bloqueio de tela recebe um aviso.
- CI com análise e testes Flutter e testes do backend.

## Falta para a 1.0

- Gerar a chave de assinatura e cadastrar os segredos no GitHub
  (`docs/13-assinatura-e-release.md`). O identificador definitivo
  (`br.org.sucuarana.relatorios`) e o workflow de release assinada já existem.
- Definir o registro oficial em caso de perda do aparelho (por exemplo: o PDF
  entregue é o registro oficial).
- Validação em Android real (M10, `docs/08-validacao-android-m10.md`).

## Decisões pendentes do Grupo Suçuarana

- Campos obrigatórios, regra de numeração e assinatura de quem preenche.
- Onde guardar os relatórios fora do aparelho (`docs/11-armazenamento-compartilhado.md`).

O backend (Spring Boot) e a sincronização não fazem parte da 1.0.
