"""Gera a lista de países, cidades e rádios do app Rádio Mundo (oficiais/radio_mundo/dados/).

  python ferramentas/radios.py baixar    o catálogo do Radio Browser e as cidades do Natural Earth
  python ferramentas/radios.py testar    liga em cada rádio e guarda as que o aparelho consegue tocar
  python ferramentas/radios.py gerar     escreve os arquivos do app

As rádios vêm do Radio Browser (radio-browser.info), um catálogo aberto e de domínio público. As cidades e
os nomes delas em português, inglês e espanhol vêm do Natural Earth, também de domínio público. Tudo o que é baixado fica em saida/radios/, fora do git.

O aparelho toca só MP3 (MPEG 1 ou 2, camada 3) por http://, até 192 kbps: o HTTPS custaria uns 45 KB de RAM a mais.
Uma rádio que o catálogo lista em https:// entra se também responder em http://.
"""

import concurrent.futures as cf
import json
import math
import re
import socket
import sys
import time
import unicodedata
import urllib.request
from collections import Counter
from pathlib import Path
from urllib.parse import urljoin, urlsplit

RAIZ = Path(__file__).resolve().parent.parent
CACHE = RAIZ / "saida" / "radios"
DESTINO = RAIZ / "oficiais" / "radio_mundo" / "dados"
AGENTE = "AuriumStore-radios/1.0"  # o mesmo tipo de pedido do aparelho, sem dados de ninguém

NE = "https://cdn.jsdelivr.net/gh/nvkelso/natural-earth-vector@master/geojson/"
FONTES = {
    "radios.json": "https://all.api.radio-browser.info/json/stations/search?codec=MP3&hidebroken=true"
                   "&has_geo_info=true&order=votes&reverse=true&limit=100000",
    "cidades.json": NE + "ne_10m_populated_places.geojson",
    "paises.json": NE + "ne_110m_admin_0_countries.geojson",
    "paises50.json": NE + "ne_50m_admin_0_countries.geojson",
    "estados.json": "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/"
                    "ne_10m_admin_1_states_provinces.geojson",  # 40 MB: o jsDelivr não serve
}

POR_CIDADE = 24       # rádios de cada cidade no app
CANDIDATAS = 26       # quantas testar por cidade
LONGE_KM = 70         # uma rádio mais longe que isso de qualquer cidade fica de fora
JUNTAS = 20           # tantas rádios no mesmo ponto, longe de uma cidade: é o meio do país ou do estado
MAX_KBPS = 192
COM_ESTADOS = 25      # um país com tantas cidades, e em média 2 por estado, ganha a lista de estados antes
MAX_URL, MAX_NOME = 150, 40  # bytes
IDIOMAS = ("pt", "en", "es")


def ler(nome):
    return json.loads((CACHE / nome).read_text(encoding="utf-8"))


def baixar():
    CACHE.mkdir(parents=True, exist_ok=True)
    for nome, url in FONTES.items():
        pedido = urllib.request.Request(url, headers={"User-Agent": AGENTE})
        with urllib.request.urlopen(pedido, timeout=300) as r:
            dados = r.read()
        json.loads(dados)
        (CACHE / nome).write_bytes(dados)
        print(nome, len(dados) // 1024, "KB")


# ------------------------------------------------------------------ textos


SOLTAS = {"ß": "ß", "ı": "i", "ł": "l", "Ł": "L", "đ": "d", "Đ": "D", "œ": "oe", "Œ": "OE", "ə": "e", "’": "'", "‘": "'",
          "“": '"', "”": '"', "–": "-", "—": "-", "ʻ": "'", "ʼ": "'", "Ħ": "H", "ħ": "h"}


def latin1(s):
    """Só os caracteres que a fonte do aparelho tem (ASCII e Latin-1). Vazio se o texto é de outro alfabeto."""
    saida, perdidas = [], 0
    for ch in unicodedata.normalize("NFC", s):
        ch = SOLTAS.get(ch, ch)
        if len(ch) > 1 or 32 <= ord(ch) < 127 or 0xA1 <= ord(ch) <= 0xFF:
            saida.append(ch)
            continue
        base = unicodedata.normalize("NFD", ch)[0]
        if 32 <= ord(base) < 127:
            saida.append(base)
        elif ch.isalpha():
            perdidas += 1
    texto = re.sub(r"\s+", " ", "".join(saida)).strip()
    return "" if perdidas > len(texto) / 4 else texto


def cortar(s, limite):
    b = s.encode("utf-8")
    return s if len(b) <= limite else b[:limite].decode("utf-8", "ignore").rstrip()


def nome_radio(s):
    s = latin1(s.replace("\t", " ").replace("\n", " "))
    s = re.sub(r"\s*[\(\[\|]?\s*(MP3|AAC\+?|\d{2,3}\s?k(bps|bit/s|b)?)\s*[\)\]\|]?\s*$", "", s, flags=re.I)
    s = s.strip(" -_|.*#,;:/")
    if s.isupper() and len(s) > 14:  # "RADIO GAUCHA DE PORTO ALEGRE" grita na tela
        s = " ".join(p if len(p) <= 3 or any(c.isdigit() for c in p) else p.capitalize() for p in s.split())
    return cortar(s, MAX_NOME) if len(s) >= 2 and "http" not in s.lower() else ""


# ----------------------------------------------------------------- cidades


def distancia(a, b, c, d):
    a, b, c, d = map(math.radians, (a, b, c, d))
    h = math.sin((c - a) / 2) ** 2 + math.cos(a) * math.cos(c) * math.sin((d - b) / 2) ** 2
    return 12742 * math.asin(min(1, math.sqrt(h)))


# O Natural Earth usa o português de Portugal; o app, o do Brasil.
BRASIL = {
    "Amesterdão": "Amsterdã", "Roterdão": "Roterdã", "Moscovo": "Moscou", "Madrid": "Madri", "Estugarda": "Stuttgart",
    "Nuremberga": "Nuremberg", "Banguecoque": "Bangcoc", "Bona": "Bonn", "Augsburgo": "Augsburg", "Magdeburgo": "Magdeburg",
    "Duisburgo": "Duisburg", "Oldemburgo": "Oldenburg", "Wurtzburgo": "Würzburg", "Coburgo": "Coburg", "Hanover": "Hannover",
    "Ratisbona": "Regensburg", "Brunsvique": "Braunschweig", "Coblença": "Koblenz", "Midelburgo": "Middelburg",
    "Groninga": "Groningen", "Nova Iorque": "Nova York", "Nova Orleães": "Nova Orleans", "Orleães": "Orléans", "Cónia": "Konya",
    "Lausana": "Lausanne", "Bienna": "Biel", "Coira": "Chur", "Soleura": "Solothurn", "São Galo": "St. Gallen",
    "Perpinhã": "Perpignan", "Joanesburgo": "Joanesburgo", "Teerão": "Teerã", "Islamabade": "Islamabad", "Helsínquia": "Helsinque",
    "Copenhaga": "Copenhague", "Bucareste": "Bucareste", "Telavive": "Tel Aviv", "Lódz": "Lodz", "Córdova": "Córdoba",
    "Praga": "Praga", "Nairóbi": "Nairóbi", "Singapura": "Singapura", "Adis Abeba": "Adis Abeba", "Riade": "Riad", "Carachi": "Karachi",
    "Nova Jérsia": "Nova Jersey", "Quebeque": "Quebec", "Iucatão": "Iucatã", "Cidade do México": "Cidade do México",
    "Bombaim": "Mumbai", "Deli": "Délhi", "Nova Deli": "Nova Délhi", "Calcutá": "Calcutá", "Bagdade": "Bagdá", "Doa": "Doha",
    "Chéquia": "Tchéquia", "Iémen": "Iêmen", "Quénia": "Quênia", "Maurícia": "Maurício", "Madagáscar": "Madagascar",
    "Bielorrússia": "Belarus", "República da Irlanda": "Irlanda", "República Turca do Chipre do Norte": "Chipre do Norte",
    "Seychelles": "Seicheles", "Ilhas Feroe": "Ilhas Faroé", "Benim": "Benin", "Vietname": "Vietnã", "Irão": "Irã", "Lesoto": "Lesoto",
    "República Checa": "Tchéquia", "Palestina": "Palestina", "Papua-Nova Guiné": "Papua-Nova Guiné", "Groenlândia": "Groenlândia",
}


def brasileiro(s):
    if s in BRASIL:
        return BRASIL[s]
    s = re.sub(r"ó(?=ni[ao]|nac)", "ô", s)  # Polónia, Letónia, Mónaco
    return re.sub(r"é(?=ni[ao])", "ê", s).replace("Génova", "Gênova")  # Roménia


def carregar_cidades():
    paises = {}
    for arq in ("paises.json", "paises50.json"):
        for f in ler(arq)["features"]:
            p = f["properties"]
            paises[p["ADM0_A3"]] = {i: latin1(p.get(f"NAME_{i.upper()}") or p["NAME"]) for i in IDIOMAS}
    cidades = []
    for f in ler("cidades.json")["features"]:
        p = f["properties"]
        nomes = {i: latin1(p.get(f"NAME_{i.upper()}") or "") or latin1(p["NAME"]) or p["NAMEASCII"] for i in IDIOMAS}
        # O Natural Earth às vezes traz "Washington, D.C." ou "Cidade de X (Y)" num idioma só.
        nomes = {i: re.sub(r"\s*\(.*\)$", "", n) for i, n in nomes.items()}
        pais = paises.get(p["ADM0_A3"], {i: latin1(p["ADM0NAME"]) for i in IDIOMAS})
        nomes["pt"], pais = brasileiro(nomes["pt"]), {**pais, "pt": brasileiro(pais["pt"])}
        cidades.append({"estado": latin1(p["ADM1NAME"] or ""), "lat": p["LATITUDE"], "lon": p["LONGITUDE"], "pop": max(p["POP_MAX"], 1000),
                        "nome": nomes, "pais": pais, "iso": p["ISO_A2"]})
    return cidades


# Nomes que faltam ou estão errados no Natural Earth: português, inglês, espanhol.
ESTADOS = {
    ("BR", "maranh"): ("Maranhão",) * 3, ("BR", "distrito federal"): ("Distrito Federal",) * 3,
    ("MX", "distrito federal"): ("Cidade do México", "Mexico City", "Ciudad de México"), ("AR", "la rioja"): ("La Rioja",) * 3,
    ("AR", "neuqutn"): ("Neuquén",) * 3,
    ("AR", "ciudad de buenos aires"): ("Buenos Aires",) * 3,
    ("ES", "andalucia"): ("Andaluzia", "Andalusia", "Andalucía"), ("ES", "aragon"): ("Aragão", "Aragon", "Aragón"),
    ("ES", "castilla y leon"): ("Castela e Leão", "Castile and León", "Castilla y León"),
    ("ES", "castilla-la mancha"): ("Castela-Mancha", "Castilla-La Mancha", "Castilla-La Mancha"),
    ("ES", "cataluna"): ("Catalunha", "Catalonia", "Cataluña"), ("ES", "galicia"): ("Galícia", "Galicia", "Galicia"),
    ("ES", "pais vasco"): ("País Basco", "Basque Country", "País Vasco"),
    ("ES", "comunidad valenciana"): ("Comunidade Valenciana", "Valencian Community", "Comunidad Valenciana"),
    ("ES", "islas canarias"): ("Ilhas Canárias", "Canary Islands", "Islas Canarias"),
    ("ES", "canary is."): ("Ilhas Canárias", "Canary Islands", "Islas Canarias"),
}


def carregar_estados():
    """(país, nome sem acento) -> os nomes nos três idiomas."""
    estados, varios = {}, set()
    for f in ler("estados.json")["features"]:
        p = {k.lower(): v for k, v in f["properties"].items()}
        nomes = {i: latin1(re.sub(r"^Estado de ", "", p.get(f"name_{i}") or p["name"] or "").removeprefix("de ")) for i in IDIOMAS}
        nomes["pt"] = brasileiro(nomes["pt"])
        for n in "|".join(p.get(c) or "" for c in ("name", "name_en", "woe_name", "name_alt")).split("|"):
            k = p["iso_a2"], sem_acento(n)
            if n and all(nomes.values()):
                if estados.setdefault(k, nomes) != nomes:
                    varios.add(k)  # uma região com várias províncias (Andaluzia): o nome não é de nenhuma delas
    for k in varios:
        if sem_acento(estados[k]["en"]) != k[1]:
            del estados[k]
    for k, (pt, en, es) in ESTADOS.items():
        estados[k] = {"pt": pt, "en": en, "es": es}
    return estados


OUTRAS = {"pt": "Outras rádios", "en": "Other stations", "es": "Otras radios"}


def agrupar():
    """[(cidade, [rádios por votos])], cada rádio na cidade mais perto, com um peso para as maiores."""
    cidades = carregar_cidades()
    grade = {}
    for i, c in enumerate(cidades):
        grade.setdefault((int(c["lat"] // 2), int(c["lon"] // 2)), []).append(i)
    por_pais = {}
    for i, c in enumerate(cidades):
        for n in {sem_acento(x) for x in c["nome"].values()}:
            if len(n) >= 4:
                por_pais.setdefault(c["iso"], []).append((re.compile(rf"\b{re.escape(n)}\b"), i))
    todas = ler("radios.json")
    juntas = Counter((r["geo_lat"], r["geo_long"]) for r in todas)
    meio = {k for k, n in juntas.items() if n >= JUNTAS and k[0] is not None
            and min((distancia(*k, c["lat"], c["lon"]) for c in cidades if c["pop"] > 50000), default=0) > 8}

    # As que não dizem a cidade ficam juntas, no fim do país delas.
    pais_de = {}
    for c in cidades[:]:
        if c["iso"] not in pais_de and c["iso"] != "-99":
            pais_de[c["iso"]] = len(cidades)
            cidades.append({**c, "nome": OUTRAS, "pop": 0, "outras": True})

    grupos = {}
    for r in todas:
        lat, lon = r["geo_lat"], r["geo_long"]
        if (lat, lon) in meio:  # sem lugar de verdade, a não ser que o nome diga a cidade ("NRK P1 Oslo")
            nome = sem_acento(r["name"])
            achadas = [i for e, i in por_pais.get(r["countrycode"], ()) if e.search(nome)]
            onde = max(achadas, key=lambda i: cidades[i]["pop"]) if achadas else pais_de.get(r["countrycode"])
            if onde is not None:
                grupos.setdefault(onde, []).append(r)
            continue
        if lat is None or lon is None or (abs(lat) < 0.01 and abs(lon) < 0.01) or abs(lat) > 85:
            continue
        melhor, nota = None, 1e9
        for a in range(-1, 2):
            for b in range(-1, 2):
                for i in grade.get((int(lat // 2) + a, int(lon // 2) + b), ()):
                    c = cidades[i]
                    d = distancia(lat, lon, c["lat"], c["lon"])
                    n = (d + 4) / c["pop"] ** 0.22
                    if d <= LONGE_KM and n < nota:
                        melhor, nota = i, n
        if melhor is not None:
            grupos.setdefault(melhor, []).append(r)
    return [(cidades[i], sorted(rs, key=lambda r: -r["votes"])) for i, rs in grupos.items()]


# ------------------------------------------------------------------ teste


KBPS = {1: [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0],
        2: [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0]}
HZ = {3: [44100, 48000, 32000, 0], 2: [22050, 24000, 16000, 0], 0: [11025, 12000, 8000, 0]}


def quadro(b, i):
    """(tamanho, kbps, hz) do quadro MP3 que começa em b[i], ou None."""
    if i + 4 > len(b) or b[i] != 0xFF or b[i + 1] & 0xE0 != 0xE0:
        return None
    versao, camada = (b[i + 1] >> 3) & 3, (b[i + 1] >> 1) & 3
    if versao == 1 or camada != 1:
        return None
    kbps = KBPS[1 if versao == 3 else 2][b[i + 2] >> 4]
    hz = HZ[versao][(b[i + 2] >> 2) & 3]
    if not kbps or not hz:
        return None
    return (144 if versao == 3 else 72) * kbps * 1000 // hz + ((b[i + 2] >> 1) & 1), kbps, hz


def achar_mp3(b):
    for i in range(len(b) - 4):
        q = quadro(b, i)
        k, n = i, 0
        while q and n < 5:
            k, n, ultimo = k + q[0], n + 1, q
            q = quadro(b, k)
        if n >= 5:
            return ultimo[1], ultimo[2]
    return None


def ligar(url):
    """Como o aparelho: http:// só, HTTP/1.0, até 4 redirecionamentos. (url final, kbps, hz, tem título) ou o motivo."""
    for _ in range(5):
        p = urlsplit(url)
        if p.scheme != "http" or not p.hostname or p.username:
            return "https"
        ip = socket.getaddrinfo(p.hostname, p.port or 80, socket.AF_INET, socket.SOCK_STREAM)[0][4]
        with socket.create_connection(ip, timeout=7) as s:
            s.settimeout(7)
            caminho = (p.path or "/") + ("?" + p.query if p.query else "")
            s.sendall(f"GET {caminho} HTTP/1.0\r\nHost: {p.netloc}\r\nUser-Agent: AuriumOS\r\nIcy-MetaData: 1\r\n"
                      "Accept: */*\r\nConnection: close\r\n\r\n".encode("ascii"))
            b, fim = b"", time.time() + 12
            while b"\r\n\r\n" not in b and len(b) < 16384 and time.time() < fim:
                x = s.recv(4096)
                if not x:
                    break
                b += x
            cab, _, corpo = b.partition(b"\r\n\r\n")
            linhas = cab.decode("latin-1").split("\r\n")
            codigo = (linhas[0].split() + ["", ""])[1]
            campos = {k.strip().lower(): v.strip() for k, _, v in (li.partition(":") for li in linhas[1:])}
            if max(map(len, linhas)) > 500 or len(linhas) > 48:
                return "cabecalho grande"
            if codigo in ("301", "302", "303", "307", "308"):
                url = urljoin(url, campos.get("location", ""))
                continue
            if codigo != "200":
                return "codigo " + codigo[:3]
            if campos.get("transfer-encoding", "").lower() == "chunked":
                return "chunked"
            while len(corpo) < 14000 and time.time() < fim:
                x = s.recv(4096)
                if not x:
                    break
                corpo += x
            achou = achar_mp3(corpo)
            if not achou:
                return "nao e mp3"
            return url, achou[0], achou[1], bool(campos.get("icy-metaint"))
    return "muitos redirecionamentos"


def testar_uma(r):
    motivo = "?"
    vistos = []
    for u in (r["url_resolved"], r["url"]):
        u = re.sub(r"^https:", "http:", (u or "").strip())
        if not u.startswith("http://") or u in vistos or not u.isascii() or re.search(r"\s", u):
            continue
        vistos.append(u)
        try:
            x = ligar(u)
        except (OSError, ValueError, UnicodeError) as e:
            x = type(e).__name__
        if isinstance(x, tuple):
            # O endereço do catálogo, não o final: o de um redirecionamento costuma valer só por um tempo.
            return {"url": u, "kbps": x[1], "hz": x[2], "titulo": x[3]}
        motivo = x
    return {"erro": motivo}


def testar():
    feito = ler("testes.json") if (CACHE / "testes.json").exists() else {}
    fila = [r for _, rs in agrupar() for r in rs[:CANDIDATAS] if r["stationuuid"] not in feito]
    print(len(fila), "para testar")
    with cf.ThreadPoolExecutor(120) as ex:
        tarefas = {ex.submit(testar_uma, r): r for r in fila}
        for n, t in enumerate(cf.as_completed(tarefas), 1):
            feito[tarefas[t]["stationuuid"]] = t.result()
            if n % 500 == 0 or n == len(fila):
                (CACHE / "testes.json").write_text(json.dumps(feito), encoding="utf-8")
                print(n, "testadas,", sum("url" in x for x in feito.values()), "tocam", flush=True)


# ------------------------------------------------------------------- saída


def sem_acento(s):
    return "".join(c for c in unicodedata.normalize("NFD", s) if not unicodedata.combining(c)).lower()


def gerar():
    testes = ler("testes.json")
    lista = []
    for cidade, rs in agrupar():
        boas, nomes = [], set()
        for r in rs:
            t = testes.get(r["stationuuid"], {})
            nome = nome_radio(r["name"])
            if "url" not in t or t["kbps"] > MAX_KBPS or len(t["url"]) > MAX_URL or not nome:
                continue
            chaves = {re.sub(r"[^a-z0-9]", "", sem_acento(nome)), t["url"]}
            if chaves & nomes:
                continue
            nomes |= chaves
            boas.append((nome, t["url"][len("http://"):]))
            if len(boas) == POR_CIDADE:
                break
        if boas:
            lista.append((cidade, boas))
    # radios.txt: um bloco por cidade, "nome\tendereço" (sem o http://). cidades_<idioma>.txt: um bloco por país
    # ou estado, "nome\trádios\tinício\ttamanho". paises_<idioma>.txt: "nome\tcidades\tinício\ttamanho\tcódigo".
    # Um país com estados tem "\tE" no fim, e o bloco dele fica em estados_<idioma>.txt: "nome\tcidades\tinício\t
    # tamanho". Lá, "\tR" no fim é uma linha que leva direto às rádios ("Outras rádios").
    # O início e o tamanho são os do bloco no arquivo seguinte: o app só lê o que está na tela.
    for velho in DESTINO.glob("*"):
        velho.unlink()
    DESTINO.mkdir(parents=True, exist_ok=True)
    radios, blocos = bytearray(), {}
    for c, boas in lista:
        b = "".join(f"{n}\t{u}\n" for n, u in boas).encode("utf-8")
        blocos.setdefault(c["pais"]["en"], []).append((c, len(boas), len(radios), len(b)))
        radios += b
    (DESTINO / "radios.txt").write_bytes(radios)
    nomes_estados = carregar_estados()
    for i in IDIOMAS:
        cidades, estados, paises = bytearray(), bytearray(), []
        for cs in blocos.values():
            iguais = Counter(c["nome"][i] for c, *_ in cs)

            def nome(c):  # duas Springfield: a do Illinois e a do Missouri
                return c["nome"][i] + (f" ({c['estado']})" if iguais[c["nome"][i]] > 1 and c["estado"] else "")

            def bloco(cs):
                return "".join(f"{nome(c)}\t{n}\t{ini}\t{tam}\n" for c, n, ini, tam in
                               sorted(cs, key=lambda x: ("outras" in x[0], sem_acento(nome(x[0]))))).encode("utf-8")
            normais = [x for x in cs if "outras" not in x[0]]
            por_estado = {}
            for x in normais:
                c = x[0]
                e = nomes_estados.get((c["iso"], sem_acento(c["estado"])), {}).get(i) or c["estado"] or c["nome"][i]
                por_estado.setdefault(e, []).append(x)
            pais = [cs[0][0]["pais"][i], len(normais), len(cidades), 0, cs[0][0]["iso"]]
            if len(normais) >= COM_ESTADOS and len(normais) >= 2 * len(por_estado):
                b = bytearray()
                for e in sorted(por_estado, key=sem_acento):
                    d = bloco(por_estado[e])
                    b += f"{e}\t{len(por_estado[e])}\t{len(cidades)}\t{len(d)}\n".encode("utf-8")
                    cidades += d
                for c, n, ini, tam in cs:
                    if "outras" in c:
                        b += f"{nome(c)}\t{n}\t{ini}\t{tam}\tR\n".encode("utf-8")
                pais[2:4] = len(estados), len(b)
                paises.append((*pais, "E"))
                estados += b
            else:
                b = bloco(cs)
                pais[3] = len(b)
                paises.append(pais)
                cidades += b
        paises.sort(key=lambda p: sem_acento(p[0]))
        (DESTINO / f"cidades_{i}.txt").write_bytes(cidades)
        (DESTINO / f"estados_{i}.txt").write_bytes(estados)
        (DESTINO / f"paises_{i}.txt").write_bytes("".join("\t".join(map(str, p)) + "\n" for p in paises).encode("utf-8"))
    print(sum("outras" not in c for c, _ in lista), "cidades,", sum(len(b) for _, b in lista), "rádios,", len(blocos), "países")
    for p in sorted(DESTINO.iterdir()):
        print(f"  {p.name}: {p.stat().st_size} bytes")


if __name__ == "__main__":
    comandos = {"baixar": baixar, "testar": testar, "gerar": gerar}
    if len(sys.argv) != 2 or sys.argv[1] not in comandos:
        sys.exit(__doc__)
    comandos[sys.argv[1]]()
