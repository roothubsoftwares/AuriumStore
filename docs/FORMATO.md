# Formato do pacote e do catálogo (versão 1)

## Pacote `.aup`

Um zip **sem compressão** (stored), para o aparelho instalar lendo aos poucos e gastando pouca RAM. A ordem das entradas é fixa:

1. `SIGNATURE` (não existe num pacote não assinado)
2. `ARQUIVOS`
3. `manifest.json`
4. os outros arquivos, em ordem alfabética, inclusive os de `icones/`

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

A ferramenta acrescenta ao pacote a pasta `icones/` (não crie a sua), feita a partir do `icon.png`: `36.bin` (área de trabalho e Loja), `20.bin` (listas) e `10.bin` (barra superior). Cada arquivo tem 4 bytes (largura, altura, 0, 0) e, por pixel, a cor em RGB565 (byte alto primeiro) e o alfa.

A pasta `loja/` é a página do app na Loja e **não** entra no pacote:

| Arquivo | Regra |
|---|---|
| `loja/<idioma>.txt` | o texto "Sobre", até 600 bytes, um para cada idioma do manifesto |
| `loja/1.png` a `loja/4.png` | de 1 a 4 fotos da tela, 240×135 |

Caminhos com letras sem acento, números, `_`, `-` e `.`, até 64 caracteres. Até 200 arquivos, de no máximo 4 MB cada.

### `manifest.json`

| Campo | Regra |
|---|---|
| `id` | `a-z`, `0-9` e `_`, até 23 caracteres; igual ao nome da pasta em `oficiais/` |
| `nome` | por idioma (`pt`, `en`, `es`), até 27 bytes; inglês obrigatório |
| `descricao` | por idioma, até 120 bytes; inglês obrigatório |
| `categoria` | `jogos`, `ferramentas`, `produtividade`, `educacao`, `midia` ou `comunicacao` |
| `aparelhos` | onde o app roda: `cardputer`, `cardputer_adv` ou os dois |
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
- `midia`: endereço da pasta das imagens.
- `apps`: para cada app, os dados do manifesto e:
  - `sobre`: o texto da página, por idioma;
  - `atualizado`: o dia em que esta versão entrou no catálogo;
  - `icone` e `prints`: nomes de arquivos em `midia`. O nome é o SHA-256 do conteúdo, então a assinatura do catálogo protege também as imagens. O ícone é o `36.bin`; os prints são JPEG de 240×135 sem subamostragem;
  - `origem` (`"oficial"`), `tamanho`, `sha256` e `url` do `.aup`.
  - `downloads`: quantas vezes o app foi baixado, somando as versões (contagem do GitHub na hora de gerar o catálogo). Os apps vêm do mais baixado para o menos.
- `destaques`: os banners, na ordem: `app` (o id) e `imagem`. Vêm de `destaques/` (`ordem.json` e `<id>.png`, 216×36).
- `temas`: os papéis de parede, um tema por tela da Loja (até 16): `nome` por idioma e `papeis`, de 1 a 6, cada um com `id`, `nome`, `imagem` (miniatura de 68×38, feita pela ferramenta) e `arquivo` (`.raw`: só os pixels, 240×135, 64.800 bytes). Vêm de `papeis/papeis.json` e `papeis/<pasta>/<id>.png`.
- `destaques` e `temas` ficam sempre depois de `apps`. Os `.bin` deles têm: largura, altura, 0, 0 e, por pixel, RGB565 com o byte alto primeiro.

O catálogo tem no máximo 256 KB.
