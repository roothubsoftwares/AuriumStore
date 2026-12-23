"""Testes da loja: python ferramentas/testes.py (usa uma chave descartável, criada na hora)."""

import io
import json
import shutil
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
        self.invalido("categoria", categoria="outros")
        self.invalido("aparelhos", aparelhos=[])
        self.invalido("aparelhos", aparelhos=["iphone"])
        self.invalido("idiomas", idiomas=["en", "fr"])

    def test_falta_lang(self):
        with self.assertRaisesRegex(loja.Erro, "falta lang/es.json"):
            loja.validar({n: d for n, d in self.arquivos.items() if n != "lang/es.json"})

    def test_icones(self):
        with zipfile.ZipFile(io.BytesIO(self.aup)) as z:
            for lado in loja.ICONES:
                self.assertEqual(z.getinfo(f"icones/{lado}.bin").file_size, 4 + lado * lado * 3)
            self.assertFalse([n for n in z.namelist() if n.startswith("loja/")])
        with self.assertRaisesRegex(loja.Erro, "fora do formato"):
            loja.validar({**self.arquivos, "icones/36.bin": b"x"})

    def test_vitrine(self):
        origem = Path(loja.__file__).resolve().parent.parent / "oficiais" / "dado"
        sobre, prints = loja.ler_vitrine(origem, self.m)
        self.assertEqual(set(sobre), {"pt", "en", "es"})
        self.assertTrue(prints and all(p[:2] == b"\xff\xd8" for p in prints))
        with tempfile.TemporaryDirectory() as t:
            copia = Path(t) / "dado"
            shutil.copytree(origem, copia)
            (copia / "loja" / "9.png").write_bytes(b"x")
            with self.assertRaisesRegex(loja.Erro, "não sei usar 9.png"):
                loja.ler_vitrine(copia, self.m)
            (copia / "loja" / "9.png").unlink()
            (copia / "loja" / "1.png").write_bytes((copia / "icon.png").read_bytes())
            with self.assertRaisesRegex(loja.Erro, "240x135"):
                loja.ler_vitrine(copia, self.m)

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
            shutil.copytree(origem, raiz / "oficiais" / "dado")
            for d in ("terceiros", "ferramentas", "catalogo"):
                (raiz / d).mkdir()
            for d in ("destaques", "papeis"):
                shutil.copytree(loja.RAIZ / d, raiz / d)
            (raiz / "destaques" / "ordem.json").write_text('{"apps": ["dado"]}')
            shutil.copy(raiz / "destaques" / "pipoca.png", raiz / "destaques" / "dado.png")
            (raiz / "ferramentas" / "chaves_publicas.json").write_text(json.dumps([{"nome": "t", "hex": PUBLICA}]))
            pem = Path(fora) / "t.pem"
            pem.write_bytes(CHAVE.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                                serialization.NoEncryption()))
            args = mock.Mock(chave=str(pem))
            publicado = raiz / "catalogo" / "catalogo.json"
            gerado = raiz / "saida" / "catalogo" / "catalogo.json"
            with mock.patch.multiple(loja, RAIZ=raiz, SAIDA=raiz / "saida", PUBLICADO=publicado), \
                    mock.patch("builtins.print"), mock.patch.object(loja, "contar_downloads", return_value={"dado": 7}):
                loja.cmd_catalogo(args)
                loja.cmd_conferir(mock.Mock(arquivo=str(gerado)))
                novo = json.loads(gerado.read_bytes())
                app = novo["apps"][0]
                self.assertEqual(app["downloads"], 7)
                for x, tamanho in ((novo["destaques"][0], loja.BANNER), (novo["temas"][0]["papeis"][0], loja.MINIATURA)):
                    d = (raiz / "saida" / "catalogo" / "midia" / x["imagem"]).read_bytes()
                    self.assertEqual((d[0], d[1], len(d)), (*tamanho, 4 + tamanho[0] * tamanho[1] * 2))
                arquivo = raiz / "saida" / "catalogo" / "midia" / novo["temas"][0]["papeis"][0]["arquivo"]
                self.assertEqual(arquivo.stat().st_size, 240 * 135 * 2)
                for nome in [app["icone"], *app["prints"]]:
                    d = (raiz / "saida" / "catalogo" / "midia" / nome).read_bytes()
                    self.assertEqual(nome.split(".")[0], loja.sha256(d))
                app["atualizado"] = "2020-01-01"  # a data só muda com a versão
                publicado.write_bytes(json.dumps({"serie": 1, "apps": [app]}).encode())
                loja.cmd_catalogo(args)  # nada mudou: aceita, com a série seguinte
                self.assertEqual(json.loads(gerado.read_bytes())["serie"], 2)
                self.assertEqual(json.loads(gerado.read_bytes())["apps"][0]["atualizado"], "2020-01-01")
                lua = raiz / "oficiais" / "dado" / "main.lua"
                lua.write_bytes(lua.read_bytes() + b"\n-- mudou\n")
                with self.assertRaisesRegex(loja.Erro, "Aumente a versão"):
                    loja.cmd_catalogo(args)
                gerado.write_bytes(gerado.read_bytes().replace(b"Aurium", b"Outros"))
                with self.assertRaisesRegex(loja.Erro, "alterado"):
                    loja.cmd_conferir(mock.Mock(arquivo=str(gerado)))


if __name__ == "__main__":
    unittest.main()
