"""Vygeneruje Resources/AppIcon.icns v štýle Big Sur (squircle, gradient, glyf stiahnutia)."""
import io, struct
from PIL import Image, ImageDraw, ImageFilter

S = 1024
def squircle_mask(size, n=5.0):
    m = Image.new("L", (size, size), 0); px = m.load(); c = (size - 1) / 2
    inner = size * 0.4
    for y in range(size):
        for x in range(size):
            if abs((x - c) / (c * 0.8)) ** n + abs((y - c) / (c * 0.8)) ** n <= 1: px[x, y] = 255
    return m.filter(ImageFilter.GaussianBlur(1.2))

def make():
    base = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    grad = Image.new("RGBA", (S, S))
    gp = grad.load()
    for y in range(S):
        t = y / S
        col = (int(40 + 30 * t), int(140 - 60 * t), int(255 - 40 * t), 255)
        for x in range(S): gp[x, y] = col
    mask = squircle_mask(S)
    # tieň
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sh.paste((0, 0, 0, 90), (0, 18), mask)
    sh = sh.filter(ImageFilter.GaussianBlur(22))
    base.alpha_composite(sh)
    icon = Image.new("RGBA", (S, S), (0, 0, 0, 0)); icon.paste(grad, (0, 0), mask)
    d = ImageDraw.Draw(icon)
    w = (255, 255, 255, 255)
    # šípka nadol do zásobníka + kruhová šípka obnovy
    d.rectangle([462, 250, 562, 560], fill=w)
    d.polygon([(332, 520), (692, 520), (512, 720)], fill=w)
    d.rounded_rectangle([282, 760, 742, 800], radius=20, fill=w)
    d.arc([232, 200, 792, 760], start=200, end=320, fill=(255, 255, 255, 170), width=26)
    d.polygon([(300, 230), (360, 150), (400, 260)], fill=(255, 255, 255, 170))
    base.alpha_composite(icon)
    return base

def icns(img):
    types = {16: b"icp4", 32: b"icp5", 64: b"icp6", 128: b"ic07", 256: b"ic08", 512: b"ic09", 1024: b"ic10"}
    body = b""
    for size, tag in types.items():
        buf = io.BytesIO(); img.resize((size, size), Image.LANCZOS).save(buf, "PNG")
        data = buf.getvalue(); body += tag + struct.pack(">I", len(data) + 8) + data
    return b"icns" + struct.pack(">I", len(body) + 8) + body

if __name__ == "__main__":
    im = make()
    im.save("Resources/AppIcon-preview.png")
    open("Resources/AppIcon.icns", "wb").write(icns(im))
