"""Regenerate SkyRing's icon bitmap atlases (pure Python + Pillow, 16x box-filtered).

Generates three crisp 2-bit antialiased Garmin BMFont atlases in Connect IQ's native
8-bit grayscale white-on-black format (`mode="L"`, `alphaChnl=1`, zero RGBA-alpha
thresholding or Lanczos sinc ringing):
  - icons34 (34x34): Outer Sky Ring weather/sun condition glyphs (+21.5% larger)
  - icons22 (28x28): Dashboard metric icons incl. 2-layer white+red thermometer
  - icons16 (26x26): Horizon sunrise/sunset and top solar-noon icons (+18% larger)

Why white-on-black `L` + `.reduce(16)` box filter matters for Garmin `monkeyc`:
  - Garmin's BMFont compiler (`antialias="true"`) uses RGB luminance for 2-bit AA
    shades (`0..3`) and treats ANY non-zero PNG alpha (`A >= 1`) with `RGB=(255,255,255)`
    as 100% opaque (`3`). Combining `RGBA=(255,255,255,A)` with `LANCZOS` resampling
    amplified `1/255` sinc lobes into solid 100%-bright concentric halo rings.
  - Using integer box downsampling (`.reduce(16)`) + 8-bit grayscale `L` (`0=transparent`
    to `255=opaque`, matching Garmin SDK's `Analog/blackdiamond` sample) eliminates all
    ringing and gives true 4-level hardware antialiasing (`0%, 33%, 67%, 100%`).
"""
import math
import os
import re
from pathlib import Path
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
OUT = HERE.parent / "resources" / "fonts"


def _arc_pts(x1, y1, rx, ry, phi_deg, fa, fs, x2, y2, steps=48):
    if abs(x1 - x2) < 1e-6 and abs(y1 - y2) < 1e-6:
        return []
    rx, ry = abs(rx), abs(ry)
    if rx < 1e-6 or ry < 1e-6:
        return [(x2, y2)]
    phi = math.radians(phi_deg)
    cp, sp = math.cos(phi), math.sin(phi)
    dx2, dy2 = (x1 - x2) / 2.0, (y1 - y2) / 2.0
    x1p = cp * dx2 + sp * dy2
    y1p = -sp * dx2 + cp * dy2
    lam = (x1p**2) / (rx**2) + (y1p**2) / (ry**2)
    if lam > 1.0:
        s = math.sqrt(lam)
        rx *= s
        ry *= s
    num = max(0.0, rx**2 * ry**2 - rx**2 * y1p**2 - ry**2 * x1p**2)
    den = rx**2 * y1p**2 + ry**2 * x1p**2
    sq = math.sqrt(num / den) if den > 1e-9 else 0.0
    if bool(fa) == bool(fs):
        sq = -sq
    cxp = sq * rx * y1p / ry
    cyp = -sq * ry * x1p / rx
    cx = cp * cxp - sp * cyp + (x1 + x2) / 2.0
    cy = sp * cxp + cp * cyp + (y1 + y2) / 2.0

    def vang(ux, uy, vx, vy):
        return math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)

    ux, uy = (x1p - cxp) / rx, (y1p - cyp) / ry
    vx, vy = (-x1p - cxp) / rx, (-y1p - cyp) / ry
    t1 = vang(1.0, 0.0, ux, uy)
    dt = vang(ux, uy, vx, vy)
    if not fs and dt > 0:
        dt -= 2 * math.pi
    elif fs and dt < 0:
        dt += 2 * math.pi
    pts = []
    for i in range(1, steps + 1):
        t = t1 + dt * (i / steps)
        xr, yr = rx * math.cos(t), ry * math.sin(t)
        pts.append((cp * xr - sp * yr + cx, sp * xr + cp * yr + cy))
    return pts


def _parse_path(d: str):
    tokens = re.findall(r"[A-Za-z]|[-+]?(?:\d*\.\d+|\d+)", d)
    idx = 0
    subpaths = []
    cur = []
    cx = cy = sx = sy = 0.0
    cmd = None
    while idx < len(tokens):
        if tokens[idx].isalpha():
            cmd = tokens[idx]
            idx += 1
            if cmd in ("Z", "z"):
                if cur:
                    cur.append((sx, sy))
                    subpaths.append((cur, True))
                    cur = []
                cx, cy = sx, sy
                continue
        if cmd == "M":
            x, y = float(tokens[idx]), float(tokens[idx + 1]); idx += 2
            if cur: subpaths.append((cur, False))
            cx, cy = sx, sy = x, y; cur = [(cx, cy)]; cmd = "L"
        elif cmd == "m":
            x, y = cx + float(tokens[idx]), cy + float(tokens[idx + 1]); idx += 2
            if cur: subpaths.append((cur, False))
            cx, cy = sx, sy = x, y; cur = [(cx, cy)]; cmd = "l"
        elif cmd == "L":
            cx, cy = float(tokens[idx]), float(tokens[idx + 1]); idx += 2; cur.append((cx, cy))
        elif cmd == "l":
            cx += float(tokens[idx]); cy += float(tokens[idx + 1]); idx += 2; cur.append((cx, cy))
        elif cmd == "H":
            cx = float(tokens[idx]); idx += 1; cur.append((cx, cy))
        elif cmd == "h":
            cx += float(tokens[idx]); idx += 1; cur.append((cx, cy))
        elif cmd == "V":
            cy = float(tokens[idx]); idx += 1; cur.append((cx, cy))
        elif cmd == "v":
            cy += float(tokens[idx]); idx += 1; cur.append((cx, cy))
        elif cmd in ("A", "a"):
            rx, ry = float(tokens[idx]), float(tokens[idx + 1])
            rot = float(tokens[idx + 2])
            fa, fs = int(float(tokens[idx + 3])), int(float(tokens[idx + 4]))
            nx, ny = float(tokens[idx + 5]), float(tokens[idx + 6]); idx += 7
            if cmd == "a": nx += cx; ny += cy
            cur.extend(_arc_pts(cx, cy, rx, ry, rot, fa, fs, nx, ny))
            cx, cy = nx, ny
        elif cmd in ("C", "c"):
            x1, y1 = float(tokens[idx]), float(tokens[idx + 1])
            x2, y2 = float(tokens[idx + 2]), float(tokens[idx + 3])
            nx, ny = float(tokens[idx + 4]), float(tokens[idx + 5]); idx += 6
            if cmd == "c": x1 += cx; y1 += cy; x2 += cx; y2 += cy; nx += cx; ny += cy
            for s in range(1, 25):
                t = s / 24.0; mt = 1.0 - t
                cur.append((mt**3 * cx + 3 * mt**2 * t * x1 + 3 * mt * t**2 * x2 + t**3 * nx,
                            mt**3 * cy + 3 * mt**2 * t * y1 + 3 * mt * t**2 * y2 + t**3 * ny))
            cx, cy = nx, ny
        elif cmd in ("S", "s"):
            x2, y2 = float(tokens[idx]), float(tokens[idx + 1])
            nx, ny = float(tokens[idx + 2]), float(tokens[idx + 3]); idx += 4
            if cmd == "s": x2 += cx; y2 += cy; nx += cx; ny += cy
            x1, y1 = cx, cy
            for s in range(1, 25):
                t = s / 24.0; mt = 1.0 - t
                cur.append((mt**3 * cx + 3 * mt**2 * t * x1 + 3 * mt * t**2 * x2 + t**3 * nx,
                            mt**3 * cy + 3 * mt**2 * t * y1 + 3 * mt * t**2 * y2 + t**3 * ny))
            cx, cy = nx, ny
    if cur:
        subpaths.append((cur, False))
    return subpaths


def svg_icon(body: str, px: int, default_sw: float) -> Image.Image:
    S = 16
    W_hi = px * S
    scale = W_hi / 24.0
    im = Image.new("L", (W_hi, W_hi), 0)
    dr = ImageDraw.Draw(im)

    def stroke_poly(pts_24, sw_24, fill_closed=False):
        pts = [(x * scale, y * scale) for x, y in pts_24]
        if fill_closed and len(pts) >= 3:
            dr.polygon(pts, fill=255)
        if sw_24 <= 0:
            return
        r = (sw_24 * scale) / 2.0
        w_int = max(1, int(round(sw_24 * scale)))
        for i in range(len(pts) - 1):
            dr.line([pts[i], pts[i + 1]], fill=255, width=w_int)
        for x, y in pts:
            dr.ellipse([x - r, y - r, x + r, y + r], fill=255)

    for tag in re.finditer(r"<(circle|rect|path)\b([^>]*)/?>", body):
        kind, attrs = tag.group(1), tag.group(2)
        kv = dict(re.findall(r'(\w[\w-]*)="([^"]+)"', attrs))
        sw = float(kv.get("stroke-width", default_sw))
        is_filled = kv.get("fill") == "#fff"
        if kind == "circle":
            cx_v, cy_v, r_v = float(kv["cx"]) * scale, float(kv["cy"]) * scale, float(kv["r"]) * scale
            if is_filled:
                dr.ellipse([cx_v - r_v, cy_v - r_v, cx_v + r_v, cy_v + r_v], fill=255)
            else:
                ro = r_v + (sw * scale) / 2.0
                ri = max(0.0, r_v - (sw * scale) / 2.0)
                dr.ellipse([cx_v - ro, cy_v - ro, cx_v + ro, cy_v + ro], fill=255)
                if ri > 0:
                    dr.ellipse([cx_v - ri, cy_v - ri, cx_v + ri, cy_v + ri], fill=0)
        elif kind == "rect":
            x_v, y_v = float(kv["x"]) * scale, float(kv["y"]) * scale
            w_v, h_v = float(kv["width"]) * scale, float(kv["height"]) * scale
            rx_v = float(kv.get("rx", 0)) * scale
            if is_filled:
                dr.rounded_rectangle([x_v, y_v, x_v + w_v, y_v + h_v], radius=rx_v, fill=255)
            else:
                dr.rounded_rectangle([x_v, y_v, x_v + w_v, y_v + h_v], radius=rx_v, outline=255, width=int(round(sw * scale)))
        elif kind == "path":
            for pts_24, _ in _parse_path(kv["d"]):
                stroke_poly(pts_24, 0.0 if (is_filled and kv.get("stroke") == "none") else sw, fill_closed=is_filled)

    # Pure 16x16 box filter (.reduce): strictly non-negative kernel, zero sinc ringing!
    return im.reduce(S)


def pack(glyphs, pad=1, maxw=256):
    x = y = rowh = 0
    placed = []
    for g in glyphs:
        w, h = g["img"].size
        if x + w + pad > maxw:
            x = 0; y += rowh + pad; rowh = 0
        placed.append((x, y)); x += w + pad; rowh = max(rowh, h)
    H = y + rowh
    Hp = 8
    while Hp < H:
        Hp *= 2
    return placed, maxw, Hp


def write_fnt(name: str, px: int, icons: dict, sw: float):
    glyphs = [dict(id=ord(ch), img=svg_icon(body, px, sw), xo=0, yo=0, adv=px) for ch, body in icons.items()]
    placed, W, H = pack(glyphs)
    # 8-bit grayscale white-on-black ('L'), matching Garmin's BMFont spec so monkeyc
    # encodes smooth 2-bit antialiasing (0, 1, 2, 3) with zero alpha-halo inflation.
    atlas = Image.new("L", (W, H), 0)
    lines = [
        f'info face="SkyRingIcons" size={px} bold=0 italic=0 charset="" unicode=1 stretchH=100 smooth=1 aa=1 padding=0,0,0,0 spacing=1,1 outline=0',
        f'common lineHeight={px} base={px} scaleW={W} scaleH={H} pages=1 packed=0 alphaChnl=1 redChnl=0 greenChnl=0 blueChnl=0',
        f'page id=0 file="{name}.png"',
        f'chars count={len(glyphs)}'
    ]
    for g, (gx, gy) in zip(glyphs, placed):
        a = g["img"]
        atlas.paste(a, (gx, gy))
        lines.append(f"char id={g['id']} x={gx} y={gy} width={a.size[0]} height={a.size[1]} xoffset={g['xo']} yoffset={g['yo']} xadvance={g['adv']} page=0 chnl=15")
    atlas.save(OUT / f"{name}.png")
    (OUT / f"{name}.fnt").write_text("\n".join(lines) + "\n", encoding="utf-8")


# 34x34 Outer Sky Ring weather/sun condition glyphs (+21.5% larger).
# Compound glyphs (p, q, r, s, t) omit duplicate cloud strokes so silver overlays (g, k)
# composite cleanly without colored edge bleed.
ICONS_RING_34 = {
    '?': '<circle cx="12" cy="12" r="8.5"/><path d="M9.5 9a2.5 2.5 0 0 1 5 0c0 2-2.5 2-2.5 4M12 16.5v.2"/>',
    'c': '<circle cx="12" cy="12" r="4.3"/><path d="M12 2.0v2.8M12 19.2v2.8M2.0 12h2.8M19.2 12h2.8M4.9 4.9l2.0 2.0M17.1 17.1l2.0 2.0M4.9 19.1l2.0-2.0M17.1 6.9l2.0-2.0"/>',
    'n': '<path d="M19.5 14.5A8 8 0 1 1 9.5 4.5a6.5 6.5 0 0 0 10 10z"/>',
    'p': '<path d="M8 2.2v1.7M2.2 8H3.9M3.9 3.9l1.2 1.2M12.1 3.9l-1.2 1.2M5.4 10.5A3.4 3.4 0 1 1 11.1 6.8"/>',
    'q': '<path d="M6.4 10.6A4.8 4.8 0 0 1 8.2 2.6a3.9 3.9 0 0 0 4.5 5.4"/>',
    'C': '<path d="M7.0 18.6h9.8a4.3 4.3 0 0 0 .5-8.5 5.7 5.7 0 0 0-10.9 1.3 3.7 3.7 0 0 0 .6 7.2z"/>',
    'r': '<path d="M9 17.3l-1.1 3.4M13 17.3l-1.1 3.4M17 17.3l-1.1 3.4"/>',
    's': '<path d="M9 18.5v.1M13 20.5v.1M17 18.5v.1" stroke-width="3.0"/>',
    't': '<path d="M12.6 16.2l-2.0 3.0h2.8l-2.0 3.2"/>',
    'f': '<path d="M4 8h16M6 12h12M4 16h16M7 20h10"/>',
    'w': '<path d="M3 9h11a3 3 0 1 0-3-3M3 15h15a3 3 0 1 1-3 3M3 12h7"/>',
    'g': '<path d="M9.5 20h8a3.5 3.5 0 0 0 .4-7 4.8 4.8 0 0 0-9.1 1.1A3 3 0 0 0 9.5 20z"/>',
    'k': '<path d="M7.2 14.5h9.6a4.2 4.2 0 0 0 .5-8.4 5.6 5.6 0 0 0-10.7 1.3 3.6 3.6 0 0 0 .6 7.1z"/>',
}

# 28x28 Interior Dashboard glyphs incl. two-layer classic White+Red Thermometer ('P' + 'm')
ICONS_DASH_28 = {
    'H': '<path d="M12 20.2s-7.6-4.5-7.6-10.2A4.3 4.3 0 0 1 12 7.3a4.3 4.3 0 0 1 7.6 2.7c0 5.7-7.6 10.2-7.6 10.2z"/>',
    'X': '<path d="M3.5 16a8.5 8.5 0 0 1 17 0"/><path d="M12 16l4.6-5.6"/><circle cx="12" cy="16" r="1.4"/>',
    'S': '<path d="M7.5 3.5c-1.9 0-3 2.2-3 4.8 0 2.1 1 3.5 3 3.5s3-1.4 3-3.5c0-2.6-1.1-4.8-3-4.8zM5.5 15.2c0 1.5.9 2.3 2 2.3s2-.8 2-2.3M16.5 6.5c-1.9 0-3 2.2-3 4.8 0 2.1 1 3.5 3 3.5s3-1.4 3-3.5c0-2.6-1.1-4.8-3-4.8zM14.5 18.2c0 1.5.9 2.3 2 2.3s2-.8 2-2.3"/>',
    'R': '<circle cx="12" cy="13.5" r="7.5"/><path d="M12 9.8v3.9l2.6 1.8M9.5 3h5M12 3v2.5"/>',
    'D': '<path d="M12 3.5c3.2 4.2 5.6 7.2 5.6 10.4a5.6 5.6 0 0 1-11.2 0C6.4 10.7 8.8 7.7 12 3.5z"/>',
    'd': '<path d="M5.5 13.5V4.5a2.5 2.5 0 0 1 5 0v9a4.5 4.5 0 1 1-5 0zM8 7.5v9.0" stroke-width="1.85"/><path d="M18 9.5c2.1 2.8 3.6 4.8 3.6 6.9a3.6 3.6 0 0 1-7.2 0c0-2.1 1.5-4.1 3.6-6.9z" stroke-width="2.0"/>',
    'P': '<path d="M9.5 13.8V4.8a2.5 2.5 0 0 1 5 0v9.0a4.6 4.6 0 1 1-5 0zM16.8 5.5h2.2M16.8 8.8h1.6M16.8 12.1h2.2" stroke-width="1.95"/>',
    'm': '<circle cx="12" cy="17.5" r="2.35" fill="#fff" stroke="none"/><path d="M12 8.2v8.5" stroke-width="2.2"/>',
}

# 26x26 Horizon Sunrise/Sunset & Top Solar-Noon glyphs (+18% larger & clearer)
ICONS_HORIZ_26 = {
    'a': '<path d="M3 19.5h18M12 2.8v6.8M8.8 6.0L12 2.8l3.2 3.2"/>',
    'z': '<path d="M3 19.5h18M12 2.8v6.8M8.8 6.4L12 9.6l3.2-3.2"/>',
    'o': '<path d="M6.8 19.5a5.2 5.2 0 0 1 10.4 0"/>',
    'P': '<path d="M2.5 19.5h19M4.8 19.5a7.2 7.2 0 0 1 14.4 0"/><circle cx="12" cy="6.2" r="3.0"/>',
}


def main():
    os.makedirs(OUT, exist_ok=True)
    write_fnt("icons34", 34, ICONS_RING_34, 2.15)
    write_fnt("icons22", 28, ICONS_DASH_28, 2.15)
    write_fnt("icons16", 26, ICONS_HORIZ_26, 2.2)
    xml = [
        "<fonts>",
        "    <!-- Text uses Garmin native vector fonts; only icon glyphs are bundled. -->",
        '    <font id="F_icons34" filename="icons34.fnt" antialias="true" />',
        '    <font id="F_icons22" filename="icons22.fnt" antialias="true" />',
        '    <font id="F_icons16" filename="icons16.fnt" antialias="true" />',
        "</fonts>",
    ]
    (OUT / "fonts.xml").write_text("\n".join(xml) + "\n", encoding="utf-8")
    print("Generated halo-free 8-bit grayscale BMFont atlases: icons34 (34px), icons22 (28px), icons16 (26px).")


if __name__ == "__main__":
    main()
