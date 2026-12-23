"""Ferramenta da Aurium Store: confere os apps, gera os pacotes .aup e o catálogo.

  python ferramentas/loja.py validar [pasta ...]            confere os apps (padrão: todos os oficiais)
  python ferramentas/loja.py empacotar <pasta> [--chave K]  gera um .aup (sem --chave, não assinado)
  python ferramentas/loja.py catalogo --chave K             gera e assina todos os pacotes e o catálogo
  python ferramentas/loja.py conferir <arquivo>             confere um .aup ou o catalogo.json

O resultado vai para saida/, que fica fora do git. O formato está em docs/FORMATO.md.
A chave privada nunca entra neste repositório.
"""

import argparse
import getpass
import hashlib
import io
import json
import re
import struct
import sys
import urllib.request
import zipfile
from datetime import datetime, timezone
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
SAIDA = RAIZ / "saida"
PUBLICADO = RAIZ / "catalogo" / "catalogo.json"
MIDIA = "https://raw.githubusercontent.com/roothubsoftwares/AuriumStore/main/catalogo/midia"
RELEASES = "https://api.github.com/repos/roothubsoftwares/AuriumStore/releases?per_page=100&page="
DOWNLOADS = "https://github.com/roothubsoftwares/AuriumStore/releases/download"

FORMATO = 1
PERMISSOES = {"net", "sd", "docs", "audio", "mic", "bt", "ir"}
IDIOMAS = ("pt", "en", "es")
CATEGORIAS = ("jogos", "ferramentas", "produtividade", "educacao", "midia", "comunicacao")
APARELHOS = ("cardputer", "cardputer_adv")
VITRINE = "loja/"  # textos e prints da página do app: vão para o catálogo, não para o pacote
MAX_SOBRE, MAX_PRINTS, MAX_CATALOGO = 600, 4, 256 * 1024
ICONES = (36, 20, 10)  # área de trabalho, listas e barra superior
BANNER, MINIATURA = (216, 36), (68, 38)  # a propaganda e os papéis de parede na Loja
MAX_BANNERS, MAX_TEMAS, PAPEIS_TEMA = 6, 16, 6
MAX_ID, MAX_NOME, MAX_VERSAO = 23, 27, 15  # bytes que cabem nos campos do firmware
MAX_DESCRICAO = 120
MAX_MEMORIA_KB = 120
MAX_ARQUIVOS, MAX_CAMINHO, MAX_ARQUIVO = 200, 64, 4 * 1024 * 1024
MAX_MANIFESTO_SIG = 480
TEXTOS = {".lua", ".txt", ".json"}
CONTROLE = ("SIGNATURE", "ARQUIVOS")
RE_VERSAO = re.compile(r"\d{1,4}\.\d{1,4}\.\d{1,4}")
RE_CAMINHO = re.compile(r"[A-Za-z0-9_-][A-Za-z0-9_.-]*(/[A-Za-z0-9_-][A-Za-z0-9_.-]*)*")


class Erro(Exception):
    pass


def sha256(dados):
    return hashlib.sha256(dados).hexdigest()


def ler_json(dados, onde):
    try:
        valor = json.loads(dados.decode("utf-8"))
    except ValueError as e:
        raise Erro(f"{onde}: JSON inválido ({e})")
    if not isinstance(valor, dict):
        raise Erro(f"{onde}: precisa ser um objeto JSON")
    return valor


# ---------------------------------------------------------------- validação


def ler_tudo(pasta):
    """Todos os arquivos da pasta: {caminho com barras: conteúdo}."""
    if not pasta.is_dir():
        raise Erro(f"{pasta}: a pasta não existe")
    arquivos = {}
    for p in sorted(pasta.rglob("*")):
        rel = p.relative_to(pasta).as_posix()
        if p.is_symlink() or p.is_junction():
            raise Erro(f"{rel}: links não são aceitos")
        if p.is_file():
            if p.stat().st_size > MAX_ARQUIVO:
                raise Erro(f"{rel}: maior que {MAX_ARQUIVO // 1024 // 1024} MB")
            dados = p.read_bytes()
            if p.suffix in TEXTOS:  # iguais no Windows e no git, para o pacote sair sempre igual
                dados = dados.replace(b"\r\n", b"\n")
            arquivos[rel] = dados
    return arquivos


def ler_pasta(pasta):
    """Os arquivos do app, sem a vitrine da loja."""
    arquivos = {n: d for n, d in ler_tudo(pasta).items() if not n.startswith(VITRINE)}
    if any(n.lower().startswith("icones/") for n in arquivos):
        raise Erro("a pasta icones/ é gerada pela ferramenta a partir do icon.png: apague a sua")
    return arquivos


def ler_vitrine(pasta, m):
    """A página do app na loja: ({idioma: sobre}, [prints em JPEG])."""
    v = {n[len(VITRINE):]: d for n, d in ler_tudo(pasta).items() if n.startswith(VITRINE)}
    sobre, prints = {}, []
    for i in m["idiomas"]:
        if f"{i}.txt" not in v:
            raise Erro(f"falta {VITRINE}{i}.txt, o texto da página do app")
        texto = v.pop(f"{i}.txt").decode("utf-8").strip()
        if not 0 < len(texto.encode("utf-8")) <= MAX_SOBRE or not texto.replace("\n", "").isprintable():
            raise Erro(f"{VITRINE}{i}.txt: de 1 a {MAX_SOBRE} bytes de texto")
        sobre[i] = texto
    while f"{len(prints) + 1}.png" in v:
        prints.append(gerar_print(v.pop(f"{len(prints) + 1}.png"), f"{VITRINE}{len(prints) + 1}.png"))
    if v:
        raise Erro(f"{VITRINE}: não sei usar {', '.join(sorted(v))} (os prints são 1.png, 2.png...)")
    if not 1 <= len(prints) <= MAX_PRINTS:
        raise Erro(f"{VITRINE}: de 1 a {MAX_PRINTS} prints")
    return sobre, prints


# ----------------------------------------------------------------- imagens


def abrir_imagem(dados, tamanho, onde):
    from PIL import Image

    try:
        img = Image.open(io.BytesIO(dados), formats=["PNG"])
        if img.size != tamanho:
            raise Erro(f"{onde}: precisa ter {tamanho[0]}x{tamanho[1]}")
        return img.convert("RGBA")
    except (OSError, SyntaxError, ValueError) as e:
        raise Erro(f"{onde}: imagem inválida ({e})")


def gerar_print(dados, onde):
    """A foto da tela em JPEG sem subamostragem, que o aparelho desenha gastando pouca RAM."""
    saida = io.BytesIO()
    abrir_imagem(dados, (240, 135), onde).convert("RGB").save(saida, "JPEG", quality=92, subsampling=0)
    return saida.getvalue()


def gerar_icone(img, lado):
    """O formato do firmware (ui/icone_alfa.h): largura, altura, 0, 0 e, por pixel, RGB565 + alfa."""
    from PIL import Image

    img = img.convert("RGBa").resize((lado, lado), Image.LANCZOS).convert("RGBA")
    saida = bytearray([lado, lado, 0, 0])
    b = img.tobytes()
    for i in range(0, len(b), 4):
        v = ((b[i] >> 3) << 11) | ((b[i + 1] >> 2) << 5) | (b[i + 2] >> 3)
        saida += bytes([v >> 8, v & 0xFF, b[i + 3]])
    return bytes(saida)


def cru565(img):
    """Os pixels de uma imagem RGB em RGB565, com o byte alto primeiro (a ordem da tela)."""
    b, saida = img.tobytes(), bytearray()
    for i in range(0, len(b), 3):
        v = ((b[i] >> 3) << 11) | ((b[i + 1] >> 2) << 5) | (b[i + 2] >> 3)
        saida += bytes([v >> 8, v & 0xFF])
    return bytes(saida)


def gerar_cru(dados, tamanho, onde):
    """Imagem sem transparência: largura, altura, 0, 0 e os pixels em RGB565."""
    return bytes([*tamanho, 0, 0]) + cru565(abrir_imagem(dados, tamanho, onde).convert("RGB"))


def com_icones(arquivos):
    img = abrir_imagem(arquivos["icon.png"], (144, 144), "icon.png")
    return {**arquivos, **{f"icones/{t}.bin": gerar_icone(img, t) for t in ICONES}}


def validar(arquivos):
    """Confere o conteúdo de um app e devolve o manifesto. Junta todos os problemas num só erro."""
    erros = []

    def exigir(ok, msg):
        if not ok:
            erros.append(msg)

    for obrigatorio in ("manifest.json", "main.lua", "icon.png"):
        exigir(obrigatorio in arquivos, f"falta {obrigatorio}")
    if erros:
        raise Erro("; ".join(erros))

    exigir(len(arquivos) <= MAX_ARQUIVOS, f"mais de {MAX_ARQUIVOS} arquivos")
    vistos = set()
    for nome in arquivos:
        exigir(RE_CAMINHO.fullmatch(nome) and len(nome) <= MAX_CAMINHO, f"nome de arquivo inválido: {nome}")
        exigir(nome not in CONTROLE, f"{nome} é um nome reservado")
        exigir(nome.lower() not in vistos, f"nome repetido, só muda a maiúscula: {nome}")  # FAT32
        vistos.add(nome.lower())

    m = ler_json(arquivos["manifest.json"], "manifest.json")

    def texto(v, limite):
        return isinstance(v, str) and 0 < len(v.encode("utf-8")) <= limite and v.isprintable()

    ident = m.get("id")
    exigir(isinstance(ident, str) and re.fullmatch(rf"[a-z0-9_]{{1,{MAX_ID}}}", ident),
           f"id: só a-z, 0-9 e _, até {MAX_ID} caracteres")
    for campo in ("versao", "aurium_min"):
        v = m.get(campo)
        exigir(isinstance(v, str) and RE_VERSAO.fullmatch(v) and len(v) <= MAX_VERSAO, f"{campo}: use 1.2.3")
    exigir(texto(m.get("autor"), 40), "autor: de 1 a 40 bytes")
    for campo, limite in (("nome", MAX_NOME), ("descricao", MAX_DESCRICAO)):
        v = m.get(campo)
        if not isinstance(v, dict) or "en" not in v:
            erros.append(f"{campo}: precisa ter ao menos o inglês (en)")
            continue
        for idioma, t in v.items():
            exigir(idioma in IDIOMAS, f"{campo}: idioma desconhecido {idioma}")
            exigir(texto(t, limite), f"{campo}.{idioma}: de 1 a {limite} bytes")

    permissoes = m.get("permissoes")
    if isinstance(permissoes, list) and all(isinstance(p, str) for p in permissoes):
        estranhas = sorted(set(permissoes) - PERMISSOES)
        exigir(not estranhas, f"permissões desconhecidas: {', '.join(estranhas)}")
        exigir(len(set(permissoes)) == len(permissoes), "permissões repetidas")
    else:
        erros.append("permissoes: precisa ser uma lista de textos (pode ser vazia)")

    mem = m.get("memoria_kb")
    exigir(type(mem) is int and 0 < mem <= MAX_MEMORIA_KB, f"memoria_kb: de 1 a {MAX_MEMORIA_KB}")
    exigir(isinstance(m.get("cor"), str) and re.fullmatch(r"#[0-9A-Fa-f]{6}", m["cor"]), "cor: use #RRGGBB")

    exigir(m.get("categoria") in CATEGORIAS, f"categoria: uma destas: {', '.join(CATEGORIAS)}")
    ap = m.get("aparelhos")
    exigir(isinstance(ap, list) and ap and all(a in APARELHOS for a in ap) and len(set(ap)) == len(ap),
           f"aparelhos: lista com {' ou '.join(APARELHOS)}")

    idiomas = m.get("idiomas")
    if isinstance(idiomas, list) and "en" in idiomas and all(i in IDIOMAS for i in idiomas):
        for i in idiomas:
            exigir(f"lang/{i}.json" in arquivos, f"falta lang/{i}.json")
    else:
        erros.append("idiomas: lista com pt, en ou es, e o inglês é obrigatório")

    for nome, dados in arquivos.items():
        if nome.endswith(".json"):
            try:
                ler_json(dados, nome)
            except Erro as e:
                erros.append(str(e))
        elif nome.endswith((".lua", ".txt")):
            exigir(not dados.startswith(b"\x1bLua"), f"{nome}: bytecode não é aceito, só código-fonte")
            try:
                dados.decode("utf-8")
            except UnicodeDecodeError:
                erros.append(f"{nome}: precisa estar em UTF-8")

    png = arquivos["icon.png"]
    exigir(png[:8] == b"\x89PNG\r\n\x1a\n" and len(png) > 24 and struct.unpack(">II", png[16:24]) == (144, 144),
           "icon.png: precisa ser um PNG de 144x144")

    for nome, dados in arquivos.items():
        if nome.startswith("icones/"):
            lado = next((t for t in ICONES if nome == f"icones/{t}.bin"), None)
            exigir(lado and len(dados) == 4 + lado * lado * 3 and dados[:4] == bytes([lado, lado, 0, 0]),
                   f"{nome}: ícone fora do formato")

    if erros:
        raise Erro("; ".join(erros))
    return m


# --------------------------------------------------------------- assinatura


def carregar_chave(caminho):
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    from cryptography.hazmat.primitives.serialization import load_pem_private_key

    caminho = Path(caminho).resolve()
    if caminho.is_relative_to(RAIZ):
        raise Erro("a chave privada está dentro do repositório da loja: guarde fora dele")
    dados = caminho.read_bytes()
    try:
        chave = load_pem_private_key(dados, password=None)
    except TypeError:  # protegida por frase-senha
        try:
            chave = load_pem_private_key(dados, password=getpass.getpass("Frase-senha da chave: ").encode("utf-8"))
        except ValueError:
            raise Erro("frase-senha errada")
    if not isinstance(chave, Ed25519PrivateKey):
        raise Erro("a chave não é Ed25519")
    return chave


def assinar(chave, tipo, nome, versao, dados):
    """As duas linhas que o firmware confere (core/assinatura.h do Aurium OS)."""
    linha = json.dumps({"formato": FORMATO, "tipo": tipo, "nome": nome, "versao": versao,
                        "tamanho": len(dados), "sha256": sha256(dados)}, separators=(",", ":")).encode("ascii")
    if len(linha) > MAX_MANIFESTO_SIG:
        raise Erro("manifesto da assinatura grande demais")
    return linha + b"\n" + chave.sign(linha).hex().encode("ascii") + b"\n"


def conferir_assinatura(sig, dados, tipo):
    """Devolve (chave pública usada, manifesto da assinatura)."""
    from cryptography.exceptions import InvalidSignature
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

    try:
        linha, hexa = sig.rstrip(b"\n").split(b"\n")
        assinatura = bytes.fromhex(hexa.decode("ascii"))
    except ValueError:
        raise Erro("assinatura em formato inválido")
    for chave in json.loads((RAIZ / "ferramentas" / "chaves_publicas.json").read_text(encoding="utf-8")):
        try:
            Ed25519PublicKey.from_public_bytes(bytes.fromhex(chave["hex"])).verify(assinatura, linha)
        except InvalidSignature:
            continue
        m = ler_json(linha, "assinatura")
        if m.get("formato") != FORMATO or m.get("tipo") != tipo:
            raise Erro(f"a assinatura é de outro tipo de arquivo ({m.get('tipo')})")
        if m.get("tamanho") != len(dados) or m.get("sha256") != sha256(dados):
            raise Erro("o conteúdo foi alterado depois de assinado")
        return chave, m
    raise Erro("ASSINATURA INVÁLIDA: não é de nenhuma chave conhecida")


# ------------------------------------------------------------------ pacotes


def montar(arquivos, manifesto, chave):
    """Os bytes do .aup. A mesma entrada gera sempre os mesmos bytes."""
    arquivos = com_icones(arquivos)
    lista = "".join(f"{sha256(d)} {len(d)} {n}\n" for n, d in sorted(arquivos.items())).encode("ascii")
    entradas = []
    if chave:
        entradas.append(("SIGNATURE", assinar(chave, "app", manifesto["id"], manifesto["versao"], lista)))
    entradas.append(("ARQUIVOS", lista))
    entradas.append(("manifest.json", arquivos["manifest.json"]))
    entradas += [(n, d) for n, d in sorted(arquivos.items()) if n != "manifest.json"]

    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_STORED) as z:
        for nome, dados in entradas:
            info = zipfile.ZipInfo(nome, (2026, 1, 1, 0, 0, 0))
            info.create_system = 3  # igual no Windows e no Linux
            info.external_attr = 0o100644 << 16
            z.writestr(info, dados)
    return buf.getvalue()


def abrir_pacote(dados):
    """Confere um .aup por inteiro. Devolve (manifesto, chave pública ou None se não assinado)."""
    try:
        with zipfile.ZipFile(io.BytesIO(dados)) as z:
            infos = z.infolist()
            nomes = [i.filename for i in infos]
            if len(infos) > MAX_ARQUIVOS + len(CONTROLE) or len(set(nomes)) != len(nomes):
                raise Erro("arquivos demais ou repetidos no pacote")
            if any(i.compress_type != zipfile.ZIP_STORED or i.file_size > MAX_ARQUIVO for i in infos):
                raise Erro("o pacote tem arquivo comprimido ou grande demais")
            conteudo = {i.filename: z.read(i) for i in infos}
    except zipfile.BadZipFile as e:
        raise Erro(f"pacote danificado ({e})")

    lista = conteudo.pop("ARQUIVOS", None)
    sig = conteudo.pop("SIGNATURE", None)
    if lista is None:
        raise Erro("falta a lista ARQUIVOS")
    chave, assinado = conferir_assinatura(sig, lista, "app") if sig is not None else (None, None)

    esperado = "".join(f"{sha256(d)} {len(d)} {n}\n" for n, d in sorted(conteudo.items()))
    if esperado.encode("utf-8") != lista:
        raise Erro("os arquivos não conferem com a lista ARQUIVOS")
    m = validar(conteudo)
    if assinado and (assinado["nome"], assinado["versao"]) != (m["id"], m["versao"]):
        raise Erro("a assinatura é de outro app ou de outra versão")
    return m, chave


def gravar_pacote(pasta, chave):
    arquivos = ler_pasta(pasta)
    m = validar(arquivos)
    dados = montar(arquivos, m, chave)
    abrir_pacote(dados)  # confere o que acabou de gerar, inclusive se a chave é conhecida
    sufixo = "" if chave else "-nao-assinado"
    destino = SAIDA / "pacotes" / f"{m['id']}-{m['versao']}{sufixo}.aup"
    destino.parent.mkdir(parents=True, exist_ok=True)
    destino.write_bytes(dados)
    print(f"{destino.relative_to(RAIZ)}  {len(dados)} bytes  {sha256(dados)}")
    return m, dados


# ----------------------------------------------------------------- comandos


def apps_oficiais():
    pastas = sorted(p for p in (RAIZ / "oficiais").iterdir() if p.is_dir())
    for p in pastas:
        if p.name != validar(ler_pasta(p))["id"]:
            raise Erro(f"oficiais/{p.name}: a pasta precisa ter o mesmo nome do id")
    return pastas


def cmd_validar(a):
    for pasta in [Path(p) for p in a.pastas] or apps_oficiais():
        m = validar(ler_pasta(pasta))
        ler_vitrine(pasta, m)
        print(f"ok: {m['id']} {m['versao']}")


def cmd_empacotar(a):
    gravar_pacote(Path(a.pasta), carregar_chave(a.chave) if a.chave else None)


def versao_tupla(v):
    return tuple(int(n) for n in v.split("."))


def contar_downloads(anterior):
    """{id: downloads de todas as versões}, do GitHub. Sem internet, valem os do catálogo publicado."""
    try:
        conta = {}
        for pagina in range(1, 100):
            with urllib.request.urlopen(RELEASES + str(pagina), timeout=20) as r:
                lista = json.load(r)
            for release in lista:
                for arq in release["assets"]:
                    if arq["name"].endswith(".aup"):
                        ident = arq["name"].rsplit("-", 1)[0]
                        conta[ident] = conta.get(ident, 0) + arq["download_count"]
            if len(lista) < 100:
                return conta
    except (OSError, ValueError, KeyError) as e:
        print(f"aviso: não consegui contar os downloads ({e}); fica a contagem anterior")
    return {x["id"]: x.get("downloads", 0) for x in anterior["apps"]}


def ler_destaques(ids, guardar):
    """Os banners da Loja: destaques/ordem.json diz quais apps, e <id>.png é a imagem."""
    pasta = RAIZ / "destaques"
    ordem = ler_json((pasta / "ordem.json").read_bytes(), "destaques/ordem.json").get("apps", [])
    if len(ordem) > MAX_BANNERS or not set(ordem) <= set(ids):
        raise Erro(f"destaques/ordem.json: até {MAX_BANNERS} apps, todos do catálogo")
    return [{"app": i, "imagem": guardar(gerar_cru((pasta / f"{i}.png").read_bytes(), BANNER, f"destaques/{i}.png"), "bin")}
            for i in ordem]


def ler_temas(guardar):
    """A aba Papéis de parede: um tema por tela, cada imagem com a miniatura e o arquivo inteiro."""
    pasta, vistos, saida = RAIZ / "papeis", set(), []
    for t in ler_json((pasta / "papeis.json").read_bytes(), "papeis/papeis.json").get("temas", []):
        papeis = []
        for p in t["papeis"]:
            if p["id"] in vistos or not re.fullmatch(r"[a-z0-9_]{1,23}", p["id"]):
                raise Erro(f"papeis/papeis.json: id repetido ou inválido: {p['id']}")
            vistos.add(p["id"])
            img = abrir_imagem((pasta / t["pasta"] / f"{p['id']}.png").read_bytes(), (240, 135), p["id"]).convert("RGB")
            mini = io.BytesIO()
            img.resize(MINIATURA, 1).save(mini, "PNG")  # 1 = LANCZOS
            papeis.append({"id": p["id"], "nome": p["nome"],
                           "imagem": guardar(gerar_cru(mini.getvalue(), MINIATURA, p["id"]), "bin"),
                           "arquivo": guardar(cru565(img), "raw")})
        if not 1 <= len(papeis) <= PAPEIS_TEMA:
            raise Erro(f"papeis/papeis.json: o tema {t['pasta']} precisa de 1 a {PAPEIS_TEMA} imagens")
        saida.append({"nome": t["nome"], "papeis": papeis})
    if len(saida) > MAX_TEMAS:
        raise Erro(f"papeis/papeis.json: até {MAX_TEMAS} temas")
    return saida


def cmd_catalogo(a):
    fichas = list((RAIZ / "terceiros").glob("*.json"))
    if fichas:
        raise Erro("ainda não sei montar apps de terceiros: " + ", ".join(f.name for f in fichas))
    anterior = ler_json(PUBLICADO.read_bytes(), "catálogo publicado") if PUBLICADO.exists() else {"serie": 0, "apps": []}
    antes = {x["id"]: x for x in anterior["apps"]}

    chave = carregar_chave(a.chave)
    agora = datetime.now(timezone.utc)
    apps, midia = [], {}
    downloads = contar_downloads(anterior)

    def guardar(dados, extensao):  # o nome é o hash: um arquivo publicado nunca muda
        nome = f"{sha256(dados)}.{extensao}"
        midia[nome] = dados
        return nome

    for pasta in apps_oficiais():
        m, dados = gravar_pacote(pasta, chave)
        velho = antes.get(m["id"])
        if velho:
            if versao_tupla(m["versao"]) < versao_tupla(velho["versao"]):
                raise Erro(f"{m['id']}: a versão {m['versao']} é menor que a publicada ({velho['versao']})")
            if m["versao"] == velho["versao"] and sha256(dados) != velho["sha256"]:
                raise Erro(f"{m['id']}: o pacote mudou, mas a versão continua {m['versao']}. Aumente a versão")
        sobre, prints = ler_vitrine(pasta, m)
        data = velho["atualizado"] if velho and velho["versao"] == m["versao"] else agora.strftime("%Y-%m-%d")
        icone = com_icones(ler_pasta(pasta))[f"icones/{ICONES[0]}.bin"]
        apps.append({
            "id": m["id"], "nome": m["nome"], "descricao": m["descricao"], "sobre": sobre, "versao": m["versao"],
            "atualizado": data, "categoria": m["categoria"], "aparelhos": m["aparelhos"],
            "icone": guardar(icone, "bin"), "prints": [guardar(p, "jpg") for p in prints],
            "aurium_min": m["aurium_min"], "autor": m["autor"], "origem": "oficial",
            "permissoes": m["permissoes"], "memoria_kb": m["memoria_kb"], "cor": m["cor"],
            "tamanho": len(dados), "sha256": sha256(dados), "downloads": downloads.get(m["id"], 0),
            "url": f"{DOWNLOADS}/{m['id']}-{m['versao']}/{m['id']}-{m['versao']}.aup",
        })

    apps.sort(key=lambda x: (-x["downloads"], x["id"]))  # a Loja mostra nesta ordem
    destaques, temas = ler_destaques([x["id"] for x in apps], guardar), ler_temas(guardar)

    serie = anterior["serie"] + 1
    catalogo = {"formato": FORMATO, "serie": serie,
                "gerado": agora.strftime("%Y-%m-%dT%H:%M:%SZ"), "midia": MIDIA, "apps": apps,
                "destaques": destaques, "temas": temas}  # depois de apps: o firmware antigo para ali
    dados = json.dumps(catalogo, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    if len(dados) > MAX_CATALOGO:
        raise Erro(f"o catálogo passou de {MAX_CATALOGO // 1024} KB, o máximo que o aparelho aceita")
    sig = assinar(chave, "catalogo", "catalogo.json", str(serie), dados)
    destino = SAIDA / "catalogo"
    (destino / "midia").mkdir(parents=True, exist_ok=True)
    for nome, d in midia.items():
        (destino / "midia" / nome).write_bytes(d)
    (destino / "catalogo.json").write_bytes(dados)
    (destino / "catalogo.json.sig").write_bytes(sig)
    print(f"saida/catalogo/catalogo.json  série {serie}, {len(apps)} app(s), {len(dados)} bytes")


def cmd_conferir(a):
    arquivo = Path(a.arquivo)
    dados = arquivo.read_bytes()
    if arquivo.suffix == ".json":
        chave, m = conferir_assinatura(Path(a.arquivo + ".sig").read_bytes(), dados, "catalogo")
        if m["versao"] != str(ler_json(dados, arquivo.name).get("serie")):
            raise Erro("a série do catálogo não confere com a assinatura")
        nome = f"catálogo, série {m['versao']}"
    else:
        m, chave = abrir_pacote(dados)
        nome = f"{m['id']} {m['versao']}"
    print(f"ok: {nome}, " + (f"assinado com a chave \"{chave['nome']}\"" if chave else "NÃO ASSINADO"))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    s = p.add_subparsers(dest="cmd", required=True)
    c = s.add_parser("validar")
    c.add_argument("pastas", nargs="*")
    c.set_defaults(f=cmd_validar)
    c = s.add_parser("empacotar")
    c.add_argument("pasta")
    c.add_argument("--chave")
    c.set_defaults(f=cmd_empacotar)
    c = s.add_parser("catalogo")
    c.add_argument("--chave", required=True)
    c.set_defaults(f=cmd_catalogo)
    c = s.add_parser("conferir")
    c.add_argument("arquivo")
    c.set_defaults(f=cmd_conferir)
    a = p.parse_args()
    try:
        a.f(a)
    except (Erro, OSError) as e:
        sys.exit(f"erro: {e}")


if __name__ == "__main__":
    main()
