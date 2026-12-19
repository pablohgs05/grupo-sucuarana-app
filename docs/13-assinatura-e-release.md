# Assinatura e versão de release

O app usa o identificador **`br.org.sucuarana.relatorios`**, montado a partir
do domínio do grupo (`sucuarana.org.br`). Ele não pode mudar depois: um
identificador novo vira outro app, e os relatórios salvos ficam presos no
antigo.

## A chave de assinatura

Todo APK de release é assinado com uma única chave. Duas regras:

- **Se a chave se perder, ninguém consegue mais atualizar o app**: seria
  preciso desinstalar (perdendo os relatórios do aparelho) e instalar outro.
- **Se a chave vazar, alguém pode criar uma "atualização" falsa.**

Por isso, a chave fica em três lugares, e em nenhum outro:

1. nos segredos do GitHub deste repositório, para o CI gerar o APK assinado;
2. no gerenciador de senhas do Pablo (arquivo `.jks` + senhas);
3. no gerenciador de senhas do Taynan (arquivo `.jks` + senhas).

Nunca coloque o `.jks` ou o `key.properties` no Git, no WhatsApp, no e-mail
ou em um drive compartilhado. O `.gitignore` já bloqueia esses arquivos.

A **chave da criptografia dos relatórios é outra coisa** e não precisa de
dono: cada celular gera a sua no Android Keystore, e ela nunca sai do aparelho.

## Gerar a chave (uma vez só)

Em um computador confiável, com o JDK instalado (o do Android Studio serve):

```bash
keytool -genkeypair -v \
  -keystore sucuarana-release.jks \
  -alias sucuarana \
  -keyalg RSA -keysize 4096 \
  -validity 10950
```

- Use senhas fortes, **sem a barra invertida `\`**.
- `10950` dias são 30 anos.
- Nos dados de nome e organização, pode usar "Grupo Suçuarana".

Depois, guarde o `sucuarana-release.jks` e as senhas nos dois gerenciadores
de senhas (itens 2 e 3 acima) **antes** de seguir.

## Cadastrar os segredos no GitHub

Gere o texto em base64 do arquivo:

```bash
base64 -w 0 sucuarana-release.jks > jks.txt      # Linux
certutil -encode sucuarana-release.jks jks.txt   # Windows (apague as linhas BEGIN/END)
```

Em **Settings → Secrets and variables → Actions → New repository secret**
(é preciso ser administrador do repositório), crie:

| Segredo | Valor |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | conteúdo de `jks.txt` |
| `ANDROID_KEYSTORE_PASSWORD` | senha do arquivo |
| `ANDROID_KEY_ALIAS` | `sucuarana` |
| `ANDROID_KEY_PASSWORD` | senha da chave |

Apague o `jks.txt` depois de cadastrar.

## Gerar o APK de release

**Actions → Android Release → Run workflow**, ou crie uma tag `v1.0.0`.

O workflow:

- recusa rodar sem os quatro segredos;
- confere que o APK **não** foi assinado com a chave de debug;
- confere que o APK **não** pede permissão de internet;
- apaga os arquivos da chave do runner no fim;
- publica o APK e o `.sha256` como artefato.

Antes de cada versão nova, aumente o `version:` do `pubspec.yaml`. O número
depois do `+` precisa sempre crescer.

## Builds de teste

O Android Field Build continua gerando APK **debug** para o M10. Ele é
assinado com a chave de debug e serve só para dados fictícios. Como o
identificador mudou, o APK de teste antigo (`com.example...`) aparece como
outro app. Desinstale-o depois de migrar para o novo.
