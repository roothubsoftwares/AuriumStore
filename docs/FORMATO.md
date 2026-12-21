# Formato do pacote e do catálogo (versão 1)

## Pacote `.aup`

Um zip **sem compressão** (stored), para o aparelho instalar lendo aos poucos e gastando pouca RAM. A ordem das entradas é fixa:

1. `SIGNATURE` (não existe num pacote não assinado)
2. `ARQUIVOS`
3. `manifest.json`
4. os outros arquivos, em ordem alfabética

Assim o aparelho confere a assinatura e mostra o que vai instalar antes de gravar qualquer coisa. A mesma entrada gera sempre os mesmos bytes.

### `ARQUIVOS`

Uma linha por arquivo do app (todos, menos `SIGNATURE` e `ARQUIVOS`), em ordem alfabética e terminada em `\n`:

```
<sha256 em hexadecimal> <tamanho em bytes> <caminho>
```

### `SIGNATURE`

Duas linhas, no mesmo formato que o firmware já usa para as atualizações do sistema (`core/assinatura.h`):

1. um JSON com `formato`, `tipo` (`"app"`), `nome` (o id), `versao`, `tamanho` e `sha256`, os dois últimos do arquivo **`ARQUIVOS`**;
2. a assinatura Ed25519 da linha 1, em hexadecimal.

### O que o instalador precisa recusar

- assinatura inválida, ou de `tipo` diferente de `app`;
- `ARQUIVOS` diferente do `tamanho` e do `sha256` assinados;
- arquivo que não está na lista, que falta ou que não confere com ela;
- entrada repetida ou comprimida;
- caminho fora das regras abaixo (`..`, `/` no começo, `\`);
- `id` ou `versao` do manifesto diferentes dos assinados;
- pacote sem `SIGNATURE` com o modo desenvolvedor desligado.

Guardando `ARQUIVOS` e `SIGNATURE` junto do app instalado, o sistema pode conferir os arquivos de novo a cada abertura.

## Pasta do app

| Arquivo | Regra |
|---|---|
| `manifest.json` | obrigatório, abaixo |
| `main.lua` | obrigatório, código-fonte em UTF-8 (bytecode é recusado) |
| `icon.png` | obrigatório, PNG de 144×144 |
| `lang/<idioma>.json` | um para cada idioma do manifesto |
| `ajuda/<idioma>.txt` | opcional, o manual aberto com Opt + I |

Caminhos com letras sem acento, números, `_`, `-` e `.`, até 64 caracteres. Até 200 arquivos, de no máximo 4 MB cada.

### `manifest.json`

| Campo | Regra |
|---|---|
| `id` | `a-z`, `0-9` e `_`, até 23 caracteres; igual ao nome da pasta em `oficiais/` |
| `nome` | por idioma (`pt`, `en`, `es`), até 27 bytes; inglês obrigatório |
| `descricao` | por idioma, até 120 bytes; inglês obrigatório |
| `versao` | `1.2.3` |
| `aurium_min` | menor versão do Aurium OS que roda o app |
| `autor` | até 40 bytes |
| `permissoes` | lista com `net`, `sd`, `docs`, `audio`, `mic`, `bt`, `ir`; pode ser vazia |
| `idiomas` | lista com `pt`, `en`, `es`; inglês obrigatório |
| `memoria_kb` | pico de memória estimado, de 1 a 120 |
| `cor` | `#RRGGBB` |

## Catálogo

`catalogo.json` (UTF-8) e, ao lado, `catalogo.json.sig`, no mesmo formato de duas linhas, com `tipo` `"catalogo"` e a série em `versao`.

- `serie`: aumenta 1 a cada catálogo. O aparelho deve recusar uma série menor que a última que viu, para ninguém entregar um catálogo velho.
- `gerado`: data em UTC.
- `apps`: para cada app, os dados do manifesto, `origem` (`"oficial"`), `tamanho`, `sha256` e `url` do `.aup`.
