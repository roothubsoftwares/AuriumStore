"""Desenha os ícones do app Controle remoto: icon.png e img/<aparelho><tamanho>.bin.

  python ferramentas/desenhar_controle.py

O .bin é o formato do ui.imagem: largura, altura, 0, 0 e, por pixel, RGB565 (byte alto antes) e alfa."""
import math
from pathlib import Path

from PIL import Image, ImageDraw

APP = Path(__file__).resolve().parent.parent / "oficiais" / "controle_remoto"
K = 2
CLARO, CINZA, ESCURO = "#CFD8DC", "#78909C", "#455A64"
AZUL, AMARELO, VERDE, VERMELHO, LARANJA = "#1E9BE0", "#FFC928", "#43C04A", "#E5483F", "#F2A31B"


class Desenho:
    def __init__(self):
        self.img = Image.new("RGBA", (512 * K, 512 * K))
        self.d = ImageDraw.Draw(self.img)

    def ret(self, a, b, c, e, cor, r=0):
        self.d.rounded_rectangle([v * K for v in (a, b, c, e)], r * K, fill=cor)

    def bola(self, x, y, r, cor):
        self.d.ellipse([(x - r) * K, (y - r) * K, (x + r) * K, (y + r) * K], fill=cor)

    def traco(self, ps, w, cor):
        self.d.line([(x * K, y * K) for x, y in ps], fill=cor, width=w * K, joint="curve")
        for x, y in ps:
            self.bola(x, y, w / 2, cor)


def tv(d):
    d.ret(8, 56, 504, 392, ESCURO, 40); d.ret(48, 96, 464, 352, AZUL, 10)
    d.ret(140, 424, 372, 464, CINZA, 16); d.ret(226, 380, 286, 440, CINZA)


def ar(d):
    d.ret(8, 80, 504, 300, CLARO, 44); d.ret(56, 230, 456, 268, CINZA, 16); d.bola(430, 150, 22, VERDE)
    for x in (130, 256, 382):
        d.traco([(x, 350), (x - 34, 440)], 40, AZUL)


def vent(d):
    d.ret(232, 330, 280, 480, CINZA); d.ret(130, 452, 382, 500, CINZA, 20); d.bola(256, 190, 186, CLARO)
    for k in range(3):
        a = k * 2 * math.pi / 3 - math.pi / 2
        d.bola(256 + 88 * math.cos(a), 190 + 88 * math.sin(a), 70, AZUL)
    d.bola(256, 190, 40, ESCURO)


def box(d):
    d.ret(16, 210, 496, 420, ESCURO, 44); d.bola(420, 316, 26, VERDE); d.ret(76, 296, 260, 336, CINZA, 16)
    d.d.arc([v * K for v in (136, 50, 376, 290)], 215, 325, fill=AZUL, width=40 * K); d.bola(256, 150, 34, AZUL)


def dvd(d):
    d.bola(256, 180, 164, CLARO); d.bola(256, 180, 48, ESCURO); d.ret(8, 250, 504, 440, ESCURO, 36)
    d.ret(60, 300, 330, 336, CINZA, 12); d.bola(424, 344, 30, LARANJA)


def proj(d):
    d.ret(8, 150, 504, 400, CLARO, 50); d.bola(176, 275, 104, ESCURO); d.bola(176, 275, 60, AMARELO)
    d.ret(340, 220, 450, 252, CINZA, 12); d.ret(340, 290, 450, 322, CINZA, 12)
    d.ret(70, 390, 140, 440, CINZA); d.ret(372, 390, 442, 440, CINZA)


def ctl(d):
    d.ret(150, 8, 362, 504, ESCURO, 60); d.bola(256, 96, 40, VERMELHO)
    for y in (210, 300, 390):
        for x in (210, 302):
            d.bola(x, y, 30, CLARO if y != 210 else AMARELO)


def icone(desenho, lado):
    """Num quadrado de lado x lado, com o maior lado do desenho encostando nas bordas."""
    d = Desenho()
    desenho(d)
    im = d.img.crop(d.img.getbbox())
    k = lado / max(im.size)
    im = im.convert("RGBa").resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS).convert("RGBA")
    q = Image.new("RGBA", (lado, lado))
    q.paste(im, ((lado - im.width) // 2, (lado - im.height) // 2))
    return q


def gravar(im, arq):
    out = bytearray([im.width, im.height, 0, 0])
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            c = (r & 0xF8) << 8 | (g & 0xFC) << 3 | b >> 3
            out += bytes([c >> 8, c & 255, a])
    arq.write_bytes(out)


(APP / "img").mkdir(parents=True, exist_ok=True)
for f in (tv, ar, vent, box, dvd, proj):
    for lado in (16, 30, 60):
        gravar(icone(f, lado), APP / "img" / f"{f.__name__}{lado}.bin")
gravar(icone(ctl, 46), APP / "img" / "ctl46.bin")
icone(ctl, 144).save(APP / "icon.png")
