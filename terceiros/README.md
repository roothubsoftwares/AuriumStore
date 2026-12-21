# Apps de terceiros

**Ainda não estão abertos:** a ferramenta por enquanto só monta os oficiais. O plano é este.

O código fica no repositório de quem fez o app. Para entrar na loja, o autor abre um pull request com uma ficha `terceiros/<id>.json`:

```json
{
  "id": "jogo_cobrinha",
  "autor": "João",
  "repositorio": "https://github.com/joao/jogo-cobrinha",
  "commit": "0123456789abcdef0123456789abcdef01234567",
  "versao": "1.0.0"
}
```

O mantenedor revisa o código naquele commit, gera o pacote a partir dele, assina e publica. Uma atualização é outro pull request, com o commit e a versão novos.

Regras previstas:

- código aberto, com uma licença que permita à loja distribuir o pacote;
- só as permissões que o app realmente usa;
- o mantenedor pode recusar ou retirar um app.
