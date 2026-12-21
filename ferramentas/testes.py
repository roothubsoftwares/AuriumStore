"""Testes da loja: python ferramentas/testes.py (usa uma chave descartável, criada na hora)."""

import io
import json
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

import loja

CHAVE = Ed25519PrivateKey.generate()
PUBLICA = CHAVE.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw).hex()


def reempacotar(dados, mudar):
    """Abre o .aup, deixa mudar() mexer nas entradas e fecha de novo."""
    with zipfile.ZipFile(io.BytesIO(dados)) as z:
        entradas = {n: z.read(n) for n in z.namelist()}
    mudar(entradas)
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        for nome, d in entradas.items():
            z.writestr(nome, d)
    return buf.getvalue()


class Testes(unittest.TestCase):
    def setUp(self):
        self.pasta = tempfile.TemporaryDirectory()
        self.addCleanup(self.pasta.cleanup)
        raiz = Path(self.pasta.name)
        (raiz / "ferramentas").mkdir()
        (raiz / "ferramentas" / "chaves_publicas.json").write_text(json.dumps([{"nome": "t", "hex": PUBLICA}]))
        self.arquivos = loja.ler_pasta(loja.RAIZ / "oficiais" / "dado")
        p = mock.patch.object(loja, "RAIZ", raiz)
        p.start()
        self.addCleanup(p.stop)
        self.m = loja.validar(self.arquivos)
        self.aup = loja.montar(self.arquivos, self.m, CHAVE)

    def recusa(self, dados, trecho):
        with self.assertRaisesRegex(loja.Erro, trecho):
            loja.abrir_pacote(dados)

    def invalido(self, trecho, **campos):
        m = {**self.m, **campos}
        with self.assertRaisesRegex(loja.Erro, trecho):
            loja.validar({**self.arquivos, "manifest.json": json.dumps(m).encode()})

    def test_pacote_certo_e_sempre_igual(self):
        m, chave = loja.abrir_pacote(self.aup)
        self.assertEqual((m["id"], chave["nome"]), ("dado", "t"))
        self.assertEqual(self.aup, loja.montar(self.arquivos, self.m, CHAVE))

    def test_nao_assinado(self):
        self.assertIsNone(loja.abrir_pacote(loja.montar(self.arquivos, self.m, None))[1])

    def test_arquivo_alterado(self):
        self.recusa(reempacotar(self.aup, lambda e: e.update({"main.lua": e["main.lua"] + b" "})), "não conferem")

    def test_arquivo_a_mais(self):
        self.recusa(reempacotar(self.aup, lambda e: e.update({"extra.lua": b"x=1"})), "não conferem")

    def test_arquivo_e_lista_alterados(self):
        def mudar(e):
            velho = f"{loja.sha256(e['main.lua'])} {len(e['main.lua'])} main.lua"
            e["main.lua"] += b" "
            novo = f"{loja.sha256(e['main.lua'])} {len(e['main.lua'])} main.lua"
            e["ARQUIVOS"] = e["ARQUIVOS"].replace(velho.encode(), novo.encode())
        self.recusa(reempacotar(self.aup, mudar), "alterado depois")

    def test_outra_chave(self):
        self.recusa(loja.montar(self.arquivos, self.m, Ed25519PrivateKey.generate()), "INVÁLIDA")

    def test_assinatura_de_outro_tipo(self):
        def mudar(e):
            e["SIGNATURE"] = loja.assinar(CHAVE, "sistema", "dado", "1.0.0", e["ARQUIVOS"])
        self.recusa(reempacotar(self.aup, mudar), "outro tipo")

    def test_pacote_cortado(self):
        self.recusa(self.aup[: len(self.aup) // 2], "danificado")

    def test_manifesto_invalido(self):
        self.invalido("id:", id="../dado")
        self.invalido("id:", id="d" * 24)
        self.invalido("versao", versao="1.0")
        self.invalido("nome", nome={"pt": "Dado"})
        self.invalido("permissões desconhecidas", permissoes=["root"])
        self.invalido("memoria_kb", memoria_kb=500)
        self.invalido("idiomas", idiomas=["en", "fr"])

    def test_falta_lang(self):
        with self.assertRaisesRegex(loja.Erro, "falta lang/es.json"):
            loja.validar({n: d for n, d in self.arquivos.items() if n != "lang/es.json"})

    def test_quebra_de_linha_do_windows(self):
        with tempfile.TemporaryDirectory() as t:
            (Path(t) / "main.lua").write_bytes(b"a=1\r\nb=2\r\n")
            self.assertEqual(loja.ler_pasta(Path(t))["main.lua"], b"a=1\nb=2\n")

    def test_arquivos_invalidos(self):
        for extra, trecho in (({"../fora.lua": b""}, "inválido"), ({"MAIN.lua": b""}, "repetido"),
                              ({"main.lua": b"\x1bLua"}, "bytecode"), ({"icon.png": b"x"}, "144x144")):
            with self.assertRaisesRegex(loja.Erro, trecho):
                loja.validar({**self.arquivos, **extra})


class TestesCatalogo(unittest.TestCase):
    """O catálogo de verdade, com o dado, numa cópia temporária da loja."""

    def test_versoes(self):
        origem = loja.RAIZ / "oficiais" / "dado"
        with tempfile.TemporaryDirectory() as t, tempfile.TemporaryDirectory() as fora:
            raiz = Path(t)
            for rel, d in loja.ler_pasta(origem).items():
                destino = raiz / "oficiais" / "dado" / rel
                destino.parent.mkdir(parents=True, exist_ok=True)
                destino.write_bytes(d)
            for d in ("terceiros", "ferramentas", "catalogo"):
                (raiz / d).mkdir()
            (raiz / "ferramentas" / "chaves_publicas.json").write_text(json.dumps([{"nome": "t", "hex": PUBLICA}]))
            pem = Path(fora) / "t.pem"
            pem.write_bytes(CHAVE.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                                serialization.NoEncryption()))
            args = mock.Mock(chave=str(pem))
            publicado = raiz / "catalogo" / "catalogo.json"
            gerado = raiz / "saida" / "catalogo" / "catalogo.json"
            with mock.patch.multiple(loja, RAIZ=raiz, SAIDA=raiz / "saida", PUBLICADO=publicado), \
                    mock.patch("builtins.print"):
                loja.cmd_catalogo(args)
                loja.cmd_conferir(mock.Mock(arquivo=str(gerado)))
                publicado.write_bytes(gerado.read_bytes())
                loja.cmd_catalogo(args)  # nada mudou: aceita, com a série seguinte
                self.assertEqual(json.loads(gerado.read_bytes())["serie"], 2)
                lua = raiz / "oficiais" / "dado" / "main.lua"
                lua.write_bytes(lua.read_bytes() + b"\n-- mudou\n")
                with self.assertRaisesRegex(loja.Erro, "Aumente a versão"):
                    loja.cmd_catalogo(args)
                gerado.write_bytes(gerado.read_bytes().replace(b"Aurium", b"Outros"))
                with self.assertRaisesRegex(loja.Erro, "alterado"):
                    loja.cmd_conferir(mock.Mock(arquivo=str(gerado)))


if __name__ == "__main__":
    unittest.main()
