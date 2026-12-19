# Segurança e LGPD

Este produto pode tratar dados pessoais e informações sensíveis de vítimas, equipes e localização. A documentação não substitui orientação jurídica; a organização deve confirmar controlador, operador, bases legais, retenção e canal de atendimento.

## Regras obrigatórias

- Coletar somente o mínimo necessário para a finalidade do relatório.
- Manter dados e fotos no dispositivo até uma sincronização autorizada e explícita.
- Criptografar dados em repouso e em trânsito antes da primeira distribuição de produção.
- Não registrar dados pessoais em logs, analytics, screenshots, fixtures ou mensagens de erro.
- Usar contas individuais, menor privilégio, rotação de credenciais e segredos fora do Git.
- Definir retenção, eliminação, exportação e resposta a incidentes com a organização.
- Fazer backup e restauração testados; acesso administrativo deve ser auditável.

## Como o app protege os dados hoje

- Conteúdo dos relatórios e fotos cifrados no aparelho com AES-256-GCM. A chave
  é gerada no próprio aparelho, fica no Android Keystore e não sai dele.
- Backup automático do Android desligado: a chave não é copiada, então um
  backup dos dados seria ilegível de qualquer forma.
- Fotos sem GPS e sem outros metadados, no anexo e no PDF.
- Se a chave sumir, o app para e avisa, em vez de criar outra: criar uma nova
  chave deixaria os relatórios existentes ilegíveis.
- Limite: desinstalar o app ou limpar os dados apaga a chave e os relatórios.
  O PDF entregue continua sendo a cópia fora do aparelho.

## Checklist antes de produção

- [ ] DPIA/avaliação de impacto e inventário de dados aprovados.
- [ ] Política de privacidade e consentimentos revisados.
- [ ] Modelo de ameaça e revisão de dependências concluídos.
- [ ] Autenticação, autorização e rate limiting implementados.
- [ ] Banco com migrations, backups e acesso de rede restrito.
- [ ] Fluxo de apagamento e atendimento ao titular testado.

O endpoint de saúde é deliberadamente limitado a status técnico e não deve expor banco, ambiente, versão detalhada ou dados operacionais.
