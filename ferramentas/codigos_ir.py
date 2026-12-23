"""Gera os códigos de infravermelho do app Controle remoto (oficiais/controle_remoto/codigos/).

  python ferramentas/codigos_ir.py <pasta do Flipper-IRDB> <pasta do SmartIR>

As duas bases são baixadas à parte e não entram neste repositório:
  Flipper-IRDB  https://github.com/Lucaslhm/Flipper-IRDB      CC0-1.0
  SmartIR       https://github.com/smartHomeHub/SmartIR       MIT
A pasta _Converted_ do Flipper-IRDB fica de fora: vem do irdb, que tem uma licença própria.

Para cada tipo de aparelho saem dois arquivos:
  <tipo>.txt  uma linha por marca: nome, posição e tamanho do bloco dela no .bin, com TAB. A
              primeira, "*", é a lista de quem não sabe a marca.
  <tipo>.bin  os controles, um atrás do outro, e o bloco de cada marca, um texto
              de duas linhas: os testes com o aparelho desligado e os com ele ligado, do código
              mais comum ao mais raro, com ";" entre eles. Cada teste é "pos,tam,pos,tam...": os
              controles que têm aquele código e se diferenciam no segundo teste.
O formato de um controle está em gravar_botoes() e gravar_ar(); quem lê é o main.lua.
"""
import base64
import collections
import json
import math
import re
import statistics
import struct
import sys
from pathlib import Path

SAIDA = Path(__file__).resolve().parent.parent / "oficiais" / "controle_remoto" / "codigos"
FIM = 40000          # o silêncio no fim de cada código, em us
NADA = 0xFFFF
MAX_BOTOES = 48
MAX_SIMBOLOS = 1000  # pares aceso/apagado: o firmware aceita 2048 durações
MAX_ENVIO = 700000   # us: o aparelho para enquanto envia
MAX_AR = 24000       # bytes de um ar-condicionado: o app o carrega inteiro (120 KB para tudo)

TIPOS = {
    "tv": ["TVs"], "ar": ["ACs"], "vent": ["Fans"], "dvd": ["DVD_Players", "Blu-Ray"], "proj": ["Projectors"],
    "box": ["Streaming_Devices", "Cable_Boxes", "DVB-T", "TV_Tuner"],
}
# O que testar com o aparelho ligado e, entre controles com o mesmo código, no segundo teste.
LIGADO = {"tv": ["vol+", "mute"], "ar": ["temp+", "temp-", "mode"], "vent": ["speed", "speed+", "osc"],
          "box": ["menu", "home", "ok"], "dvd": ["eject", "play", "menu"], "proj": ["menu", "source"]}
SEGUNDO = {"tv": "mute", "box": "ok", "dvd": "play", "proj": "up", "vent": "timer", "ar": "mode"}

# --- Nomes dos botões -------------------------------------------------------------------------
IGUAIS = {
    "power": "power pwr power_toggle on_off on/off onoff power_on/off power_on_off standby tv_power fan_power",
    "on": "on power_on poweron turn_on", "off": "off power_off poweroff turn_off",
    "vol+": "vol+ vol_up volup volume_up volume+ vol_+ volumeup", "vol-": "vol- vol_dn vol_down voldown volume_down volume- vol_- volumedown",
    "mute": "mute muting", "ch+": "ch+ ch_next ch_up chup channel_up channel+ nextchannel ch_+", "ch-": "ch- ch_prev ch_dn ch_down channel_down channel- previouschannel ch_-",
    "up": "up arrow_up cursor_up nav_up", "down": "down arrow_down cursor_down nav_down", "left": "left arrow_left cursor_left nav_left",
    "right": "right arrow_right cursor_right nav_right", "ok": "ok enter select center ok/enter", "back": "back return exit/back",
    "exit": "exit esc", "home": "home smart smart_hub smarthub", "menu": "menu setup settings tools", "source": "source input sources src tv/av input_source",
    "info": "info display osd", "guide": "guide epg", "play": "play", "pause": "pause", "play_pause": "play_pause play/pause playpause play_pa",
    "stop": "stop", "rewind": "rewind rew fast_ba fast_back rw", "forward": "forward fast_fo fast_forward ff fwd", "next": "next skip_fwd skip_next",
    "prev": "prev previous skip_back skip_prev", "eject": "eject open_close open/close open", "netflix": "netflix", "youtube": "youtube",
    "prime": "prime prime_video amazon", "subtitle": "subtitle sub cc subtitles", "blank": "blank av_mute avmute hide", "freeze": "freeze",
    "speed": "speed fan_speed", "speed+": "speed+ speed_up fan_up faster fan+", "speed-": "speed- speed_down fan_down slower fan-",
    "osc": "osc oscillate oscillation oscilate swing rotate rotation", "timer": "timer", "mode": "mode", "temp+": "temp+ temp_up tempup temperature_up",
    "temp-": "temp- temp_down temp_dn tempdown temperature_down", "light": "light led", "sleep": "sleep",
}
SINONIMO = {v: k for k, vs in IGUAIS.items() for v in vs.split()}
SINONIMO.update({str(n): str(n) for n in range(10)})
ORDEM = {k: i for i, k in enumerate(list(IGUAIS) + [str(n) for n in range(10)])}


def botao(nome):
    n = re.sub(r"[\s_]+", "_", nome.strip().lower())
    if n in SINONIMO:
        return SINONIMO[n]
    t = re.sub(r"[\s_]+", " ", nome.strip()).encode("ascii", "ignore").decode().strip()
    return t[:18].strip() if t else None


# --- Sinais: (hz, ((aceso, apagado), ...)) ----------------------------------------------------
def pares(hz, dur):
    dur = [min(60000, max(1, round(abs(d)))) for d in dur]
    if len(dur) % 2:
        dur.append(FIM)
    dur[-1] = FIM
    s = tuple(zip(dur[::2], dur[1::2]))
    # Uma captura longa é o mesmo código repetido: corta na última pausa que cabe.
    total, corte = 0, 0
    for i, (m, e) in enumerate(s):
        total += m + e
        if i >= MAX_SIMBOLOS or total > MAX_ENVIO + FIM:
            if not corte:
                return None
            s = s[:corte]
            break
        if e > 8000 and i >= 5:
            corte = i + 1
    return (hz, s) if len(s) >= 5 else None


def bits(v, n):
    return [v >> i & 1 for i in range(n)]


def distancia(hz, cab, um, zero, bs, fim=None):
    d = list(cab)
    for b in bs:
        d += um if b else zero
    return pares(hz, d + [fim or um[0], FIM])


def manchester(meios, t):
    """meios: níveis de meio bit (ou (nível, quantos t)); junta os vizinhos iguais."""
    d, nivel = [], None
    for m in meios:
        v, k = m if isinstance(m, tuple) else (m, 1)
        if v == nivel:
            d[-1] += t * k
        elif nivel is None and not v:
            continue  # começa apagado: nada a enviar
        else:
            d.append(t * k)
            nivel = v
    return d


def protocolo(p, a, c):
    """[sinal] ou, nos protocolos que alternam um bit a cada aperto, [sinal, sinal alternado]."""
    inv = lambda v, n: ~v & (1 << n) - 1
    nec = lambda bs: distancia(38000, [9000, 4500], [560, 1690], [560, 560], bs)
    if p == "NEC":
        a, c = a & 255, c & 255
        return [nec(bits(a | inv(a, 8) << 8 | c << 16 | inv(c, 8) << 24, 32))]
    if p == "NECext":
        return [nec(bits(a & 0xFFFF | (c & 0xFFFF) << 16, 32))]
    if p == "NEC42":
        a, c = a & 0x1FFF, c & 255
        return [nec(bits(a | inv(a, 13) << 13 | c << 26 | inv(c, 8) << 34, 42))]
    if p == "NEC42ext":
        return [nec(bits(a & 0x3FFFFFF | (c & 0xFFFF) << 26, 42))]
    if p == "Samsung32":
        a, c = a & 255, c & 255
        return [distancia(38000, [4500, 4500], [550, 1650], [550, 550], bits(a | a << 8 | c << 16 | inv(c, 8) << 24, 32))]
    if p == "RCA":
        a, c = a & 15, c & 255
        return [distancia(38000, [4000, 4000], [500, 2000], [500, 1000], bits(a | c << 4 | inv(a, 4) << 12 | inv(c, 8) << 16, 24))]
    if p == "Pioneer":
        a, c = a & 255, c & 255
        d = [8500, 4225]
        for b in bits(a | inv(a, 8) << 8 | c << 16 | inv(c, 8) << 24, 32) + [0]:
            d += [500, 1500 if b else 500]
        return [pares(40000, d[:-1] + [26000] + d)]
    if p == "Kaseikyo":
        v = a >> 8 & 0xFFFF
        d = [v & 255, v >> 8]
        par = d[0] ^ d[1]
        d.append((par & 15) ^ (par >> 4) | (a >> 4 & 15) << 4)
        d.append(a & 15 | (c & 15) << 4)
        d.append((a >> 24 & 3) << 6 | c >> 4 & 63)
        d.append(d[2] ^ d[3] ^ d[4])
        return [distancia(38000, [3456, 1728], [432, 1296], [432, 432], [b for x in d for b in bits(x, 8)])]
    if p in ("SIRC", "SIRC15", "SIRC20"):
        n = {"SIRC": 5, "SIRC15": 8, "SIRC20": 13}[p]
        d = [2400, 600]
        for b in bits(c & 127, 7) + bits(a & (1 << n) - 1, n):
            d += [1200 if b else 600, 600]
        d[-1] = 45000 - sum(d[:-1])
        return [pares(40000, d * 3)]  # a Sony só aceita com três repetições
    if p in ("RC5", "RC5X"):
        saida = []
        for alterna in (0, 1):
            bs = [1, 1 if p == "RC5" else 0, alterna] + bits(a, 5)[::-1] + bits(c, 6)[::-1]
            saida.append(pares(36000, manchester([m for b in bs for m in ((0, 1) if b else (1, 0))], 888)))
        return saida
    if p == "RC6":
        saida = []
        for alterna in (0, 1):
            m = [(1, 6), (0, 2), 1, 0] + [0, 1] * 3 + ([(1, 2), (0, 2)] if alterna else [(0, 2), (1, 2)])
            for b in bits(a, 8)[::-1] + bits(c, 8)[::-1]:
                m += [1, 0] if b else [0, 1]
            saida.append(pares(36000, manchester(m, 444)))
        return saida
    return []


def digital(s):
    """O código sem o jitter da captura: iguais aqui = o mesmo código, vindo de qualquer base."""
    quadro = []
    for m, e in s[1]:
        quadro.append((m, e))
        if e > 8000 and len(quadro) > 6:
            break
    corpo = quadro[1:-1] or quadro
    mm, me = min(m for m, _ in corpo), min(e for _, e in corpo)
    return (round(math.log2(quadro[0][0]) * 1.5), len(quadro)) + tuple((m > 1.5 * mm) * 2 + (e > 1.6 * me) for m, e in corpo)


# --- Leitura das bases ------------------------------------------------------------------------
def ler_flipper(arq):
    """{botão: [sinais]} de um .ir."""
    saida = {}
    for bloco in re.split(r"^#.*$", arq.read_text("utf-8", "replace"), flags=re.M):
        kv = dict(re.findall(r"^(\w+): *(.*?)\s*$", bloco, re.M))
        nome = botao(kv.get("name", ""))
        if not nome or nome in saida:
            continue
        try:
            if kv.get("type") == "parsed":
                n = lambda k: int.from_bytes(bytes.fromhex(kv[k]), "little")
                sinais = protocolo(kv["protocol"], n("address"), n("command"))
            else:
                hz = int(kv.get("frequency", 38000))
                sinais = [pares(hz, [int(x) for x in kv["data"].split()])] if 20000 <= hz <= 60000 else []
        except (KeyError, ValueError):
            continue
        if sinais and all(sinais):
            saida[nome] = sinais
    return saida


def ler_codigo(v, formato):
    """Um comando do SmartIR."""
    if isinstance(v, list) and v and isinstance(v[0], str):
        v = v[0]
    try:
        if formato == "Base64":
            b = base64.b64decode(v)
            if len(b) < 8 or b[0] != 0x26:  # 0xB2 e 0xD7 são de rádio, não de infravermelho
                return None
            dados, d, i = b[4:4 + (b[2] | b[3] << 8)], [], 0
            while i < len(dados):
                if dados[i]:
                    d.append(dados[i]); i += 1
                elif i + 2 < len(dados):
                    d.append(dados[i + 1] << 8 | dados[i + 2]); i += 3
                else:
                    break
            return pares(38000, [x * 8192 / 269 for x in d] * (1 + min(b[1], 2)))
        if formato == "Raw":
            d = v if isinstance(v, list) else [int(x) for x in re.findall(r"-?\d+", v)] if re.fullmatch(r"[\s\d,\[\]+-]+", v) else None
            return pares(38000, d) if d else None
    except (ValueError, TypeError):
        pass
    return None


MODOS = {"cool": "cool", "cold": "cool", "heat": "heat", "dry": "dry", "fan_only": "fan", "fan": "fan", "auto": "auto", "heat_cool": "auto"}
VENTOS = {"mid": "medium", "med": "medium", "middle": "medium", "lowest": "min", "highest": "max", "silent": "quiet", "silence": "quiet",
          "mediumlow": "lowmedium", "powerful": "turbo", "boost": "turbo"}
PARADO = ("stop", "off", "static", "stop_swing", "swing off", "fixed")
MEXENDO = ("swing", "on", "vertical", "vswing", "both", "vertical swing", "updown", "full")


def ler_ar(d):
    """Um ar-condicionado do SmartIR, com um código para cada combinação."""
    cod, fmt, com = {}, d["commandsEncoding"], d["commands"]
    sw = {s.strip().lower(): s for s in d.get("swingModes", [])}
    oscila = None
    if sw:
        p, m = next((sw[x] for x in PARADO if x in sw), None), next((sw[x] for x in MEXENDO if x in sw), None)
        oscila = [p, m] if p and m else [d["swingModes"][0]]
    modos, ventos = [], []
    graus = set()
    for mo in d["operationModes"]:
        mm = MODOS.get(mo.lower())
        if not mm or mm in modos or not isinstance(com.get(mo), dict):
            continue
        achou = False
        for ve in d["fanModes"]:
            por_vento = com[mo].get(ve)
            if not isinstance(por_vento, dict):
                continue
            vv = VENTOS.get(ve.lower(), ve.lower())[:12]
            for k, os in enumerate(oscila or [None]):
                por_temp = por_vento if os is None else por_vento.get(os)
                if not isinstance(por_temp, dict):
                    continue
                for t, v in por_temp.items():
                    try:
                        t = float(t)
                    except ValueError:
                        continue
                    s = ler_codigo(v, fmt) if t == int(t) else None
                    if s:
                        if vv not in ventos:
                            ventos.append(vv)
                        cod.setdefault((mm, vv, k, int(t)), s)
                        graus.add(int(t))
                        achou = True
        if achou:
            modos.append(mm)
    desliga = ler_codigo(com.get("off"), fmt)
    if not cod or not desliga:
        return None
    return {"modos": modos, "ventos": ventos, "oscila": len(oscila or [0]), "graus": (min(graus), max(graus)),
            "cod": cod, "off": desliga, "on": ler_codigo(com.get("on"), fmt)}


def estado(ar, alvo):
    """O código de uma temperatura: frio se der, com o primeiro vento."""
    modo = "cool" if "cool" in ar["modos"] else ar["modos"][0]
    cs = [k for k in ar["cod"] if k[0] == modo]
    if ar["graus"][0] > 45:  # Fahrenheit
        alvo = alvo * 1.8 + 32
    return ar["cod"][min(cs, key=lambda k: (abs(k[3] - alvo), k[2], ar["ventos"].index(k[1])))]


# --- Gravação ---------------------------------------------------------------------------------
def centros(valores):
    """Junta as durações parecidas (o jitter da captura): {valor: centro}."""
    cont = collections.Counter(valores)
    grupos = []
    for v, _ in cont.most_common():
        g = min(grupos, key=lambda g: abs(g[0] - v), default=None)
        if g and abs(g[0] - v) <= 60 + 0.18 * g[0]:
            g[1].append(v)
        else:
            grupos.append((v, [v]))
    saida = {}
    for _, vs in grupos:
        c = round(sum(v * cont[v] for v in vs) / sum(cont[v] for v in vs))
        saida.update({v: c for v in vs})
    return saida


def limpar(sinais):
    """Os mesmos sinais com as durações arredondadas em conjunto."""
    a = centros([m for s in sinais for m, _ in s[1]])
    e = centros([x for s in sinais for _, x in s[1]])
    return [(s[0], tuple((a[m], FIM if x == FIM else e[x]) for m, x in s[1])) for s in sinais]


def largura(n):
    return next(b for b in (0, 1, 2, 3, 4, 8) if n <= 1 << b)


def empacotar(indices, b):
    v = n = 0
    out = bytearray()
    for i in indices:
        v |= i << n
        n += b
        while n >= 8:
            out.append(v & 255)
            v >>= 8
            n -= 8
    if n:
        out.append(v & 255)
    return bytes(out)


def gravar_paleta(hz, pal):
    return struct.pack("<HB", hz // 10, len(pal)) + b"".join(struct.pack("<HH", *p) for p in pal)


def texto(s):
    b = s.encode("ascii", "ignore")
    return bytes([len(b)]) + b


def gravar_botoes(bts):
    """'B', paletas, sinais e botões:
      u8 paletas x (u16 hz/10, u8 n, n x (u16 aceso, u16 apagado))
      u16 sinais x (u8 paleta, u16 símbolos, símbolos com largura(n) bits, do bit baixo ao alto)
      u8 botões x (texto, u16 sinal, u16 sinal alternado ou 0xFFFF)"""
    nomes = sorted(bts, key=lambda n: (ORDEM.get(n, 999), n))[:MAX_BOTOES]
    sinais = [s for n in nomes for s in bts[n]]
    # Por frequência, para as capturas do mesmo controle dividirem a paleta.
    limpos = {}
    for hz in {s[0] for s in sinais}:
        meus = [s for s in dict.fromkeys(sinais) if s[0] == hz]
        limpos.update(zip(meus, limpar(meus)))
    pals, idx, corpo = [], {}, []
    por_hz = {}
    for s in dict.fromkeys(limpos.values()):
        por_hz.setdefault(s[0], []).append(s)
    for hz, ss in por_hz.items():
        simb = list(dict.fromkeys(p for s in ss for p in s[1]))
        juntos = len(simb) <= 16
        if juntos:
            pals.append((hz, simb))
        for s in ss:
            if not juntos:
                simb = list(dict.fromkeys(s[1]))
                if len(simb) > 256:
                    return None
                if (hz, simb) not in pals:
                    pals.append((hz, simb))
            k = pals.index((hz, simb))
            idx[s] = len(corpo)
            corpo.append(struct.pack("<BH", k, len(s[1])) + empacotar([simb.index(p) for p in s[1]], largura(len(simb))))
    if len(pals) > 255:
        return None
    out = b"B" + bytes([len(pals)]) + b"".join(gravar_paleta(*p) for p in pals)
    out += struct.pack("<H", len(corpo)) + b"".join(corpo) + bytes([len(nomes)])
    for n in nomes:
        i = [idx[limpos[s]] for s in bts[n]] + [NADA]
        out += texto(n) + struct.pack("<HH", i[0], i[1])
    return out


def gravar_ar(ar):
    """'A', as combinações e os códigos em grupos. Num grupo os códigos têm o mesmo tamanho: o
    primeiro vai inteiro e dos outros só os símbolos que mudam.
      u8 menor e maior temperatura; u8 n x texto: modos, ventos; u8 posições de oscilar (1 ou 2)
      u16 desligar; u16 ligar (ou 0xFFFF); u16 código por [modo][vento][oscilar][temperatura]
      u8 grupos x (paleta, u16 símbolos, u16 n variáveis, u16 códigos, n x u16 posição,
                   modelo, códigos x variáveis)"""
    chaves = list(ar["cod"])
    crus = [ar["cod"][k] for k in chaves] + [ar["off"]] + ([ar["on"]] if ar["on"] else [])
    unicos = list(dict.fromkeys(crus))
    limpos = dict(zip(unicos, limpar(unicos)))
    grupos = {}
    for s in dict.fromkeys(limpos.values()):
        grupos.setdefault((s[0], len(s[1])), []).append(s)
    if len(grupos) > 255:
        return None
    num, corpo, n = {}, b"", 0
    for (hz, tam), ss in grupos.items():
        simb = list(dict.fromkeys(p for s in ss for p in s[1]))
        if len(simb) > 255:
            return None
        b = largura(len(simb))
        ii = [[simb.index(p) for p in s[1]] for s in ss]
        var = [j for j in range(tam) if len({x[j] for x in ii}) > 1]
        corpo += gravar_paleta(hz, simb) + struct.pack("<HHH", tam, len(var), len(ss))
        corpo += b"".join(struct.pack("<H", j) for j in var) + empacotar(ii[0], b)
        for s, x in zip(ss, ii):
            corpo += empacotar([x[j] for j in var], b)
            num[s] = n
            n += 1
    if n >= NADA:
        return None
    cod = lambda s: num[limpos[s]] if s else NADA
    t0, t1 = ar["graus"]
    out = b"A" + bytes([t0, t1, len(ar["modos"])]) + b"".join(map(texto, ar["modos"]))
    out += bytes([len(ar["ventos"])]) + b"".join(map(texto, ar["ventos"])) + bytes([ar["oscila"]])
    out += struct.pack("<HH", cod(ar["off"]), cod(ar["on"]))
    for m in ar["modos"]:
        for v in ar["ventos"]:
            for o in range(ar["oscila"]):
                for t in range(t0, t1 + 1):
                    out += struct.pack("<H", cod(ar["cod"].get((m, v, o, t))))
    return out + bytes([len(grupos)]) + corpo


# --- Montagem ---------------------------------------------------------------------------------
def caber(ar):
    """Tira o oscilar e depois os ventos do fim da lista até o controle caber no app."""
    b = gravar_ar(ar)
    while b and len(b) > MAX_AR:
        if ar["oscila"] > 1:
            ar["oscila"] = 1
        elif len(ar["ventos"]) > 1:
            ar["ventos"].pop()
        else:
            return None
        ar["cod"] = {k: v for k, v in ar["cod"].items() if k[2] < ar["oscila"] and k[1] in ar["ventos"]}
        ar["modos"] = [m for m in ar["modos"] if any(k[0] == m for k in ar["cod"])]
        b = gravar_ar(ar)
    return b


class Controle:
    def __init__(self, tipo, marca, dados, ar=False):
        self.bin = caber(dados) if ar else gravar_botoes(dados)
        self.marca, self.dados, self.ar = marca, dados, ar
        if ar:
            self.teste = {"d": dados["on"] or estado(dados, 23), "l": estado(dados, 18)}
            self.segundo = None
            self.nota = 1000 + len(dados["cod"])
        else:
            um = lambda ns: next((dados[n][0] for n in ns if n in dados), None)
            self.teste = {"d": um(["power", "on"]), "l": um(LIGADO[tipo])}
            self.segundo = {"d": self.teste["l"], "l": um([SEGUNDO[tipo]])}
            self.nota = sum(n in ORDEM for n in dados)

    def assinatura(self, k):
        s = self.teste[k]
        return digital(s) if s else None


def testes(cs, k, onde, segundo=True):
    """Os testes de uma lista de controles, do código mais comum ao mais raro."""
    por = {}
    for c in cs:
        a = c.assinatura(k)
        if a:
            por.setdefault(a, []).append(c)
    saida = []
    for ig in sorted(por.values(), key=lambda g: (-len({c.marca for c in g}), -len(g), -max(c.nota for c in g))):
        sub = {}
        for c in ig:
            s2 = c.segundo and c.segundo[k]
            sub.setdefault(digital(s2) if s2 else None, []).append(c)
        subs = sorted(sub.items(), key=lambda x: (x[0] is None, -len(x[1])))
        if any(s is not None for s, _ in subs):  # sem o segundo botão não há o que testar
            subs = [x for x in subs if x[0] is not None]
        melhores = [max(g, key=lambda c: c.nota) for _, g in subs]
        if any(c.ar for c in ig):
            melhores = [max(ig, key=lambda c: c.nota)]
        saida.append([v for c in melhores[:8 if segundo else 1] for v in onde[c.bin]])
    return saida


def chave(m):
    return re.sub(r"[^a-z0-9]", "", m.lower())


NOMES = {"generalelectric": "GE", "ge": "GE", "ggeneralelectric": "GE", "dalkin": "Daikin", "mitsubishielectricstarmex": "Mitsubishi Electric",
         "mitsubishiheavyindustries": "Mitsubishi Heavy", "elgin": "Elgin", "gree": "Gree", "insigna": "Insignia", "optoma": "Optoma",
         "fujitsu": "Fujitsu", "sharp": "Sharp", "oki": "Oki", "arcticking": "Arctic King", "hermannsaunierduval": "Saunier Duval"}
IGNORAR = {"brandunknown", "unknown", "misc", "miscellaneous", "other", "generic", "hotels", "universal", "ok", "telecontrole"}
MIDIA = {"tv": "Philips Sony LG Samsung Insignia Toshiba TCL TurboX Thomson Oki Bauhn Kivi Sharp Noblex Andersson".split(),
         "box": "Pace Sky ZTE Silver".split(), "proj": ["OPTOMA"]}


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        return 1
    flipper, smart = Path(sys.argv[1]), Path(sys.argv[2]) / "codes"
    SAIDA.mkdir(parents=True, exist_ok=True)
    for tipo, pastas in TIPOS.items():
        marcas, nomes = collections.defaultdict(list), {}

        def por(marca, dados, ar=False):
            marca = marca.replace("_", " ").strip()
            k = chave(marca)
            if k in IGNORAR or not k:
                return
            marca = NOMES.get(k, marca)
            k = chave(marca)
            nomes.setdefault(k, marca)
            c = Controle(tipo, k, dados, ar)
            if c.bin and (c.teste["d"] or c.teste["l"]):
                marcas[k].append(c)

        for p in pastas:
            for arq in sorted((flipper / p).rglob("*.ir")):
                partes = arq.relative_to(flipper / p).parts
                bts = ler_flipper(arq)
                if bts:
                    por(partes[0] if len(partes) > 1 else arq.stem.split("_")[0], bts)
        if tipo == "ar":
            for arq in sorted((smart / "climate").glob("*.json"), key=lambda a: int(a.stem)):
                try:
                    d = json.loads(re.sub(r",(\s*[}\]])", r"\1", arq.read_text("utf-8")))
                except ValueError as e:
                    print("pulado:", arq.name, e)
                    continue
                ar = ler_ar(d)
                if ar:
                    por(d["manufacturer"], ar, True)
        for arq in sorted((smart / "media_player").glob("*.json")) if tipo in MIDIA else []:
            d = json.loads(arq.read_text("utf-8"))
            if d["manufacturer"] in MIDIA[tipo]:
                bts = {}
                for n, v in d["commands"].items():
                    s, b = None if isinstance(v, dict) else ler_codigo(v, d["commandsEncoding"]), botao(n)
                    if s and b:
                        bts.setdefault(b, [s])
                if bts.get("on") and bts.get("on") == bts.get("off"):
                    bts["power"] = bts.pop("on")
                    bts.pop("off")
                if bts:
                    por(d["manufacturer"], bts)

        # Só vão para o arquivo os controles que algum teste escolhe.
        todos = [c for cs in marcas.values() for c in cs]
        usados, onde = {}, {c.bin: (c.bin, 0) for c in todos}
        listas = {k: {t: testes(cs, t, onde) for t in "dl"} for k, cs in marcas.items()}
        listas["*"] = {t: testes(todos, t, onde, False) for t in "dl"}
        dados = bytearray()
        for l in listas.values():
            for t in "dl":
                for teste in l[t]:
                    for i in range(0, len(teste), 2):
                        b = teste[i]
                        if b not in usados:
                            usados[b] = len(dados)
                            dados += b
                        teste[i], teste[i + 1] = usados[b], len(b)
        linhas = []
        nomes["*"] = "*"
        for k in sorted(listas, key=lambda k: (k != "*", k)):
            j = "".join(";".join(",".join(map(str, teste)) for teste in listas[k][t]) + "\n" for t in "dl").encode()
            linhas.append(f"{nomes[k]}\t{len(dados)}\t{len(j)}\n")
            dados += j
        (SAIDA / f"{tipo}.bin").write_bytes(dados)
        (SAIDA / f"{tipo}.txt").write_text("".join(linhas), "utf-8", newline="\n")
        tam = [len(b) for b in usados]
        print(f"{tipo}: {len(marcas)} marcas, {len(todos)} controles ({len(usados)} diferentes nos testes), {len(dados)} bytes, "
              f"maior {max(tam)}, sem marca {len(listas['*']['d'])}/{len(listas['*']['l'])}, "
              f"mais testes numa marca {max(len(l['d']) for k, l in listas.items() if k != '*')}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
