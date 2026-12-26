#!/usr/bin/env python3
"""設定で選べるアプリアイコンを作る: scripts/make-app-icons.py

標準のアイコン（Resources/AppIcon.icon）を元に、色と形を変えた `AppIcon○○.icon` と、選ぶ画面の見本を書き出す。
標準のアイコンはIcon Composerで編集する。ここで作るものは手で編集しない。
"""
import json, math, pathlib, shutil, subprocess

root = pathlib.Path(__file__).resolve().parent.parent
resources, base = root / "Resources", root / "Resources/AppIcon.icon"
previews = resources / "Assets.xcassets/IconPreviews"
standard = json.loads((base / "icon.json").read_text())
bubble, face, fold = [(base / "Assets" / name).read_text() for name in ("1-sticker.svg", "2-face.svg", "3-fold.svg")]
INK, NIGHT = "4A3200", "system-dark"  # Appleが用意している、ダークモード用の黒。


def paint(colors):
    """色が1つならべた塗り、2つなら上から下へのグラデーション。"""
    if colors == NIGHT: return colors
    if isinstance(colors, str): colors = (colors,)
    values = ["srgb:" + ",".join(f"{int(c[i:i + 2], 16) / 255:.5f}" for i in (0, 2, 4)) + ",1.00000" for c in colors]
    if len(values) == 1: return {"solid": values[0]}
    return {"linear-gradient": values, "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}}


def pair(light, dark): return [{"value": paint(light)}, {"appearance": "dark", "value": paint(dark)}]


def layer(name, art, light=None, dark=None, glass=True):
    """lightを省くと、SVGに書いた色のまま使う。"""
    result = {"image-name": f"{name}.svg", "name": name, "glass": glass}
    if light: result["fill-specializations"] = pair(light, dark or light)
    return result, art


def group(name, *layers):
    return {"name": name, "layers": [l[0] for l in layers], "shadow": {"kind": "neutral", "opacity": 0.5},
            "translucency": {"enabled": False, "value": 0.5}, "specular": True}, {l[0]["image-name"]: l[1] for l in layers}


def write(name, light, dark, *groups):
    package = resources / f"{name}.icon"
    shutil.rmtree(package, ignore_errors=True)
    (package / "Assets").mkdir(parents=True)
    for _, files in groups:
        for file, art in files.items(): (package / "Assets" / file).write_text(art)
    document = {"fill-specializations": pair(light, dark), "groups": [g[0] for g in groups], "supported-platforms": standard["supported-platforms"]}
    (package / "icon.json").write_text(json.dumps(document, ensure_ascii=False, indent=2) + "\n")


def svg(body): return f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{body}</svg>'
def path(points): return "M" + "L".join(f"{x:.1f} {y:.1f}" for x, y in points) + "Z"


def peel(points, normal, depth):
    """シールの輪郭を、角から `depth` のところで折る。残った面と、裏返ってめくれた面を返す。"""
    n = math.hypot(*normal); nx, ny = normal[0] / n, normal[1] / n
    edge = max(x * nx + y * ny for x, y in points) - depth
    kept, turned = [], []
    for (x1, y1), (x2, y2) in zip(points, points[1:] + points[:1]):
        a, b = x1 * nx + y1 * ny - edge, x2 * nx + y2 * ny - edge
        if a <= 0: kept.append((x1, y1))
        if a >= 0: turned.append((x1 - 2 * a * nx, y1 - 2 * a * ny))
        if a * b < 0:
            cross = (x1 + (x2 - x1) * a / (a - b), y1 + (y2 - y1) * a / (a - b))
            kept.append(cross); turned.append(cross)
    return svg(f'<path d="{path(kept)}"/>'), svg(f'<path d="{path(turned)}"/>')


def sticker(front, back, look, light, dark, ink=INK, turned=("FFFFFF", "FFFFFF")):
    return [group("めくれた角", layer("3-fold", back, *turned)),
            group("シール", layer("2-face", look, ink, glass=False), layer("1-sticker", front, light, dark))]


# 色違い。明るい外観では地に、暗い外観ではシールに色を付ける。
for name, colors, ink, turned in [
    ("Red", ("FF8A73", "EE3F33"), "4F0D08", "FFD5CD"), ("Pink", ("FF9DC2", "FF5C95"), "54102D", "FFD9E7"),
    ("Purple", ("B9A0FF", "7C59EE"), "26104F", "E3DAFF"), ("Blue", ("6CC8FF", "1F86F5"), "06294F", "CFE8FF"),
    ("Green", ("7BE0AC", "1EB06F"), "063A22", "CDF3DF"),
]:
    write("AppIcon" + name, colors, NIGHT, *sticker(bubble, fold, face, "FFFFFF", colors, ink, (turned, "FFFFFF")))
yellow = ("FFDA3D", "FFB300")
write("AppIconWhite", ("FFFFFF", "ECECF0"), ("F5F5F7", "D8D8DE"), *sticker(bubble, fold, face, yellow, yellow, INK, ("FFF3C9", "FFF3C9")))
write("AppIconBlack", ("2C2C2E", "0A0A0C"), NIGHT, *sticker(bubble, fold, face, "FFFFFF", "F2F2F7", "1C1C1E", ("C9C9CF", "AEAEB4")))

# ハート
heart = [(512 + 23 * 16 * math.sin(t) ** 3, 486 - 23 * (13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)))
         for t in (math.tau * i / 720 for i in range(720))]
front, back = peel(heart, (1, -1), 112)
smile = svg('<ellipse cx="402" cy="470" rx="32" ry="43"/><ellipse cx="560" cy="470" rx="32" ry="43"/>'
            '<path d="M382 568A110 110 0 0 0 580 568" fill="none" stroke="#000" stroke-width="44" stroke-linecap="round"/>')
write("AppIconHeart", ("FFE3EC", "FFC2D6"), NIGHT, *sticker(front, back, smile, ("FF6E9C", "F23B6C"), ("FF7BA6", "F23B6C"), "54102D", ("FFD0DF", "FFE4EC")))


# ネコ。中心から見た輪郭までの距離で形を作り、耳の先を少し丸める。
def cat_radius(angle):
    dx, dy = math.cos(angle), math.sin(angle)
    best = 1 / math.hypot(dx / 338, dy / 284)
    for side in (1, -1):
        a, b, tip = (side * 312, -90), (side * 92, -262), (side * 286, -392)
        for p, q in ((a, tip), (tip, b)):
            ex, ey = q[0] - p[0], q[1] - p[1]
            det = dx * -ey + dy * ex
            if abs(det) < 1e-9: continue
            r, s = (p[0] * -ey + p[1] * ex) / det, (dx * p[1] - dy * p[0]) / det
            if r > 0 and 0 <= s <= 1: best = max(best, r)
    return best


raw, count = [cat_radius(math.tau * i / 720) for i in range(720)], 720
weights = [math.exp(-(k / 5) ** 2 / 2) for k in range(-15, 16)]
cat = []
for i in range(count):
    r = sum(w * raw[(i + k) % count] for w, k in zip(weights, range(-15, 16))) / sum(weights)
    cat.append((512 + r * math.cos(math.tau * i / count), 566 + r * math.sin(math.tau * i / count)))
front, back = peel(cat, (1, 1), 74)
cat_face = svg('<ellipse cx="376" cy="524" rx="32" ry="43"/><ellipse cx="600" cy="524" rx="32" ry="43"/>'
               '<g fill="none" stroke="#000" stroke-linecap="round" stroke-linejoin="round"><path d="M412 600A38 38 0 0 0 488 600A38 38 0 0 0 564 600" stroke-width="36"/>'
               '<path d="M224 556L288 568M228 640L290 628M752 556L688 568" stroke-width="22"/></g>')
write("AppIconCat", ("8ED8D0", "35A79C"), NIGHT, *sticker(front, back, cat_face, "FFFFFF", ("9BE3DB", "3DB3A7"), "0C3B37", ("C9EFEB", "FFFFFF")))

# シール帳。リングで綴じた紙に、いつものシールを貼る。
def small(art): return art.replace('viewBox="0 0 1024 1024">', 'viewBox="0 0 1024 1024"><g transform="translate(286 190) scale(.62)">').replace("</svg>", "</g></svg>")
rows = (238, 420, 604, 786)
page = svg('<path fill-rule="evenodd" d="M250 118H852A56 56 0 0 1 908 174V850A56 56 0 0 1 852 906H250Z' +
           "".join(f"M{320 - 24} {y}a24 24 0 1 0 48 0a24 24 0 1 0 -48 0Z" for y in rows) + '"/>')
rings = svg("".join(f'<rect x="158" y="{y - 20}" width="178" height="40" rx="20"/>' for y in rows))
write("AppIconBook", yellow, NIGHT,
      group("めくれた角", layer("6-fold", small(fold), "FFD6E4")),
      group("シール", layer("5-face", small(face), "54102D", glass=False), layer("4-sticker", small(bubble), ("FF8DB5", "FF5C95"))),
      group("リング", layer("3-rings", rings, "DCDDE3")),
      group("紙", layer("1-page", page, "FFFFFF", "F2F2F7")))

# ホログラム。光の色が斜めに変わるシール。
stops = "".join(f'<stop offset="{o}" stop-color="#{c}"/>' for o, c in ((0, "8FE9FF"), (.25, "B7B4FF"), (.45, "FFB3E3"), (.62, "FFE9A8"), (.8, "A9F5CF"), (1, "8FD0FF")))
foil = bubble.replace("<path", f'<defs><linearGradient id="g" gradientUnits="userSpaceOnUse" x1="230" y1="180" x2="800" y2="800">{stops}</linearGradient></defs><path', 1)
foil = foil.replace("<path d=", '<path fill="url(#g)" d=').replace('stroke="#000"', 'stroke="url(#g)"')
write("AppIconHologram", ("3B3560", "17142B"), ("2A2647", "0E0C1C"),
      group("めくれた角", layer("3-fold", fold, "F4F2FF")),
      group("シール", layer("2-face", face, "221C45", glass=False), layer("1-sticker", foil)))

# 選ぶ画面の見本。システムが描くのと同じ見た目にするため、Icon Composerの道具で書き出す。
developer = pathlib.Path(subprocess.run(["xcode-select", "-p"], check=True, capture_output=True, text=True).stdout.strip())
tool = developer.parent / "Applications/Icon Composer.app/Contents/Executables/ictool"
shutil.rmtree(previews, ignore_errors=True)
info = {"author": "xcode", "version": 1}
previews.mkdir(parents=True)
(previews / "Contents.json").write_text(json.dumps({"info": info}, indent=2) + "\n")
for package in sorted(resources.glob("AppIcon*.icon")):
    target = previews / f"{package.stem}Preview.imageset"
    target.mkdir()
    images = []
    for rendition in ("Default", "Dark"):
        file = f"{rendition.lower()}@3x.png"
        subprocess.run([tool, package, "--export-image", "--output-file", target / file, "--platform", "iOS", "--rendition", rendition,
                        "--width", "72", "--height", "72", "--scale", "3"], check=True, capture_output=True)
        images.append({"idiom": "universal", "scale": "3x", "filename": file} | ({"appearances": [{"appearance": "luminosity", "value": "dark"}]} if rendition == "Dark" else {}))
    (target / "Contents.json").write_text(json.dumps({"images": images, "info": info}, indent=2) + "\n")
