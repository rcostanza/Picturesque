import os, sys
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.transformPen import TransformPen

out_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "branding")
base = TTFont("C:/Windows/Fonts/bahnschrift.ttf")

def instance(wght, wdth):
    f = TTFont("C:/Windows/Fonts/bahnschrift.ttf")
    return instantiateVariableFont(f, {"wght": wght, "wdth": wdth})

def text_path(font, text, x, baseline, cap_h, tracking=0.0):
    """Return (svg path d, advance width) with cap height scaled to cap_h px."""
    gs = font.getGlyphSet(); cmap = font.getBestCmap()
    cap = font["OS/2"].sCapHeight
    s = cap_h / cap
    pen = SVGPathPen(gs)
    cx = 0
    for ch in text:
        g = cmap[ord(ch)]
        tp = TransformPen(pen, (s, 0, 0, -s, x + cx * s, baseline))
        gs[g].draw(tp)
        cx += gs[g].width + tracking * cap
    return pen.getCommands(), cx * s

# ---- palette: 8BitDo Pro 3 Purple Edition (GameCube-indigo violet) ----
P_HI   = "#6c58cc"   # badge top
P_BASE = "#5643b0"   # badge body
P_LO   = "#4a389c"   # badge bottom
SH_1   = "#3f2f8a"   # letter long shadow (near)
SH_2   = "#33257a"   # letter long shadow (far)
DEEP   = "#2a1e66"   # dark text for light backgrounds

# ---- badge (0..320 square), chamfered top-left & bottom-right ----
B = 320
badge = f"M56,0 H304 Q320,0 320,16 V264 L264,320 H16 Q0,320 0,304 V56 Z"

# ---- chamfered "P" monogram ----
outer = [(118,58),(214,58),(262,106),(262,156),(214,204),(132,204),(132,262),(76,262),(76,100)]
hole  = [(132,110),(196,110),(206,120),(206,142),(196,152),(132,152)]
def poly(pts): return "M" + " L".join(f"{x},{y}" for x,y in pts) + " Z"
letter = poly(outer) + " " + poly(hole)

def extrude(pts, dx, dy):
    quads = []
    n = len(pts)
    for i in range(n):
        (x1,y1),(x2,y2) = pts[i], pts[(i+1)%n]
        quads.append(poly([(x1,y1),(x2,y2),(x2+dx,y2+dy),(x1+dx,y1+dy)]))
    quads.append(poly([(x+dx,y+dy) for x,y in pts]))
    return "".join(f'<path d="{q}"/>' for q in quads)
L = 400
shadow = extrude(outer, L, L)

def badge_svg(ox=0, oy=0, ident=""):
    return f'''<g transform="translate({ox},{oy})">
  <defs>
    <clipPath id="clip{ident}"><path d="{badge}"/></clipPath>
    <linearGradient id="bg{ident}" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{P_HI}"/><stop offset="0.55" stop-color="{P_BASE}"/><stop offset="1" stop-color="{P_LO}"/>
    </linearGradient>
    <linearGradient id="sh{ident}" gradientUnits="userSpaceOnUse" x1="100" y1="100" x2="320" y2="320">
      <stop offset="0" stop-color="{SH_1}"/><stop offset="1" stop-color="{SH_2}"/>
    </linearGradient>
  </defs>
  <path d="{badge}" fill="url(#bg{ident})"/>
  <g clip-path="url(#clip{ident})">
    <path d="M0,170 L170,0 L0,0 Z" fill="#ffffff" opacity="0.06"/>
    <g fill="url(#sh{ident})">{shadow}</g>
  </g>
  <path d="{letter}" fill="#ffffff" fill-rule="evenodd" stroke="#ffffff" stroke-width="6" stroke-linejoin="round"/>
</g>'''

# ---- wordmark ----
f1 = instance(600, 75)
f2 = instance(350, 75)
d1, w1 = text_path(f1, "Picturesque", 0, 0, 1, 0.0)  # measure
cap1 = 150
d1, w1 = text_path(f1, "Picturesque", 360, 28 + cap1, cap1)
# second line: fit to same width
_, wtest = text_path(f2, "Game Launcher", 0, 0, 1, 0.08)
cap2 = w1 / wtest
cap2 = min(cap2, 105)
d2, w2 = text_path(f2, "Game Launcher", 360, 320 - 8, cap2, 0.08)
W = int(360 + max(w1, w2) + 8)

def logo(text_fill, bg=None, name="logo"):
    bgrect = f'<rect x="-40" y="-40" width="{W+80}" height="{B+80}" fill="{bg}"/>' if bg else ""
    vb = f"-40 -40 {W+80} {B+80}" if bg else f"0 0 {W} {B}"
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="{vb}" width="{W+(80 if bg else 0)}" height="{B+(80 if bg else 0)}">
{bgrect}
{badge_svg()}
<path d="{d1}" fill="{text_fill}"/>
<path d="{d2}" fill="{text_fill}"/>
</svg>
'''
    open(f"{out_dir}/{name}.svg", "w").write(svg)

logo("#ffffff", None, "picturesque_logo")
logo(DEEP, None, "picturesque_logo_light")
open(f"{out_dir}/picturesque_badge.svg","w").write(
    f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {B} {B}" width="{B}" height="{B}">\n{badge_svg()}\n</svg>\n')
print("ok", W, cap2)

# ---- app icons ----
# icon.svg (project icon -> Windows .exe, Linux window, Android legacy icon): the badge.
# Android adaptive icon: launcher masks a 432px square to a circle/squircle, keeping
# the central 288px safe; so the badge shape goes away and the purple becomes background.
import os
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
def write(rel, s):
    with open(os.path.join(root, rel), "w") as f: f.write(s)

badge_icon = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {B} {B}" width="256" height="256">\n'
              f'{badge_svg()}\n</svg>\n')
write("icon.svg", badge_icon)

A = 432
k = 0.92                                   # P scale, keeps it inside the safe circle
cx, cy = (76 + 262) / 2, (58 + 262) / 2    # P centre in badge units
tf = f"translate({A/2},{A/2}) scale({k}) translate({-cx},{-cy})"
write("branding/android_icon_background.svg", f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {A} {A}" width="{A}" height="{A}">
  <defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="{P_HI}"/><stop offset="0.55" stop-color="{P_BASE}"/><stop offset="1" stop-color="{P_LO}"/>
  </linearGradient></defs>
  <rect width="{A}" height="{A}" fill="url(#bg)"/>
  <path d="M0,230 L230,0 L0,0 Z" fill="#ffffff" opacity="0.06"/>
</svg>
''')
write("branding/android_icon_foreground.svg", f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {A} {A}" width="{A}" height="{A}">
  <defs>
    <clipPath id="c"><rect width="{A}" height="{A}"/></clipPath>
    <linearGradient id="sh" gradientUnits="userSpaceOnUse" x1="100" y1="100" x2="420" y2="420">
      <stop offset="0" stop-color="{SH_1}"/><stop offset="1" stop-color="{SH_2}"/>
    </linearGradient>
  </defs>
  <g clip-path="url(#c)"><g transform="{tf}">
    <g fill="url(#sh)">{shadow}</g>
    <path d="{letter}" fill="#ffffff" fill-rule="evenodd" stroke="#ffffff" stroke-width="6" stroke-linejoin="round"/>
  </g></g>
</svg>
''')
print("icons written")
# Android 13+ themed icon: the launcher tints this silhouette, so just the P, no shadow.
write("branding/android_icon_monochrome.svg", f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {A} {A}" width="{A}" height="{A}">
  <g transform="{tf}"><path d="{letter}" fill="#ffffff" fill-rule="evenodd" stroke="#ffffff" stroke-width="6" stroke-linejoin="round"/></g>
</svg>
''')
