"""Genera las animaciones de referencia de cada gesto para la captura sEMG.

Vista lateral del brazo derecho: brazo pegado al cuerpo, codo a 90 grados,
pulgar hacia arriba. Desde afuera se ve el dorso de la mano y el Myo con el
logo en la cara externa del antebrazo, alineado con el dedo medio.

Cada GIF dura lo mismo que la toma (reposo inicial + gesto) mas una breve
vuelta a reposo. La GUI lo reinicia al comenzar la grabacion. Las duraciones
deben coincidir con dataset_config.m.

Uso:  python generar_gifs_gestos.py [carpeta_salida]
Requiere: numpy, pillow y rsvg-convert (librsvg).
"""
import io
import math
import pathlib
import shutil
import subprocess
import sys

import numpy as np
from PIL import Image

# Duraciones (s), iguales a dataset_config.m
RELAX_S = 5.0        # c.relax_duration_s
PRE_RELAX_S = 2.0    # c.pre_relax_s
MOVEMENT_S = 3.0     # c.movement_duration_s
REVERSAL_S = 4.0     # c.reversal_duration_s (mitad por direccion)
RETURN_S = 0.8       # vuelta a reposo antes de repetir el ciclo
TRANSITION_S = 0.5   # duracion del movimiento entre posturas
FPS = 20

W, H = 640, 400      # tamano del GIF; se dibuja al doble y se reduce
NAVY, MUTED = "#14284B", "#5B6678"
PHASES = {"rest": "#2F80D1", "first": "#23965A", "second": "#DB7F12", "back": "#8A94A6"}
SKIN = dict(base="#E8B391", light="#F7D5BA", dark="#BF835F", line="#93583A")
FONT = "Inter, 'DejaVu Sans', sans-serif"



def ease(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def mix(a, b, s):
    out = {}
    for k in a:
        if k == "thumb":
            out[k] = tuple(a[k][i] + (b[k][i] - a[k][i]) * s for i in range(2))
        else:
            out[k] = a[k] + (b[k] - a[k]) * s
    return out


def tint(hexcolor, f):
    c = [int(hexcolor[i:i + 2], 16) for i in (1, 3, 5)]
    c = [max(0, min(255, round(v * f))) for v in c]
    return "#%02X%02X%02X" % tuple(c)


class Svg:
    def __init__(self):
        self.defs, self.body, self.n = [], [], 0

    def uid(self, prefix):
        self.n += 1
        return f"{prefix}{self.n}"

    def add(self, s):
        self.body.append(s)

    def cylinder(self, p0, p1, width, tone=1.0, folded=False, outline=True):
        """Segmento con sombreado cilindrico (degradado perpendicular al eje)."""
        (x0, y0), (x1, y1) = p0, p1
        dx, dy = x1 - x0, y1 - y0
        length = math.hypot(dx, dy) or 1e-3
        nx, ny = -dy / length, dx / length
        h = width / 2
        gid = self.uid("g")
        f = tone * (0.86 if folded else 1.0)
        self.defs.append(
            f'<linearGradient id="{gid}" gradientUnits="userSpaceOnUse" '
            f'x1="{x0 + nx * h:.2f}" y1="{y0 + ny * h:.2f}" '
            f'x2="{x0 - nx * h:.2f}" y2="{y0 - ny * h:.2f}">'
            f'<stop offset="0" stop-color="{tint(SKIN["light"], f)}"/>'
            f'<stop offset="0.35" stop-color="{tint(SKIN["base"], f * 1.03)}"/>'
            f'<stop offset="0.8" stop-color="{tint(SKIN["base"], f * 0.96)}"/>'
            f'<stop offset="1" stop-color="{tint(SKIN["dark"], f)}"/></linearGradient>')
        line = f'x1="{x0:.2f}" y1="{y0:.2f}" x2="{x1:.2f}" y2="{y1:.2f}"'
        if outline:
            self.add(f'<line {line} stroke="{SKIN["line"]}" stroke-opacity="0.55" '
                     f'stroke-width="{width + 1.6:.2f}" stroke-linecap="round"/>')
        self.add(f'<line {line} stroke="url(#{gid})" stroke-width="{width:.2f}" '
                 f'stroke-linecap="round"/>')

    def outline(self, pts, width):
        d = "M" + " L".join(f"{x:.2f},{y:.2f}" for x, y in pts)
        self.add(f'<path d="{d}" fill="none" stroke="{SKIN["line"]}" stroke-opacity="0.55" '
                 f'stroke-width="{width + 1.6:.2f}" stroke-linecap="round" '
                 f'stroke-linejoin="round"/>')

    def text(self, x, y, s, size, color, weight=400, anchor="start"):
        self.add(f'<text x="{x}" y="{y}" font-family="{FONT}" font-size="{size}" '
                 f'font-weight="{weight}" fill="{color}" text-anchor="{anchor}">{s}</text>')

    def render(self):
        return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" '
                f'viewBox="0 0 {W} {H}"><defs>{"".join(self.defs)}</defs>'
                f'{"".join(self.body)}</svg>')


STATIC_DEFS = f"""
<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#F7F9FC"/><stop offset="1" stop-color="#E7ECF3"/></linearGradient>
<linearGradient id="shirt" x1="0" y1="0" x2="1" y2="0">
  <stop offset="0" stop-color="#2F4566"/><stop offset="0.55" stop-color="#46638C"/>
  <stop offset="1" stop-color="#3A557A"/></linearGradient>
<linearGradient id="sleeve" x1="0" y1="0" x2="1" y2="0">
  <stop offset="0" stop-color="#3B5679"/><stop offset="0.45" stop-color="#5677A3"/>
  <stop offset="1" stop-color="#3E5B82"/></linearGradient>
<linearGradient id="upperarm" x1="0" y1="0" x2="1" y2="0">
  <stop offset="0" stop-color="{SKIN['dark']}"/><stop offset="0.4" stop-color="{SKIN['light']}"/>
  <stop offset="0.75" stop-color="{SKIN['base']}"/><stop offset="1" stop-color="{SKIN['dark']}"/></linearGradient>
<linearGradient id="forearm" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="{SKIN['dark']}"/><stop offset="0.22" stop-color="{SKIN['light']}"/>
  <stop offset="0.6" stop-color="{SKIN['base']}"/><stop offset="1" stop-color="{SKIN['dark']}"/></linearGradient>
<radialGradient id="dorsum" cx="0.42" cy="0.38" r="0.75">
  <stop offset="0" stop-color="{SKIN['light']}"/><stop offset="0.65" stop-color="{SKIN['base']}"/>
  <stop offset="1" stop-color="{SKIN['dark']}"/></radialGradient>
<linearGradient id="band" x1="0" y1="0" x2="1" y2="0">
  <stop offset="0" stop-color="#16181C"/><stop offset="0.5" stop-color="#2E333B"/>
  <stop offset="1" stop-color="#16181C"/></linearGradient>
<linearGradient id="pod" x1="0" y1="0" x2="1" y2="0">
  <stop offset="0" stop-color="#262A31"/><stop offset="0.45" stop-color="#4A515D"/>
  <stop offset="1" stop-color="#22262C"/></linearGradient>
<linearGradient id="nail" x1="0" y1="0" x2="1" y2="0">
  <stop offset="0" stop-color="#F3D3C6"/><stop offset="1" stop-color="#E6B7A6"/></linearGradient>
<filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">
  <feGaussianBlur in="SourceAlpha" stdDeviation="5"/><feOffset dx="3" dy="5"/>
  <feComponentTransfer><feFuncA type="linear" slope="0.28"/></feComponentTransfer>
  <feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge></filter>
<filter id="soft" x="-50%" y="-50%" width="200%" height="200%">
  <feGaussianBlur stdDeviation="0.8"/></filter>
<filter id="glow" x="-100%" y="-100%" width="300%" height="300%">
  <feGaussianBlur stdDeviation="3.5"/></filter>
"""

# ---------------------------------------------------------------------------
# Geometria en centimetros (antropometria de un adulto promedio) y una sola
# escala a pixeles, para que brazo, mano y torso queden proporcionados.
# Ejes: x hacia adelante (la persona mira a la derecha), y hacia abajo.
# Origen: articulacion del hombro.
# ---------------------------------------------------------------------------
S = 6.8                   # pixeles por centimetro
OX, OY = 228.0, 101.0     # posicion del hombro en el lienzo
ELBOW = (0.5, 30.0)       # brazo de ~30 cm
WRIST_X = 26.5            # antebrazo de ~26 cm
KNUCKLE_X = 36.0          # palma de ~9.5 cm desde la muneca
MID = 30.0                # eje del antebrazo, del dedo medio y del logo del Myo
MYO_X = 6.5               # parte mas gruesa del antebrazo, cerca del codo
DEPTH = 0.25              # perspectiva leve: lo que se aleja hacia la palma se ve adelante

# Posturas: flexion MCP, PIP, DIP (grados), apertura de dedos (0-1) y pulgar (2 angulos)
POSES = {
    "relax": dict(mcp=24, pip=40, dip=22, spread=0.3, thumb=(-16, 2)),
    "open":  dict(mcp=-4, pip=0, dip=0, spread=1.0, thumb=(-40, -28)),
    "close": dict(mcp=86, pip=104, dip=60, spread=0.0, thumb=(-6, 32)),
}
# Dedos de arriba (indice, junto al pulgar) hacia abajo (menique):
# y base (cm), ancho (cm), falanges (cm), apertura maxima (grados), tono
FINGERS = [
    (27.9, 1.75, (3.9, 2.4, 1.8), -6, 1.00),   # indice
    (29.9, 1.80, (4.3, 2.7, 1.9), -2, 0.98),   # medio
    (31.8, 1.70, (4.0, 2.6, 1.8), 3, 0.95),    # anular
    (33.5, 1.50, (3.2, 1.9, 1.6), 7, 0.92),    # menique
]
THUMB_BASE, THUMB_LEN, THUMB_W = (28.0, 27.3), (4.4, 3.2), 2.1


def P(x, y):
    return OX + x * S, OY + y * S


def path_cm(points, closed=True):
    pts = smooth(points, closed)
    d = "M" + " L".join("%.2f,%.2f" % P(x, y) for x, y in pts)
    return d + (" Z" if closed else "")


def smooth(points, closed=True, n=12):
    """Curva Catmull-Rom que pasa por los puntos (en cm)."""
    p = np.asarray(points, float)
    p = np.vstack([p[-1], p, p[0], p[1]]) if closed else np.vstack([p[0], p, p[-1]])
    out = []
    for i in range(1, len(p) - 2):
        p0, p1, p2, p3 = p[i - 1], p[i], p[i + 1], p[i + 2]
        for t in np.linspace(0, 1, n, endpoint=False):
            out.append(0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    if not closed:
        out.append(p[-2])
    return out


def finger_chain(y, spread_deg, angles, lengths):
    """Vista dorsal con leve perspectiva: la flexion lleva el dedo hacia la palma
    (lejos del observador), se acorta y, al cerrar, se curva por detras."""
    d = (math.cos(math.radians(spread_deg)), math.sin(math.radians(spread_deg)))
    pts, cum, cums = [(KNUCKLE_X - 0.6, y)], 0.0, []
    for a, length in zip(angles, lengths):
        cum += a
        k = length * (math.cos(math.radians(cum)) + DEPTH * math.sin(math.radians(cum)))
        pts.append((pts[-1][0] + d[0] * k, pts[-1][1] + d[1] * k))
        cums.append(cum)
    return pts, cums


def draw_body(s):
    # Cuello y torso de perfil (pecho ~24 cm de profundidad)
    s.add(f'<path d="{path_cm([(-6.5, -9), (1.0, -9), (2.0, -3), (-6.0, -2.5)])}" '
          f'fill="{SKIN["base"]}" stroke="{SKIN["line"]}" stroke-opacity="0.35"/>')
    torso = [(-11.5, 50), (-12.6, 32), (-13.0, 14), (-11.5, 3), (-7, -3.2), (0, -5.6),
             (5.5, -3.2), (9.5, 4), (11.2, 13), (10.6, 24), (9.4, 34), (10.0, 50)]
    s.add(f'<path d="{path_cm(torso)}" fill="url(#shirt)"/>')
    s.add(f'<path d="{path_cm([(9.5, 4), (11.2, 13), (10.6, 24), (9.4, 34)], False)}" '
          'fill="none" stroke="#273A57" stroke-opacity="0.55" stroke-width="2"/>')
    s.add(f'<path d="{path_cm([(-7, -3.2), (-2.5, -2.2), (2.5, -3.4)], False)}" fill="none" '
          'stroke="#2A3F5F" stroke-width="2.5"/>')
    # Brazo pegado al cuerpo y manga corta
    arm = [(-4.6, -1.5), (4.6, -1.5), (4.7, 10), (4.3, 24), (4.2, 30.5), (2.5, 33.6),
           (-1.6, 34.0), (-3.6, 31.5), (-4.0, 24), (-4.5, 10)]
    s.add(f'<g filter="url(#shadow)"><path d="{path_cm(arm)}" fill="url(#upperarm)" '
          f'stroke="{SKIN["line"]}" stroke-opacity="0.35"/>')
    sleeve = [(-5.2, -2.8), (0, -6.2), (5.3, -2.8), (5.6, 11.2), (0, 12.4), (-5.4, 11.2)]
    s.add(f'<path d="{path_cm(sleeve)}" fill="url(#sleeve)"/>')
    s.add(f'<path d="{path_cm([(-5.4, 11.2), (0, 12.4), (5.6, 11.2)], False)}" fill="none" '
          'stroke="#2C4364" stroke-width="2"/></g>')


def forearm_edges(x):
    """Bordes superior e inferior del antebrazo (cm): 8.6 cm cerca del codo, 5.6 en la muneca."""
    t = min(max((x - 0.5) / (WRIST_X - 0.5), 0), 1)
    bulge = 0.5 * math.exp(-((x - 6) / 6) ** 2)
    half = 4.3 - 1.5 * t + bulge
    return MID - half, MID + half


def draw_forearm(s, activity):
    xs = np.linspace(-0.5, WRIST_X + 0.6, 12)
    top = [(x, forearm_edges(x)[0]) for x in xs]
    bot = [(x, forearm_edges(x)[1]) for x in xs[::-1]]
    pts = top + bot + [(-3.4, MID + 2.5), (-3.6, MID - 2.0)]
    s.add(f'<g filter="url(#shadow)"><path d="{path_cm(pts)}" fill="url(#forearm)" '
          f'stroke="{SKIN["line"]}" stroke-opacity="0.35"/></g>')
    # Brazalete Myo: cara externa con el logo alineado con el dedo medio
    t0, b0 = forearm_edges(MYO_X)
    bw, x0 = 3.6, MYO_X - 1.8
    X0, Y0 = P(x0, t0 - 0.35)
    X1, Y1 = P(x0 + bw, b0 + 0.35)
    s.add(f'<g filter="url(#shadow)"><rect x="{X0:.1f}" y="{Y0:.1f}" width="{X1 - X0:.1f}" '
          f'height="{Y1 - Y0:.1f}" rx="{0.9 * S:.1f}" fill="url(#band)"/>')
    pods = [(t0 - 0.05, 1.3), (MID - 1.6, 3.2), (b0 - 1.25, 1.3)]
    for py, ph in pods:
        a, b = P(x0 + 0.3, py)
        s.add(f'<rect x="{a:.1f}" y="{b:.1f}" width="{(bw - 0.6) * S:.1f}" height="{ph * S:.1f}" '
              f'rx="{0.35 * S:.1f}" fill="url(#pod)" stroke="#5A6270" stroke-width="0.8"/>')
    s.add('</g>')
    alpha = 0.45 + 0.55 * activity
    cx, cy = P(MYO_X, MID)
    s.add(f'<rect x="{cx - 8:.1f}" y="{cy - 3.5:.1f}" width="16" height="7" rx="3.5" '
          f'fill="#3FA2FF" opacity="{alpha:.2f}" filter="url(#glow)"/>')
    s.add(f'<rect x="{cx - 6:.1f}" y="{cy - 2:.1f}" width="12" height="4" rx="2" '
          f'fill="#8FD0FF" opacity="{alpha:.2f}"/>')
    # Rotulo de colocacion (fuera del torso)
    a = P(MYO_X, t0 - 0.6); b = P(MYO_X, 19.5); c = P(13.5, 19.5)
    s.add(f'<path d="M{a[0]:.1f},{a[1]:.1f} L{b[0]:.1f},{b[1]:.1f} L{c[0]:.1f},{c[1]:.1f}" '
          f'fill="none" stroke="{MUTED}" stroke-width="1.1"/>')
    s.add(f'<circle cx="{a[0]:.1f}" cy="{a[1]:.1f}" r="2" fill="{MUTED}"/>')
    s.text(round(c[0] + 5), round(c[1] + 4), "Myo: logo hacia afuera, alineado con el dedo medio",
           11.5, MUTED)


def draw_hand(s, pose):
    # El pulgar esta del lado de la palma (cara interna): se dibuja detras
    # de los dedos y del dorso, asi al cerrar no cruza por encima del dorso.
    draw_thumb(s, pose)
    # Del menique (mas lejos) al indice; un solo contorno por dedo
    for y, width, lengths, spread_max, tone in reversed(FINGERS):
        pts, cums = finger_chain(y, spread_max * pose["spread"],
                                 (pose["mcp"], pose["pip"], pose["dip"]), lengths)
        px = [P(*q) for q in pts]
        w = width * S
        s.outline(px, w)
        segs = [(px[i], px[i + 1], w, tone, cums[i], i) for i in range(3)]
        for p0, p1, ww, tn, cum, i in sorted(segs, key=lambda sg: -sg[4]):
            s.cylinder(p0, p1, ww, tn, folded=cum > 90, outline=False)
        draw_details(s, segs)
    draw_dorsum(s, pose)


def draw_details(s, segs):
    for p0, p1, w, tone, cum, i in segs:
        length = math.hypot(p1[0] - p0[0], p1[1] - p0[1])
        if i == 1 and 20 < cum < 120:               # sombra suave en el nudillo medio doblado
            k = min(1.0, (cum - 20) / 70)
            s.add(f'<ellipse cx="{p0[0] + 1:.1f}" cy="{p0[1]:.1f}" rx="{1.2 + 1.6 * k:.1f}" '
                  f'ry="{w * 0.40:.1f}" fill="{SKIN["dark"]}" opacity="{0.10 + 0.22 * k:.2f}" '
                  f'filter="url(#soft)"/>')
        if i == 2 and cum < 88 and length > 4:      # una visible en el dorso
            nl = min(0.95 * S, length * 0.6)
            s.add(f'<rect x="{p1[0] - nl - 0.5:.1f}" y="{p1[1] - w * 0.29:.1f}" width="{nl:.1f}" '
                  f'height="{w * 0.58:.1f}" rx="{w * 0.25:.1f}" fill="url(#nail)" '
                  f'stroke="#C9927E" stroke-width="0.5"/>')
        if i == 1 and cum < 70:                     # pliegues del nudillo medio
            for off in (-1.6, 1.6):
                x = p0[0] + off
                s.add(f'<path d="M{x:.1f},{p0[1] - w * 0.26:.1f} q1.4,{w * 0.26:.1f} 0,'
                      f'{w * 0.52:.1f}" fill="none" stroke="{SKIN["line"]}" '
                      f'stroke-opacity="0.32" stroke-width="0.8"/>')


def draw_dorsum(s, pose):
    ky = [f[0] for f in FINGERS]
    pts = [(WRIST_X - 0.4, 27.2), (30.5, 26.6), (34.5, 26.9)]
    for k, y in enumerate(ky):                      # borde de nudillos
        pts.append((KNUCKLE_X + 0.3 - 0.15 * k, y - 0.35))
        pts.append((KNUCKLE_X - 0.35, y + 0.8))
    pts += [(34.0, 34.4), (30.0, 33.7), (WRIST_X - 0.4, 32.9)]
    s.add(f'<path d="{path_cm(pts)}" fill="url(#dorsum)" stroke="{SKIN["line"]}" '
          'stroke-opacity="0.45"/>')
    for y in ky:                                    # tendones y nudillos
        a = P(WRIST_X + 1.0, MID + (y - MID) * 0.45)
        b = P(KNUCKLE_X - 3.5, y)
        c = P(KNUCKLE_X - 0.6, y)
        s.add(f'<path d="M{a[0]:.1f},{a[1]:.1f} Q{b[0]:.1f},{b[1]:.1f} {c[0]:.1f},{c[1]:.1f}" '
              f'fill="none" stroke="{SKIN["light"]}" stroke-opacity="0.5" stroke-width="1.6"/>')
        kx, kyy = P(KNUCKLE_X - 0.5, y)
        s.add(f'<ellipse cx="{kx:.1f}" cy="{kyy:.1f}" rx="2.8" ry="4.2" fill="{SKIN["light"]}" '
              f'opacity="{0.3 + 0.4 * min(1, pose["mcp"] / 70):.2f}"/>')


def draw_thumb(s, pose):
    a, b = pose["thumb"]
    base = THUMB_BASE
    j = (base[0] + THUMB_LEN[0] * math.cos(math.radians(a)),
         base[1] + THUMB_LEN[0] * math.sin(math.radians(a)))
    t = (j[0] + THUMB_LEN[1] * math.cos(math.radians(b)),
         j[1] + THUMB_LEN[1] * math.sin(math.radians(b)))
    pb, pj, pt = P(*base), P(*j), P(*t)
    s.outline([pb, pj, pt], THUMB_W * S * 0.95)
    s.cylinder(pb, pj, THUMB_W * S, 0.97, outline=False)
    s.cylinder(pj, pt, THUMB_W * S * 0.92, 0.97, outline=False)
    nx, ny = math.cos(math.radians(b)), math.sin(math.radians(b))
    cx, cy = pt[0] - nx * 0.45 * S, pt[1] - ny * 0.45 * S
    s.add(f'<ellipse cx="{cx:.1f}" cy="{cy:.1f}" rx="{0.5 * S:.1f}" ry="{0.36 * S:.1f}" '
          f'transform="rotate({b:.1f} {cx:.1f} {cy:.1f})" fill="url(#nail)" '
          f'stroke="#C9927E" stroke-width="0.5"/>')


def timeline(pattern):
    """Segmentos: (duracion, fase, postura inicial, postura final, rotulo)."""
    if pattern == "relax":
        return [(RELAX_S, "rest", "relax", "relax", "REPOSO: mano suelta")]
    words = {"open": "ABRIR", "close": "CERRAR"}
    segs = [(PRE_RELAX_S, "rest", "relax", "relax", "REPOSO: mano suelta")]
    if pattern in words:
        segs.append((MOVEMENT_S, "first", "relax", pattern, f"{words[pattern]} y mantener"))
        last = pattern
    else:
        a, b = pattern.split("_then_")
        segs.append((REVERSAL_S / 2, "first", "relax", a, f"{words[a]} y mantener"))
        segs.append((REVERSAL_S / 2, "second", a, b, f"Ahora {words[b]}"))
        last = b
    segs.append((RETURN_S, "back", last, "relax", "Relaja la mano"))
    return segs


TITLES = {"relax": "Reposo", "open": "Abrir la mano", "close": "Cerrar la mano",
          "close_then_open": "Cerrar y luego abrir",
          "open_then_close": "Abrir y luego cerrar"}


def frame_state(segs, t):
    acc = 0.0
    for idx, seg in enumerate(segs):
        if t < acc + seg[0] or idx == len(segs) - 1:
            return seg, t - acc, acc + seg[0] - t
        acc += seg[0]


def frame_svg(pattern, segs, t):
    record_s = sum(sg[0] for sg in segs if sg[1] != "back")
    (_, phase, p0, p1, label), local, remaining = frame_state(segs, t)
    pose = mix(POSES[p0], POSES[p1], ease(local / TRANSITION_S) if p0 != p1 else 1.0)
    activity = 1.0 if phase in ("first", "second") else 0.0
    s = Svg()
    s.defs.append(STATIC_DEFS)
    s.add(f'<rect width="{W}" height="{H}" fill="url(#bg)"/>')
    draw_body(s)
    draw_forearm(s, activity)
    draw_hand(s, pose)
    # Encabezado
    s.add(f'<rect width="{W}" height="58" fill="#FFFFFF"/>')
    s.add(f'<rect y="58" width="{W}" height="1" fill="#D9DEE7"/>')
    s.text(22, 29, TITLES[pattern], 21, NAVY, 700)
    s.text(22, 47, "Vista lateral · brazo derecho junto al cuerpo · codo a 90°", 11.5, MUTED)
    color = PHASES[phase]
    chip = label if phase == "back" else f"{label}  ·  {remaining:0.1f} s"
    s.add(f'<rect x="{W - 252}" y="12" width="232" height="34" rx="17" fill="{color}"/>')
    s.text(W - 136, 34, chip, 13, "#FFFFFF", 700, "middle")
    # Pie con la barra de la toma (mismos colores que la GUI)
    s.add(f'<rect y="{H - 44}" width="{W}" height="44" fill="#FFFFFF"/>')
    s.add(f'<rect y="{H - 44}" width="{W}" height="1" fill="#D9DEE7"/>')
    x0, x1, y, h = 22, W - 22, H - 16, 8
    s.add(f'<rect x="{x0}" y="{y}" width="{x1 - x0}" height="{h}" rx="4.5" fill="#DCE2EA"/>')
    acc = 0.0
    for d, ph, *_ in segs:
        if ph == "back":
            break
        s.add(f'<rect x="{x0 + (x1 - x0) * acc / record_s:.1f}" y="{y}" '
              f'width="{(x1 - x0) * d / record_s:.1f}" height="{h}" fill="{PHASES[ph]}" '
              f'opacity="0.22"/>')
        acc += d
    done = (x1 - x0) * min(t, record_s) / record_s
    s.add(f'<rect x="{x0}" y="{y}" width="{max(done, 0.1):.1f}" height="{h}" rx="4.5" '
          f'fill="{color}"/>')
    s.text(x0, y - 8, "Inicio de la toma", 10.5, MUTED)
    s.text(x1, y - 8, f"{record_s:g} s · fin de la toma", 10.5, MUTED, anchor="end")
    return s.render()


def rasterize(svg):
    png = subprocess.run(["rsvg-convert", "-w", str(W * 2), "-h", str(H * 2)],
                         input=svg.encode("utf-8"), capture_output=True, check=True).stdout
    return Image.open(io.BytesIO(png)).convert("RGB").resize((W, H), Image.LANCZOS)


def render(pattern, out_dir):
    segs = timeline(pattern)
    total = sum(sg[0] for sg in segs)
    frames = [rasterize(frame_svg(pattern, segs, i / FPS))
              for i in range(int(round(total * FPS)))]
    # Paleta propia por cuadro y sin tramado: degradados limpios
    q = [f.quantize(colors=255, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
         for f in frames]
    path = pathlib.Path(out_dir) / f"{pattern}.gif"
    q[0].save(path, save_all=True, append_images=q[1:], duration=int(1000 / FPS),
              loop=0, optimize=True)
    return path


if __name__ == "__main__":
    if not shutil.which("rsvg-convert"):
        sys.exit("Falta rsvg-convert (librsvg).")
    out = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(__file__).parent
    out.mkdir(parents=True, exist_ok=True)
    only = sys.argv[2:] or list(TITLES)
    for name in only:
        p = render(name, out)
        print(p.name, p.stat().st_size // 1024, "KB")
