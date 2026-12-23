# Aurium Store

A loja de apps do **Aurium OS**, o sistema para o M5Stack Cardputer. Aqui ficam o código dos apps oficiais, as fichas dos apps de terceiros e a ferramenta que gera os pacotes.

> **Em construção.** O Aurium OS ainda não tem versão pública. Por enquanto os pacotes são assinados com uma **chave de teste**.

## O que tem aqui

| Pasta | Conteúdo |
|---|---|
| `oficiais/` | código dos apps oficiais, uma pasta por app |
| `terceiros/` | uma ficha por app de terceiros, com o link do código e o commit exato |
| `destaques/` | os banners do alto da Loja (`<id>.png`, 216×36) e a ordem deles |
| `papeis/` | os papéis de parede, por tema (240×135), desenhados por código no projeto |
| `catalogo/` | o catálogo publicado e assinado, com os ícones e os prints, que o aparelho lê |
| `ferramentas/` | `loja.py`, que confere, empacota e assina, e os testes |
| `docs/` | [formato do pacote e do catálogo](docs/FORMATO.md) |

Os pacotes prontos (`.aup`) ficam nos [Releases](https://github.com/roothubsoftwares/AuriumStore/releases), não no git.

## Como usar

É preciso o Python 3.12 ou mais novo.

```powershell
pip install -r requirements.txt
python ferramentas/loja.py validar
python ferramentas/loja.py empacotar oficiais/dado
```

O `empacotar` sem chave gera um pacote **não assinado** em `saida/pacotes/`, para testar no próprio aparelho com o modo desenvolvedor ligado.

## Publicar uma versão (mantenedor)

1. Aumentar a `versao` no `manifest.json` do app. A ferramenta recusa um pacote que mudou sem mudar de versão.
2. Gerar e assinar tudo: `python ferramentas/loja.py catalogo --chave <chave.pem>`. A chave fica fora deste repositório.
3. Criar o release `<id>-<versao>` com o `.aup` de `saida/pacotes/`.
4. Só depois, copiar `saida/catalogo/` para `catalogo/` e fazer o push, para o catálogo nunca apontar para um arquivo que não existe.

## Apps de terceiros

Ainda não estão abertos. O plano está em [`terceiros/README.md`](terceiros/README.md).

## Licença

MIT, para a ferramenta e os apps oficiais. Ver [`LICENSE`](LICENSE).
