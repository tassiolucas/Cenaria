#!/usr/bin/env python3
"""Gera os ícones e a tela de carregamento a partir da arte do Cenaria (a mesma de app/icon.svg).
Uso: python3 ci/gerar_icones.py  (precisa do Pillow e da fonte DejaVu)."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

APP = Path(__file__).resolve().parent.parent / "app"
OUT = APP / "branding"
FUNDO, LARANJA, CLARO = (21, 23, 28, 255), (240, 160, 48, 255), (232, 232, 232, 255)
S = 2048  # desenha grande e reduz, para suavizar as bordas


def arte(tam, fundo=True, raio=28, escala=1.0):
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if fundo:
        d.rounded_rectangle([0, 0, S - 1, S - 1], radius=raio * S / 128, fill=FUNDO)
    p = lambda x, y: ((64 + (x - 64) * escala) * S / 128, (64 + (y - 64) * escala) * S / 128)
    pts = [p(24, 92), p(64, 28), p(104, 92)]
    w = 8 * escala * S / 128
    d.line(pts + [pts[0]], fill=LARANJA, width=round(w))
    for x, y in pts:  # cantos arredondados
        d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=LARANJA)
    cx, cy = p(64, 74)
    r = 10 * escala * S / 128
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=CLARO)
    return img.resize((tam, tam), Image.LANCZOS)


def abertura():
    # ícone + nome, sobre transparente: o fundo é o bg_color do projeto
    img = Image.new("RGBA", (640, 520), (0, 0, 0, 0))
    img.alpha_composite(arte(384, fundo=False), (128, 0))
    fonte = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 88)
    ImageDraw.Draw(img).text((320, 420), "Cenaria", font=fonte, fill=CLARO, anchor="mm")
    return img


OUT.mkdir(exist_ok=True)
tamanhos = [256, 128, 64, 48, 32, 24, 16]
imgs = [arte(t) for t in tamanhos]
imgs[0].save(OUT / "cenaria.ico", sizes=[(t, t) for t in tamanhos], append_images=imgs[1:])
abertura().save(OUT / "abertura.png")
arte(192).save(OUT / "android_192.png")
# ícone adaptável do Android: a arte precisa caber no círculo central (66 de 108 dp)
arte(432, fundo=False, escala=0.68).save(OUT / "android_frente.png")
Image.new("RGBA", (432, 432), FUNDO).save(OUT / "android_fundo.png")
mono = arte(432, fundo=False, escala=0.68)
branco = Image.new("RGBA", mono.size, (255, 255, 255, 255))
branco.putalpha(mono.getchannel("A"))
branco.save(OUT / "android_mono.png")
