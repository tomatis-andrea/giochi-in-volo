# Disegna l'icona dell'app (1024x1024). Uso: python3 scripts/icona.py ScacchiMesh/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import math, sys
from PIL import Image, ImageDraw, ImageFilter
S = 4096
out = sys.argv[1]

def lerp(a, b, t): return tuple(int(a[i] + (b[i]-a[i])*t) for i in range(3))

# Cielo: blu notte in alto, viola, arancio caldo in basso (tramonto visto dall'alto)
img = Image.new("RGB", (S, S))
px = img.load()
stops = [(0.0, (10, 24, 72)), (0.5, (52, 40, 140)), (0.82, (196, 84, 150)), (1.0, (255, 160, 110))]
col = []
for y in range(S):
    t = y / (S-1)
    for k in range(len(stops)-1):
        if stops[k][0] <= t <= stops[k+1][0]:
            u = (t - stops[k][0]) / (stops[k+1][0] - stops[k][0])
            u = u*u*(3-2*u)
            col.append(lerp(stops[k][1], stops[k+1][1], u)); break
d = ImageDraw.Draw(img)
for y in range(S): d.line([(0, y), (S, y)], fill=col[y])

# Bagliore morbido dietro l'aereo
glow = Image.new("L", (S, S), 0)
ImageDraw.Draw(glow).ellipse([S*0.22, S*0.2, S*0.78, S*0.76], fill=120)
glow = glow.filter(ImageFilter.GaussianBlur(S*0.09))
img = Image.composite(Image.new("RGB", (S, S), (150, 170, 255)), img, glow)

# Nuvole basse, appena accennate
clouds = Image.new("L", (S, S), 0)
cd = ImageDraw.Draw(clouds)
for cx, cy, r in [(0.12,0.93,0.16),(0.32,0.98,0.18),(0.55,0.95,0.15),(0.78,0.99,0.2),(0.95,0.92,0.13),(0.02,0.84,0.09),(0.9,0.84,0.08)]:
    cd.ellipse([S*(cx-r), S*(cy-r*0.55), S*(cx+r), S*(cy+r*0.55)], fill=150)
clouds = clouds.filter(ImageFilter.GaussianBlur(S*0.02))
img = Image.composite(Image.new("RGB", (S, S), (255, 226, 214)), img, clouds)

# Tre telefoni collegati: punti luminosi e linee tratteggiate
nodes = [(0.20, 0.30), (0.80, 0.24), (0.74, 0.80), (0.22, 0.74)]
layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ld = ImageDraw.Draw(layer)
def dashed(a, b, w, dash=0.035, gap=0.03):
    ax, ay = a[0]*S, a[1]*S; bx, by = b[0]*S, b[1]*S
    L = math.hypot(bx-ax, by-ay); n = 0.0
    while n < L:
        e = min(n + dash*S, L)
        ld.line([(ax+(bx-ax)*n/L, ay+(by-ay)*n/L), (ax+(bx-ax)*e/L, ay+(by-ay)*e/L)], fill=(255, 255, 255, 120), width=w)
        n = e + gap*S
for i in range(len(nodes)):
    dashed(nodes[i], nodes[(i+1) % len(nodes)], int(S*0.007))
halo = Image.new("RGBA", (S, S), (0, 0, 0, 0))
hd = ImageDraw.Draw(halo)
for x, y in nodes:
    r = S*0.05
    hd.ellipse([x*S-r, y*S-r, x*S+r, y*S+r], fill=(120, 255, 210, 170))
halo = halo.filter(ImageFilter.GaussianBlur(S*0.025))
layer = Image.alpha_composite(layer, halo)
ld = ImageDraw.Draw(layer)
for x, y in nodes:
    r = S*0.022
    ld.ellipse([x*S-r, y*S-r, x*S+r, y*S+r], fill=(200, 255, 235, 255))
img = Image.alpha_composite(img.convert("RGBA"), layer)

# Aereo visto dall'alto, punta in alto, poi girato verso l'alto a destra
def plane_poly():
    # coordinate in unità: x a destra, y verso il basso, muso a y=-1
    fus = []
    for k in range(0, 181, 10):          # muso arrotondato
        a = math.radians(k)
        fus.append((-0.085*math.cos(a), -0.86 - 0.14*math.sin(a)))
    right = [(0.085, -0.86), (0.085, -0.18), (0.92, 0.22), (0.92, 0.36), (0.085, 0.12),
             (0.07, 0.66), (0.36, 0.86), (0.36, 0.96), (0.03, 0.9), (0.0, 1.0)]
    left = [(-x, y) for x, y in reversed(right)]
    return fus[::-1][:1] + right + left[1:] + fus[1:]
pts = plane_poly()
ang = math.radians(40)
cx, cy, sc = S*0.5, S*0.5, S*0.36
def tr(p):
    x, y = p
    return (cx + sc*(x*math.cos(ang) - y*math.sin(ang)), cy + sc*(x*math.sin(ang) + y*math.cos(ang)))
poly = [tr(p) for p in pts]
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(shadow).polygon([(x + S*0.03, y + S*0.045) for x, y in poly], fill=(20, 10, 60, 130))
shadow = shadow.filter(ImageFilter.GaussianBlur(S*0.02))
img = Image.alpha_composite(img, shadow)
pl = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(pl).polygon(poly, fill=(255, 255, 255, 255))
# Leggera sfumatura sull'aereo: più fredda verso la coda
shade = Image.new("L", (S, S), 0)
sd = ImageDraw.Draw(shade)
for i in range(64):
    t = i / 63
    sd.line([(0, S*t), (S, S*t)], fill=int(40*t), width=int(S/60)+2)
shade = shade.rotate(-40)
tint = Image.new("RGBA", (S, S), (200, 210, 255, 255))
plane = Image.composite(tint, pl, shade)
plane.putalpha(pl.getchannel("A"))
img = Image.alpha_composite(img, plane)

img.convert("RGB").resize((1024, 1024), Image.LANCZOS).save(out)
