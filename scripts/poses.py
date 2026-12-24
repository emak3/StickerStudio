"""写真の頭を乗せるための体と、漫符、ふきだし。

`make-art.py` から呼ぶ。体は 512四方の座標で描き、頭の場所には印だけを置く。印より前に描いたものは頭の後ろ、あとに描いたものは手前になる。
"""
import math, re

I = "4A3230"  # 線の色
LW = 9        # 線の太さ
W, PINK, RED = "FFFFFF", "FFA9BC", "F2485B"


def f(v): return f"{v:.1f}".rstrip("0").rstrip(".")
def st(fill, w=LW, ink=I): return f'fill="#{fill}" stroke="#{ink}" stroke-width="{f(w)}"'
def turn(a, x, y): return f' transform="rotate({f(a)} {f(x)} {f(y)})"' if a else ""
def oe(x, y, rx, ry, c, a=0, w=LW): return f'<ellipse cx="{f(x)}" cy="{f(y)}" rx="{f(rx)}" ry="{f(ry)}" {st(c, w)}{turn(a, x, y)}/>'
def e(x, y, rx, ry, c, a=0): return f'<ellipse cx="{f(x)}" cy="{f(y)}" rx="{f(rx)}" ry="{f(ry)}" fill="#{c}"{turn(a, x, y)}/>'
def op(d, c, w=LW): return f'<path d="{d}" {st(c, w)}/>'
def p(d, c): return f'<path d="{d}" fill="#{c}"/>'
def l(d, c=I, w=LW): return f'<path d="{d}" fill="none" stroke="#{c}" stroke-width="{f(w)}"/>'
def orr(x, y, w, h, rx, c, a=0, s=LW): return f'<rect x="{f(x)}" y="{f(y)}" width="{f(w)}" height="{f(h)}" rx="{f(rx)}" {st(c, s)}{turn(a, x + w / 2, y + h / 2)}/>'
def rr(x, y, w, h, rx, c, a=0): return f'<rect x="{f(x)}" y="{f(y)}" width="{f(w)}" height="{f(h)}" rx="{f(rx)}" fill="#{c}"{turn(a, x + w / 2, y + h / 2)}/>'
def g(tr, *parts): return f'<g transform="{tr}">{"".join(parts)}</g>'
def both(*parts): return "".join(parts) + g("scale(-1 1)", *parts)
def limb(d, c, w=38): return l(d, I, w + LW * 2 - 2) + l(d, c, w)
def heart_path(x, y, s):
    q = lambda *v: " ".join(f((x, y)[i % 2] + k * s) for i, k in enumerate(v))
    return f"M{q(0, .85)} C{q(-.55, .5, -1, .15, -1, -.3)} C{q(-1, -.7, -.72, -.9, -.48, -.9)} C{q(-.25, -.9, -.08, -.78, 0, -.55)} C{q(.08, -.78, .25, -.9, .48, -.9)} C{q(.72, -.9, 1, -.7, 1, -.3)} C{q(1, .15, .55, .5, 0, .85)}Z"


# 漫符と小物
def heart(x, y, s, c="FF6F9C", a=0): return g(f"rotate({f(a)} {f(x)} {f(y)})", op(heart_path(x, y, s), c, 7), e(x - s * .45, y - s * .42, s * .18, s * .12, W, -30))
def spark(x, y, s, c="FFD23C"):
    k = .16 * s
    return op(f"M{f(x)} {f(y - s)} Q{f(x + k)} {f(y - k)} {f(x + s)} {f(y)} Q{f(x + k)} {f(y + k)} {f(x)} {f(y + s)} Q{f(x - k)} {f(y + k)} {f(x - s)} {f(y)} Q{f(x - k)} {f(y - k)} {f(x)} {f(y - s)}Z", c, 6)
def sweat(x, y, s, a=0): return g(f"rotate({f(a)} {f(x)} {f(y)})", op(f"M{f(x)} {f(y - s * 1.6)} C{f(x + s * .5)} {f(y - s * .7)} {f(x + s * 1.5)} {f(y + s)} {f(x)} {f(y + s)} C{f(x - s * 1.5)} {f(y + s)} {f(x - s * .5)} {f(y - s * .7)} {f(x)} {f(y - s * 1.6)}Z", "8FD6FF", 6))
def anger(x, y, s, a=0):
    d = "".join(l(f"M{f(x + i * s * .28)} {f(y + j * s)} Q{f(x + i * s * .3)} {f(y + j * s * .3)} {f(x + i * s)} {f(y + j * s * .28)}", "F0384A", s * .24) for i in (-1, 1) for j in (-1, 1))
    return g(f"rotate({f(a)} {f(x)} {f(y)})", d)
def zzz(x, y, s=1, c="5B7FD6"): return "".join(l(f"M{f(x + u * s)} {f(y + v * s)} L{f(x + (u + k) * s)} {f(y + v * s)} L{f(x + u * s)} {f(y + (v + k) * s)} L{f(x + (u + k) * s)} {f(y + (v + k) * s)}", c, k * s * .24) for u, v, k in ((0, 0, 24), (34, -44, 34), (80, -104, 46)))
def gloom(x, y, n=5, h=70, d=24, c="6F7FB8"): return "".join(l(f"M{f(x + i * d)} {f(y)} L{f(x + i * d)} {f(y + h - abs(i - n // 2) * 12)}", c, 9) for i in range(n))
def note(x, y, s=1, c="FF8F2E", a=0): return g(f"rotate({f(a)} {f(x)} {f(y)})", l(f"M{f(x + 12 * s)} {f(y)} L{f(x + 12 * s)} {f(y - 56 * s)} Q{f(x + 34 * s)} {f(y - 50 * s)} {f(x + 38 * s)} {f(y - 26 * s)}", c, 9 * s), e(x, y, 15 * s, 11 * s, c, -18))
def mark(x, y, s=1, c="F0384A", a=0): return g(f"rotate({f(a)} {f(x)} {f(y)})", l(f"M{f(x)} {f(y - 52 * s)} L{f(x)} {f(y)}", I, 30 * s), l(f"M{f(x)} {f(y + 34 * s)} L{f(x)} {f(y + 35 * s)}", I, 30 * s), l(f"M{f(x)} {f(y - 52 * s)} L{f(x)} {f(y)}", c, 18 * s), l(f"M{f(x)} {f(y + 34 * s)} L{f(x)} {f(y + 35 * s)}", c, 18 * s))
def ask(x, y, s=1, c="3E8BFA", a=0):
    d = f"M{f(x - 26 * s)} {f(y - 40 * s)} C{f(x - 26 * s)} {f(y - 78 * s)} {f(x + 30 * s)} {f(y - 78 * s)} {f(x + 30 * s)} {f(y - 38 * s)} C{f(x + 30 * s)} {f(y - 12 * s)} {f(x)} {f(y - 14 * s)} {f(x)} {f(y + 10 * s)}"
    dot = f"M{f(x)} {f(y + 42 * s)} L{f(x)} {f(y + 43 * s)}"
    return g(f"rotate({f(a)} {f(x)} {f(y)})", l(d, I, 30 * s), l(dot, I, 30 * s), l(d, c, 18 * s), l(dot, c, 18 * s))
def puff(x, y, s, c=W, a=0): return g(f"rotate({f(a)} {f(x)} {f(y)})", op(f"M{f(x - s)} {f(y)} Q{f(x - s * .9)} {f(y - s * .8)} {f(x - s * .2)} {f(y - s * .6)} Q{f(x + s * .5)} {f(y - s)} {f(x + s * .8)} {f(y - s * .2)} Q{f(x + s * 1.2)} {f(y + s * .5)} {f(x + s * .4)} {f(y + s * .6)} Q{f(x - s * .3)} {f(y + s)} {f(x - s)} {f(y)}Z", c, 7))
def rays(x, y, r1, r2, angles, c="FFB52E", w=10):
    import math
    return "".join(l(f"M{f(x + math.cos(math.radians(a)) * r1)} {f(y + math.sin(math.radians(a)) * r1)} L{f(x + math.cos(math.radians(a)) * r2)} {f(y + math.sin(math.radians(a)) * r2)}", c, w) for a in angles)
def flower(x, y, s, c="FFB3CF", m="FFD23C"):
    import math
    return "".join(oe(x + math.cos(math.radians(i * 72 - 90)) * s * .62, y + math.sin(math.radians(i * 72 - 90)) * s * .62, s * .46, s * .46, c, 0, 6) for i in range(5)) + "".join(e(x + math.cos(math.radians(i * 72 - 90)) * s * .5, y + math.sin(math.radians(i * 72 - 90)) * s * .5, s * .4, s * .4, c) for i in range(5)) + oe(x, y, s * .3, s * .3, m, 0, 5)
def confetti(points): return "".join(rr(x, y, 20, 11, 4, c, a) for x, y, c, a in points)

# 体。服と手の色は、アプリで写真と好みに合わせて置き換える（`StickerPalette`）。
SHIRT, SKIN = "6FB4F1", "FFE4D1"
PANTS, SHOES = "4E6A94", "F4F6FA"
HEAD = "<!--head-->"

def torso():
    neck = op("M232 250 L280 250 L284 296 Q256 312 228 296Z", SKIN)
    return neck + op("M208 284 Q232 300 256 300 Q280 300 304 284 Q324 330 330 372 Q332 436 256 436 Q180 436 182 372 Q188 330 208 284Z", SHIRT) + p("M187 392 Q256 408 325 392 Q316 431 256 431 Q196 431 187 392Z", PANTS)

# 手足。左側の形で書き、右は裏返す。
ARMS = {
    "down": "M200 318 Q168 344 172 382", "up": "M200 316 Q134 304 104 246", "high": "M200 312 Q110 292 88 196", "out": "M200 318 Q150 336 106 326", "hip": "M200 318 Q128 338 186 376",
    "cheek": "M196 336 Q138 330 150 262", "mouth": "M196 334 Q170 304 216 284", "chin": "M196 336 Q186 366 236 300", "front": "M196 330 Q172 380 230 372", "pray": "M196 336 Q196 372 244 326",
    "ring": "M200 312 Q66 250 104 116 Q130 62 214 48", "cross": "M196 334 Q206 366 300 296", "forward": "M196 330 Q160 372 188 396", "salute": "M200 316 Q92 300 130 170", "low": "M200 322 Q150 350 124 392",
}
LEGS = {
    "stand": [("M228 424 L226 448", 0)], "wide": [("M224 420 L200 450", 0)], "jump": [("M222 418 Q196 438 178 420", 0)], "sit": [("M222 414 Q196 440 176 446", 0)], "none": [],
}
def mirror(d): return g("translate(512 0) scale(-1 1)", d)


def figure(L="down", R="down", legs="stand", head=(0, 0, 0), back="", mid="", front="", extra="", lift=0, lean=0):
    """全身。L と R は手の形で、先頭に `<` を付けると頭の後ろに描く。`extra` は、頭の中心を (0, 0) として頭の手前に描く。"""
    def arm(kind, right):
        d = ARMS[kind.lstrip("<")]
        x = d.split(" Q")[0]
        drawn = limb(d, SKIN, 36) + l(f"{x} L188 326", I, 60) + l(f"{x} L188 326", SHIRT, 44)
        return mirror(drawn) if right else drawn
    sides = [(a, r) for a, r in ((L, False), (R, True)) if a]
    behind = "".join(arm(a, r) for a, r in sides if a[0] == "<")
    ahead = "".join(arm(a, r) for a, r in sides if a[0] != "<")
    leg = "".join(limb(d, SHOES, 34) + mirror(limb(d, SHOES, 34)) for d, _ in LEGS[legs])
    body = leg + behind + torso() + mid
    skull = g(f"translate({f(256 + head[0])} {f(192 + head[1])}) rotate({f(head[2])} 0 0)", HEAD, extra)
    # 前に出した手は顔より手前、下げた手は顔より奥。
    low = all(a.lstrip("<") in ("down", "hip", "front", "forward", "low", "out") for a, _ in sides)
    core = body + (ahead + skull if low else skull + ahead)
    if lift or lean: core = g(f"translate(0 {f(-lift)}) rotate({f(lean)} 256 300)", core)
    return back + core + front

def head_at(x, y, a=0, s=1.0, extra=""): return g(f"translate({f(x)} {f(y)}) rotate({f(a)} 0 0) scale({f(s)} {f(s)})", HEAD, extra)
def paw(x, y, a=0, rx=26, ry=22): return oe(x, y, rx, ry, SKIN, a)
def reach(d): return limb(d, SKIN, 36) + l("M312 326 L326 332", I, 60) + l("M312 326 L326 332", SHIRT, 44)


# 小物
def futon():
    return op("M70 330 Q60 470 90 474 L424 474 Q452 470 442 330 Q256 286 70 330Z", "8FC3F5") + p("M74 330 Q256 288 438 330 L440 366 Q256 322 72 366Z", W) + l("M71 368 Q256 324 441 368", I, 7) + "".join(e(x, y, 11, 11, W) for x, y in ((150, 420), (230, 400), (310, 420), (390, 404), (190, 450), (350, 452)))
def tub(): return op("M76 334 L436 334 Q432 462 372 470 L140 470 Q80 462 76 334Z", "FFFFFF") + orr(56, 312, 400, 40, 20, "BFE3FA") + "".join(oe(x, y, s, s, W, 0, 6) for x, y, s in ((120, 306, 26), (164, 300, 20), (392, 304, 28), (346, 302, 18)))
def laptop(): return op("M150 340 L362 340 L376 436 L136 436Z", "D9DEE8") + op("M116 434 L396 434 L404 460 L108 460Z", "B9C1D0") + e(256, 388, 15, 15, "F4F6FA")
def bowl(c="E8574E"): return op("M174 352 Q178 432 230 438 L282 438 Q334 432 338 352Z", c) + op("M176 352 Q200 306 256 306 Q312 306 336 352Z", W) + l("M176 352 L336 352")
def riceball(x, y, s=1): return g(f"translate({f(x)} {f(y)}) scale({f(s)} {f(s)})", op("M0 -46 Q16 -46 30 -20 L52 22 Q58 42 38 44 L-38 44 Q-58 42 -52 22 L-30 -20 Q-16 -46 0 -46Z", W), p("M-20 10 L20 10 L20 40 L-20 40Z", "3A3E3C"))
def mug(x, y, c="FFB347"): return l(f"M{x + 40} {y - 24} Q{x + 78} {y - 20} {x + 70} {y + 10} Q{x + 62} {y + 26} {x + 40} {y + 22}", I, 14) + op(f"M{x - 42} {y - 40} L{x + 42} {y - 40} L{x + 38} {y + 44} L{x - 38} {y + 44}Z", c)
def beer(x, y): return mug(x, y, "FFC93C") + op(f"M{x - 52} {y - 36} Q{x - 58} {y - 70} {x - 24} {y - 66} Q{x} {y - 88} {x + 24} {y - 66} Q{x + 58} {y - 70} {x + 52} {y - 36} Q{x} {y - 22} {x - 52} {y - 36}Z", W)
def phone(x, y, a=0): return orr(x - 27, y - 44, 54, 88, 12, "4E5D78", a) + rr(x - 17, y - 32, 34, 58, 5, "A9DBFF", a)
def gift(x, y): return orr(x - 58, y - 34, 116, 82, 10, "FF9DB8") + rr(x - 11, y - 30, 22, 74, 2, "FFE08A") + orr(x - 66, y - 52, 132, 32, 9, "FF7FA3") + rr(x - 11, y - 48, 22, 24, 2, "FFE08A") + op(f"M{x} {y - 54} Q{x - 52} {y - 100} {x - 44} {y - 60}Z", "FFE08A", 7) + op(f"M{x} {y - 54} Q{x + 52} {y - 100} {x + 44} {y - 60}Z", "FFE08A", 7)
def pompom(x, y, c): return "".join(oe(x + a, y + b, 22, 22, c, 0, 6) for a, b in ((-24, 0), (24, 0), (-13, -23), (13, -23), (-13, 23), (13, 23))) + e(x, y, 28, 28, c)
def fan(x, y): return g(f"rotate(14 {x} {y})", l(f"M{x} {y + 34} L{x} {y + 84}", I, 22) + l(f"M{x} {y + 34} L{x} {y + 84}", "E9C79F", 9) + oe(x, y, 50, 50, "BFE8FF") + e(x - 8, y + 4, 13, 13, "FF7F96"))
def cracker(x, y): return g(f"rotate(-32 {x} {y})", op(f"M{x - 38} {y - 30} L{x + 38} {y - 30} L{x} {y + 66}Z", "FF8F2E") + p(f"M{x - 25} {y - 2} L{x + 25} {y - 2} L{x + 17} {y + 18} L{x - 17} {y + 18}Z", "FFE08A"))
def blanket(): return op("M150 262 Q92 420 108 456 L404 456 Q420 420 362 262 Q300 296 256 296 Q212 296 150 262Z", "C9B8F0") + l("M256 296 Q250 380 262 456 M150 390 L186 400 M330 402 L366 390", "8E78C4", 7)
def sign(c="FFE08A"): return orr(126, 330, 260, 128, 18, c)
def flag(x, y, c, flip=1): return l(f"M{x} {y + 70} L{x} {y - 70}", I, 14) + op(f"M{x} {y - 70} L{x + 82 * flip} {y - 48} L{x} {y - 18}Z", c)

def bowl_small(x, y): return g(f"translate({x} {y}) scale(0.55 0.55) translate(-256 -370)", bowl(), l("M210 290 Q198 272 210 256 M256 284 Q244 266 256 250 M302 290 Q290 272 302 256", "B9A79E", 10))



# 顔は写真のままなので、気持ちは体、漫符、目に合わせる小物で伝える。
POSES = [
    ("hi", figure("<up", "down", head=(0, 0, -4), front=rays(100, 240, 46, 66, (150, 190, 230)))),
    ("morning", figure("<high", "<high", "wide", back=rays(256, 200, 214, 246, (-150, -30, 180, 0), "FFB52E", 12) + rays(256, 200, 188, 214, (-126, -54), "FFB52E", 12) + rays(256, 200, 160, 186, (-109, -71), "FFB52E", 12))),
    ("sleep", orr(96, 150, 320, 176, 60, "FFF3DF") + head_at(256, 222) + futon() + zzz(400, 110, .85)),
    ("sleepy", figure("mouth", "down", head=(0, 8, 9), extra=oe(46, 66, 25, 25, "D6F0FF", 0, 6) + e(38, 58, 6, 6, W)) + zzz(410, 100, .7)),
    ("thanks", figure("front", "front", head=(0, 8, 0), front=heart(76, 130, 34, "FF6F9C", -14) + heart(438, 116, 40, "FF9DB8", 14) + heart(436, 300, 24, "FF6F9C", 8))),
    ("love", figure("front", "front", front=heart(256, 380, 62, "FF5C8A") + paw(188, 384) + paw(324, 384))),
    ("hearteyes", figure("cheek", "cheek", front=heart(58, 150, 28, "FF9DB8", -16) + heart(454, 146, 32, "FF6F9C", 14) + heart(436, 60, 20, "FF9DB8", 10))),
    ("shy", figure("cheek", "cheek", head=(0, 4, -6), front=puff(432, 90, 26, "FFD3DE") + puff(462, 136, 16, "FFD3DE"))),
    ("please", figure("pray", "pray", head=(0, -14, 0), front=spark(70, 130, 26) + spark(446, 120, 32) + spark(438, 290, 18))),
    ("sorry", head_at(256, 324) + paw(116, 436, 0, 40, 25) + paw(396, 436, 0, 40, 25) + sweat(84, 236, 20, 18) + sweat(430, 226, 24, -18) + sweat(58, 316, 16, 26)),
    ("ok", figure("<ring", "<ring", head=(0, 30, 0), lift=-14)),
    ("no", figure("cross", "cross", head=(0, -14, 0), front=l("M50 150 L88 188 M88 150 L50 188 M424 150 L462 188 M462 150 L424 188", "F0384A", 13))),
    ("good", figure("hip", None, front=reach("M312 326 Q380 344 404 296") + oe(408, 270, 32, 28, SKIN) + limb("M398 256 L396 218", SKIN, 20) + e(406, 268, 24, 20, SKIN) + spark(450, 170, 26))),
    ("yay", figure("<high", "<high", "jump", lift=26, back=confetti(((50, 90, "FF6F9C", 20), (450, 76, "5BB8F5", -24), (44, 320, "FFC93C", 50), (454, 320, "7BCB6B", 12), (110, 40, "7BCB6B", -30), (400, 34, "FFC93C", 34))) + l("M186 474 L226 474 M286 474 L326 474", "B9C1D0", 9))),
    ("clap", figure(None, None, front=limb("M196 336 Q176 374 238 360", SKIN, 36) + limb("M316 336 Q336 374 274 360", SKIN, 36) + l("M200 330 L192 344 M312 330 L320 344", I, 58) + l("M200 330 L192 344 M312 330 L320 344", SHIRT, 42) + rays(256, 352, 92, 118, (150, 170, 30, 10), "FFB52E", 11))),
    ("laugh", figure("front", "out", "wide", head=(-6, 4, -12), front=sweat(78, 158, 17, 40) + sweat(424, 122, 17, -40) + l("M66 300 L92 306 M60 336 L88 332 M430 264 L454 252 M436 226 L462 222", "FFB52E", 10))),
    ("cry", figure("low", "low", "sit", front=e(140, 466, 46, 12, "8FD6FF") + e(372, 466, 46, 12, "8FD6FF"))),
    ("sad", figure("low", "low", "sit", head=(0, 14, 6), front=gloom(360, 34, 5, 66) + puff(86, 268, 20, "E8ECF6"))),
    ("angry", figure("hip", "hip", "wide", front=anger(424, 78, 36, 10) + puff(76, 116, 30, W) + puff(48, 160, 18, W))),
    ("sulk", figure("front", "front", head=(-4, 0, -10), front=anger(434, 110, 28) + puff(62, 210, 22, W))),
    ("shock", figure("cheek", "cheek", extra="".join(l(f"M{x} -112 L{x} {-112 + h}", "6F7FB8", 7) for x, h in ((-52, 40), (-26, 50), (0, 54), (26, 50), (52, 40))), front=l("M42 120 L86 160 L60 176 L100 214", "6F7FB8", 12) + l("M470 120 L426 160 L452 176 L412 214", "6F7FB8", 12))),
    ("surprise", figure("<up", "<up", "wide", lift=8, front=mark(60, 110, .9, "F0384A", -14) + mark(452, 110, .9, "F0384A", 14))),
    ("think", figure("chin", "front", head=(0, -6, 7), front=ask(446, 100, .95, "3E8BFA", 10) + "".join(oe(x, y, s, s, W, 0, 6) for x, y, s in ((412, 190, 9), (396, 214, 6))))),
    ("question", figure("down", "out", head=(0, 0, 14), front=ask(66, 120, 1.0, "FF8F2E", -14))),
    ("salute", figure("salute", "down", front=spark(56, 110, 24) + rays(130, 168, 48, 66, (180, 210, 240)))),
    ("point", figure("hip", None, front=reach("M312 326 Q380 330 424 280") + limb("M424 280 L444 252", SKIN, 18) + rays(452, 236, 28, 50, (-100, -50, 0)))),
    ("run", figure("out", "low", "jump", lean=10, front=l("M34 240 L80 240 M22 300 L88 300 M40 360 L96 360", "9DB3D6", 12) + puff(96, 440, 28, "E8ECF6") + puff(52, 454, 18, "E8ECF6") + sweat(120, 80, 18, 40))),
    ("work", figure(None, None, "none", front=laptop() + paw(118, 436, 0, 32, 23) + paw(394, 436, 0, 32, 23) + sweat(424, 118, 20, -16))),
    ("eat", figure(None, None, front=riceball(256, 380, 1.25) + paw(190, 390) + paw(322, 390) + note(430, 130, 1, "FF8F2E", 10) + note(62, 150, .8, "FF6F9C", -12))),
    ("hungry", figure("front", "front", "sit", head=(0, 6, 0), front=bowl_small(436, 100) + "".join(oe(x, y, s, s, W, 0, 6) for x, y, s in ((392, 190, 8), (404, 166, 11))))),
    ("cheers", figure("hip", None, front=reach("M312 326 Q376 340 402 290") + beer(416, 226) + paw(448, 240, 0, 24, 21) + rays(416, 200, 90, 112, (-110, -80, -50), "FFB52E", 10))),
    ("tea", figure(None, None, "sit", front=mug(250, 372, "8FD0A0") + paw(198, 378) + paw(306, 378) + puff(428, 118, 28, W) + puff(460, 156, 15, W))),
    ("phone", figure("hip", None, head=(0, 0, -5), front=phone(402, 208, 12) + reach("M312 330 Q386 338 408 252") + rays(420, 176, 58, 78, (-60, -30, 0), "5BB8F5", 9))),
    ("cheer", figure("<high", "<high", "wide", front=pompom(76, 170, "FF7FA3") + pompom(436, 170, "FFC93C"))),
    ("bath", head_at(256, 214, extra=op("M-56 -118 Q-52 -156 0 -156 Q52 -156 56 -118 Q0 -104 -56 -118Z", "BFE3FA", 7)) + tub() + paw(172, 322) + paw(340, 322) + l("M62 224 Q46 200 62 178 Q78 156 62 132 M450 224 Q434 200 450 178 Q466 156 450 132", "B9C9DA", 10)),
    ("gift", figure(None, None, front=gift(256, 396) + paw(178, 406) + paw(334, 406) + spark(70, 140, 26) + spark(446, 150, 22))),
    ("party", figure("hip", None, front=reach("M312 326 Q366 344 388 310") + cracker(414, 262) + paw(394, 300, 0, 23, 20) + confetti(((400, 110, "FF6F9C", 30), (450, 90, "FFC93C", -20), (390, 40, "5BB8F5", 40), (470, 160, "7BCB6B", 60), (70, 110, "FFC93C", 20), (50, 190, "5BB8F5", -30), (100, 50, "FF6F9C", 50))) + l("M430 196 Q450 170 434 150", "FF8F2E", 8))),
    ("cold", figure(None, None, "none", front=blanket() + l("M74 160 Q60 176 74 192 Q88 208 74 224 M438 160 Q452 176 438 192 Q424 208 438 224", "7FB6E8", 10) + "".join(l(f"M{x - 15} {y} L{x + 15} {y} M{x - 8} {y - 13} L{x + 8} {y + 13} M{x + 8} {y - 13} L{x - 8} {y + 13}", "7FB6E8", 6) for x, y in ((78, 88), (438, 82), (456, 300))))),
    ("hot", figure("low", None, "sit", head=(0, 6, -6), front=fan(424, 230) + reach("M312 330 Q376 366 414 322") + sweat(96, 106, 20, 16) + sweat(66, 196, 16, 16) + sweat(400, 90, 16, -16))),
    ("tired", oe(330, 382, 128, 68, SHIRT) + limb("M430 410 L462 430", SHOES, 32) + head_at(188, 330, -8) + paw(60, 438, 0, 34, 22) + paw(318, 444, 0, 34, 22) + op("M336 176 Q316 122 356 104 Q402 104 394 152 Q390 184 414 194 Q366 212 336 176Z", "F4F6FC", 7) + e(350, 138, 5, 6, I) + e(374, 138, 5, 6, I) + l("M356 156 Q362 162 368 156", I, 5)),
    ("peek", head_at(256, 268) + op("M36 364 L476 364 L476 452 L36 452Z", "F2C48D") + l("M36 408 L476 408 M150 364 L150 408 M330 364 L330 408 M240 408 L240 452 M410 408 L410 452", "C48F55", 7) + op("M36 364 L476 364 L476 452 L36 452Z", "F2C48D").replace('fill="#F2C48D"', 'fill="none"') + paw(120, 362, 0, 28, 24) + paw(392, 362, 0, 28, 24)),
    ("proud", figure("hip", "hip", "wide", head=(0, -4, -5), front=spark(66, 120, 32) + spark(446, 96, 24) + spark(456, 220, 34))),
    ("dance", figure("<up", "hip", "jump", lean=-7, front=note(56, 120, 1.1, "FF6F9C", -10) + note(432, 120, 1.2, "5BB8F5", 12) + note(444, 330, .9, "FF8F2E", 6))),
    ("flower", figure(None, None, front=l("M256 430 L256 370", "5FAE5B", 12) + flower(256, 356, 40) + flower(206, 376, 32, "FFE08A", "FF8F2E") + flower(306, 376, 32, "C9B8F0") + paw(206, 418) + paw(306, 418) + flower(64, 140, 22) + flower(450, 130, 26, "FFE08A", "FF8F2E"))),
    ("cool", figure("chin", "hip", head=(0, -6, 0), front=spark(436, 100, 34) + spark(66, 170, 22) + l("M50 290 L86 282 M52 326 L88 326", "FFB52E", 10))),
    ("whisper", figure("mouth", "down", head=(0, 0, -6), front=l("M56 250 L82 262 M42 292 L74 292 M56 334 L82 322", "9DB3D6", 10))),
]

# 目に合わせて重ねるもの。両目が (192, 256) と (320, 256) に来る。
FACE = [
    ("fc-hearts", heart(192, 258, 62, "F2487E") + heart(320, 258, 62, "F2487E")),
    ("fc-shades", l("M60 226 L452 226", "23252B", 20) + p("M104 214 L240 214 Q250 306 176 308 Q104 306 104 214Z", "23252B") + p("M272 214 L408 214 Q408 306 336 308 Q262 306 272 214Z", "23252B") + l("M136 238 L168 238 M304 238 L336 238", "6B7180", 14)),
    ("fc-mask", l("M20 250 L492 250", "3F4C8C", 26) + op("M74 214 Q256 176 438 214 Q452 330 340 330 Q286 330 256 296 Q226 330 172 330 Q60 330 74 214Z", "6E7FD0", 10) + l("M136 262 Q176 296 216 262 M296 262 Q336 296 376 262", W, 11)),
    ("fc-tears", "".join(op(f"M{x - 26} 268 L{x + 26} 268 Q{x + 22 + s * 14} 400 {x + s * 26 + 34} 474 Q{x + s * 26} 502 {x + s * 26 - 34} 474 Q{x - 22 + s * 14} 400 {x - 26} 268Z", "8FD6FF", 9) for x, s in ((186, -1), (326, 1)))),
    ("fc-blush", "".join(l(f"M{x + k - 8} 356 L{x + k + 8} 322", "F2557F", 11) for x in (138, 374) for k in (-28, 0, 28))),
    ("fc-spiral", "".join(oe(x, 256, 70, 70, W, 0, 12) + l(f"M{x} 256 C{x + 20} 240 {x + 32} 274 {x} 284 C{x - 40} 288 {x - 42} 226 {x} 216 C{x + 54} 212 {x + 60} 286 {x + 22} 304", I, 10) for x in (180, 332)) + l("M250 250 L262 250", I, 14)),
    ("fc-stars", l("M244 246 L268 246", I, 16) + "".join(op("M" + " L".join(f"{f(x + math.cos(math.radians(k * 36 - 90)) * (84 if k % 2 == 0 else 48))} {f(256 + math.sin(math.radians(k * 36 - 90)) * (84 if k % 2 == 0 else 48))}" for k in range(10)) + "Z", "FFC93C", 12) + e(x - 20, 238, 13, 9, W, -30) for x in (180, 332))),
    ("fc-brows", l("M124 178 L226 214 M388 178 L286 214", I, 26)),
    ("fc-white", "".join(oe(x, 256, 52, 58, W, 0, 11) + e(x, 256, 7, 9, I) for x in (188, 324))),
]
# どのポーズに、どれを重ねるか。
WEAR = {"hearteyes": "hearts", "cool": "shades", "sleep": "mask", "cry": "tears", "shy": "blush", "love": "blush", "thanks": "blush", "tired": "spiral", "party": "stars", "angry": "brows", "no": "brows", "shock": "white"}

# 写真を選ぶ前の見本。ひとりだけ。
MOODS = {"sad": "cry sad sorry cold hungry tired", "angry": "angry no sulk", "shock": "shock surprise hot", "calm": "sleep sleepy bath tea please", "think": "think question work whisper peek"}
def mood_of(id): return next((mood for mood, ids in MOODS.items() if id in ids.split()), "smile")

def sample_head(mood="smile"):
    hair, xs = "4B4038", (-48, 48)
    eyes = "".join(e(x, 4, 11, 14, I) + e(x + 4, -1, 4, 5, W) for x in xs)
    mouth = op("M-26 36 Q0 43 26 36 Q25 68 0 68 Q-25 68 -26 36Z", "A8293A", 7)
    if mood == "sad": eyes, mouth = eyes + l("M-68 -24 L-38 -36 M68 -24 L38 -36", I, 7), l("M-22 58 Q0 38 22 58", I, 8)
    if mood == "angry": eyes, mouth = eyes + l("M-70 -34 L-34 -18 M70 -34 L34 -18", I, 9), l("M-24 56 Q0 38 24 56", I, 8)
    if mood == "shock": eyes, mouth = "".join(oe(x, 2, 19, 21, W, 0, 6) + e(x, 2, 7, 8, I) for x in xs), oe(0, 54, 15, 20, "A8293A", 0, 7)
    if mood == "calm": eyes, mouth = "".join(l(f"M{x - 17} 4 Q{x} 20 {x + 17} 4", I, 8) for x in xs), l("M-16 42 Q0 56 16 42", I, 8)
    if mood == "think": eyes, mouth = "".join(e(x + 4, -2, 11, 14, I) + e(x + 8, -8, 4, 5, W) for x in xs), l("M-14 50 L16 46", I, 8)
    return (both(oe(-130, 10, 18, 22, SKIN)) + oe(0, 0, 132, 106, SKIN)
            + op("M-130 -8 Q-142 -120 -20 -128 Q-6 -146 18 -140 Q6 -130 22 -126 Q144 -118 130 -8 Q108 -26 104 -58 Q84 -34 60 -62 Q34 -30 4 -62 Q-24 -28 -48 -60 Q-74 -30 -98 -54 Q-106 -24 -130 -8Z", hair)
            + "".join(e(x, 32, 21, 13, PINK) for x in (-86, 86)) + eyes + mouth)


def split(drawing):
    """頭の印で前後に分け、頭の場所を求める。戻り値は（後ろ、手前、(x, y, 角度, 大きさ)）。"""
    before, after = drawing.split(HEAD)
    stack = []
    for tag in re.findall(r'<g transform="([^"]*)">|(</g>)', before):
        if tag[1]: stack.pop()
        else: stack.append(tag[0])
    x, y, a, s = 0.0, 0.0, 0.0, 1.0
    for text in reversed(stack):
        for name, values in reversed(re.findall(r"(\w+)\(([^)]*)\)", text)):
            n = [float(v) for v in values.split()]
            if name == "translate": x, y = x + n[0], y + n[1]
            elif name == "scale": x, y, s = x * n[0], y * n[0], s * n[0]
            else:
                r = math.radians(n[0])
                dx, dy = x - n[1], y - n[2]
                x, y, a = n[1] + dx * math.cos(r) - dy * math.sin(r), n[2] + dx * math.sin(r) + dy * math.cos(r), a + n[0]
    return before + "</g>" * len(stack), "".join(f'<g transform="{t}">' for t in stack) + after, (x, y, a, s)

def is_drawn(svg): return re.search(r"<(path|ellipse|rect|circle)", svg) is not None

# 漫符とふきだし。どんな画像にも重ねられる。
def ring_of(items): return "".join(items)
BUB = lambda d: op(d, W, 10)
MARKS = [
    ("mk-anger", "いかりマーク", anger(256, 256, 190)),
    ("mk-sweat", "あせ", op("M256 50 C320 160 420 260 410 350 C400 430 330 466 256 466 C182 466 112 430 102 350 C92 260 192 160 256 50Z", "8FD6FF", 12) + e(186, 350, 26, 44, W, 14)),
    ("mk-sweats", "とびちるあせ", g("scale(1 1)", sweat(150, 220, 58, 34), sweat(268, 150, 72, 10), sweat(392, 240, 58, -20))),
    ("mk-gloom", "どんより", gloom(76, 90, 9, 320, 45)),
    ("mk-zzz", "ぐうぐう", zzz(90, 330, 2.7)),
    ("mk-notes", "ルンルン", note(110, 330, 2.6, "FF6F9C", -10) + note(300, 420, 2.8, "FF8F2E", 8)),
    ("mk-puff", "ためいき", puff(300, 220, 140, W) + puff(120, 400, 52, W)),
    ("mk-steam", "ぷんすか", puff(180, 200, 100, W) + puff(370, 220, 86, W) + puff(276, 380, 66, W)),
    ("mk-spark", "きらり", spark(230, 280, 190) + spark(420, 96, 62)),
    ("mk-sparks", "キラキラたくさん", spark(130, 160, 90) + spark(370, 120, 70) + spark(300, 330, 120) + spark(100, 400, 56) + spark(448, 440, 40)),
    ("mk-hearts", "ハートがとぶ", heart(150, 340, 100, "FF6F9C", -14) + heart(330, 220, 118, "FF9DB8", 12) + heart(200, 120, 58, "FF6F9C", -6)),
    ("mk-ase-heart", "ドキドキハート", heart(256, 262, 150, "FF5C8A") + rays(256, 250, 186, 226, (-160, -140, -40, -20, 160, 20), "FF9DB8", 16)),
    ("mk-surprise", "びっくりせん", rays(256, 420, 130, 300, (-140, -115, -90, -65, -40), "F0384A", 30)),
    ("mk-notice", "ピコーン", rays(110, 420, 120, 330, (-80, -45, -10), "FFB52E", 34)),
    ("mk-exclaim", "びっくり！", mark(256, 260, 3.4)),
    ("mk-ask", "はてな？", ask(256, 280, 3)),
    ("mk-dizzy", "ぐるぐる", l("M256 256 C300 230 322 296 262 316 C180 330 168 212 252 188 C360 166 412 300 330 382 C230 460 90 380 96 250 C104 140 190 80 290 84", "8E78C4", 24)),
    ("mk-soul", "たましい", op("M190 420 Q90 330 130 190 Q170 70 280 84 Q400 100 392 230 Q384 310 330 330 Q300 350 340 420 Q250 460 190 420Z", "F4F6FC", 12) + e(212, 220, 16, 20, I) + e(300, 220, 16, 20, I) + l("M232 282 Q256 304 280 282", I, 12)),
    ("mk-blush", "ほっぺ", "".join(e(x, 256, 96, 62, "FF9DB0") + "".join(l(f"M{x + k - 14} 286 L{x + k + 14} 226", "E2506F", 14) for k in (-46, 0, 46)) for x in (130, 382))),
    ("mk-tears", "なみだ", "".join(op(f"M{x - 34} 60 L{x + 34} 60 Q{x + 24} 250 {x + 44} 380 Q{x + 50} 446 {x} 446 Q{x - 50} 446 {x - 44} 380 Q{x - 24} 250 {x - 34} 60Z", "8FD6FF", 10) for x in (140, 372))),
    ("mk-shock", "ガビーン", l("M60 110 L200 200 L110 240 L250 330 L170 360 L300 450", "6F7FB8", 30) + l("M300 60 L400 170 L330 200 L450 330", "6F7FB8", 30)),
    ("mk-wind", "ひゅ〜", l("M50 190 L330 190 Q410 190 404 130 Q390 80 340 104 M50 270 L420 270 Q480 276 470 334 Q450 380 400 352 M50 350 L260 350 Q320 356 310 404 Q292 436 256 416", "9DB3D6", 24)),
    ("mk-flowers", "おはながとぶ", flower(150, 170, 100) + flower(370, 230, 82, "FFE08A", "FF8F2E") + flower(200, 390, 76, "C9B8F0")),
    ("mk-snow", "こごえる", "".join(g(f"translate({x} {y}) scale({s} {s})", "".join(l(f"M0 -50 L0 50 M-14 -40 L0 -26 L14 -40 M-14 40 L0 26 L14 40", "7FB6E8", 10).join(("", "")) if a == 0 else g(f"rotate({a} 0 0)", l("M0 -50 L0 50 M-14 -40 L0 -26 L14 -40 M-14 40 L0 26 L14 40", "7FB6E8", 10)) for a in (0, 60, 120))) for x, y, s in ((160, 170, 2), (370, 270, 1.7), (190, 400, 1.3)))),
    ("mk-fire", "もえる", op("M256 50 C310 150 420 200 410 330 C404 430 330 470 256 470 C180 470 104 430 102 330 C100 250 160 230 170 160 C210 180 226 210 226 240 C262 190 270 120 256 50Z", "FF7A3C", 12) + op("M256 270 C290 320 330 340 326 390 C322 440 290 456 256 456 C222 456 190 440 186 390 C184 350 220 330 256 270Z", "FFD23C", 9)),
    ("mk-medal", "はなまるハンコ", oe(256, 256, 196, 196, "FFF4F4", 0, 1).replace(f'stroke="#{I}"', 'stroke="#F0384A"').replace('stroke-width="1"', 'stroke-width="16"') + "".join(g(f"rotate({i * 60} 256 256)", l("M206 150 Q256 60 306 150", "F0384A", 16)) for i in range(6)) + l("M256 256 Q290 236 296 270 Q290 316 240 304 Q196 280 214 226 Q246 180 306 204", "F0384A", 16)),
    ("bb-round", "まるいふきだし", BUB("M256 60 C410 60 480 130 480 216 C480 310 390 372 270 374 L176 460 L184 366 C84 344 32 286 32 216 C32 130 102 60 256 60Z")),
    ("bb-square", "しかくいふきだし", BUB("M86 76 L426 76 Q474 76 474 124 L474 316 Q474 364 426 364 L250 364 L170 456 L172 364 L86 364 Q38 364 38 316 L38 124 Q38 76 86 76Z")),
    ("bb-cloud", "もくもくふきだし", BUB("M130 330 Q40 330 44 250 Q30 170 112 160 Q130 76 220 96 Q290 40 354 100 Q450 90 450 180 Q500 250 440 300 Q400 370 320 344 Q230 396 130 330Z") + oe(130, 406, 27, 23, W) + oe(80, 454, 15, 13, W)),
    ("bb-spiky", "さけびのふきだし", BUB("M256 40 L300 118 L386 66 L376 150 L480 148 L412 222 L484 288 L384 296 L400 386 L310 340 L262 460 L222 344 L116 392 L136 300 L30 296 L102 224 L32 150 L136 152 L124 66 L212 118Z")),
    ("bb-heart", "ハートのふきだし", BUB(heart_path(256, 250, 206))),
    ("bb-wave", "なみだごえのふきだし", BUB("M70 110 Q110 70 150 96 Q200 60 250 92 Q300 58 350 94 Q410 72 440 116 Q490 160 456 210 Q488 260 446 306 Q410 354 356 332 Q300 366 262 336 L186 440 L184 334 Q130 358 92 322 Q34 300 58 246 Q20 200 52 158 Q46 126 70 110Z")),
    ("bb-label", "ふだ", op("M60 180 L400 120 L460 200 L420 330 L80 390Z", "FFE08A", 10) + oe(404, 210, 17, 17, W)),
    ("bb-ribbon", "リボンのおび", op("M30 210 L130 210 L130 340 L30 340 L70 275Z", "D9405F", 10) + op("M482 210 L382 210 L382 340 L482 340 L442 275Z", "D9405F", 10) + op("M90 170 L422 170 L422 300 L90 300Z", "FF6F86", 10)),
    ("bb-board", "プラカード", l("M256 330 L256 470", I, 40) + l("M256 330 L256 470", "E0A868", 24) + orr(56, 70, 400, 260, 26, W, 0, 10)),
    ("bb-memo", "メモ", op("M90 80 L422 80 L422 340 L330 432 L90 432Z", "FFF3A8", 10) + op("M422 340 L330 340 L330 432Z", "FFE08A", 10)),
]

# 写真の四隅を飾る。真ん中は空けておく。
FRAMES = [
    ("fx-hearts", "ハートのかざり", heart(82, 96, 60, "FF6F9C", -14) + heart(420, 92, 68, "FF9DB8", 14) + heart(456, 236, 36, "FF6F9C", 8) + heart(52, 236, 32, "FF9DB8", -8) + heart(176, 48, 28, "FF9DB8")),
    ("fx-sparks", "キラキラのかざり", spark(82, 92, 64) + spark(424, 100, 72) + spark(460, 246, 36) + spark(50, 230, 36) + spark(330, 46, 28)),
    ("fx-anger", "いかりのかざり", anger(410, 98, 70, 8) + puff(86, 100, 58, W) + puff(50, 190, 28, W)),
    ("fx-sweat", "あせのかざり", sweat(76, 140, 44, 34) + sweat(160, 72, 32, 16) + sweat(430, 130, 48, -28) + sweat(466, 250, 28, -20)),
    ("fx-gloom", "どんよりのかざり", gloom(330, 26, 6, 84, 25) + puff(56, 210, 32, "E8ECF6")),
    ("fx-zzz", "ぐうぐうのかざり", zzz(338, 168, 1.15)),
    ("fx-notes", "ルンルンのかざり", note(56, 150, 1.9, "FF6F9C", -12) + note(390, 140, 2.1, "5BB8F5", 12) + note(438, 290, 1.4, "FF8F2E", 6)),
    ("fx-ask", "はてなのかざり", ask(424, 138, 1.4, "3E8BFA", 12) + ask(74, 150, 1.2, "FF8F2E", -14)),
    ("fx-exclaim", "びっくりのかざり", mark(74, 140, 1.7, "F0384A", -14) + mark(438, 140, 1.7, "F0384A", 14)),
    ("fx-flowers", "おはなのかざり", flower(82, 92, 62) + flower(424, 96, 68, "FFE08A", "FF8F2E") + flower(456, 256, 36, "C9B8F0") + flower(52, 244, 36, "FFFFFF")),
    ("fx-party", "かみふぶきのかざり", "".join(g(f"translate({x} {y}) rotate({a} 0 0) scale(1.9 1.9)", rr(-10, -5.5, 20, 11, 4, k)) for x, y, k, a in ((60, 70, "FF6F9C", 20), (430, 60, "5BB8F5", -24), (40, 190, "FFC93C", 50), (466, 180, "7BCB6B", 12), (140, 36, "7BCB6B", -30), (346, 34, "FFC93C", 34), (40, 310, "5BB8F5", 10), (470, 300, "FF6F9C", 60), (240, 28, "FF8F2E", 14), (106, 136, "FF8F2E", 70), (396, 134, "FF6F9C", 40)))),
    ("fx-shock", "ガーンのかざり", l("M36 70 L104 136 L62 158 L128 236", "6F7FB8", 20) + l("M476 70 L408 136 L450 158 L384 236", "6F7FB8", 20) + gloom(188, 24, 6, 76, 27)),
    ("fx-shine", "あさひのかざり", rays(256, 256, 200, 238, range(-170, 0, 20), "FFB52E", 18)),
    ("fx-dash", "ダッシュのかざり", l("M26 180 L140 180 M22 250 L110 250 M26 320 L134 320", "9DB3D6", 21) + puff(100, 410, 50, "E8ECF6") + puff(40, 440, 24, "E8ECF6")),
    ("fx-snow", "ゆきのかざり", "".join("".join(g(f"translate({x} {y}) rotate({a} 0 0)", l(f"M0 {-s} L0 {s}", "7FB6E8", 13)) for a in (0, 60, 120)) for x, y, s in ((78, 94, 50), (430, 88, 54), (458, 240, 32), (50, 240, 32)))),
    ("fx-steam", "ほかほかのかざり", l("M56 230 Q28 192 56 152 Q84 114 56 76 M456 230 Q428 192 456 152 Q484 114 456 76 M116 130 Q96 106 116 78 M396 130 Q376 106 396 78", "B9C9DA", 18)),
]

def draw(art, group):
    group("effects")
    for id, name, body in MARKS + FRAMES: art(id, name, body)
    group("poses")
    slots = []
    for id, drawing in POSES:
        back, front, slot = split(drawing)
        # 後ろの絵には手前の分も入れておく。これに縁取りを付けると、体と小物の全体がひとつながりに縁取られる。
        art(f"ps-{id}-back", "体", back + front)
        if is_drawn(front): art(f"ps-{id}-front", "手と小物", front)
        slots.append((id, slot, is_drawn(front), WEAR.get(id)))
    for id, body in FACE: art(id, "目の小物", body)
    for mood in ("smile", *MOODS): art("ps-sample" if mood == "smile" else f"ps-sample-{mood}", "見本", g("translate(256 280) scale(1.5 1.5)", sample_head(mood)))
    # 写真テンプレートの見本。言葉に合うポーズの全身を使う。
    for id, drawing in POSES:
        if id in MODELS: art(f"ps-model-{id}", "見本", drawing.replace(HEAD, sample_head(mood_of(id))))
    return slots

MODELS = "hi morning yay clap laugh party cheers eat dance surprise love hearteyes thanks please good point cheer proud cool no angry hot shock cry sad cold run hungry sleepy ok think question work peek gift phone".split()
