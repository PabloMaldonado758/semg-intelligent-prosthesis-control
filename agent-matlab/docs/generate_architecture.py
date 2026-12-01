"""Genera el diagrama vectorial de la arquitectura implementada."""
from html import escape
from pathlib import Path

OUT = Path(__file__).with_name("arquitectura_integral.svg")
parts = ['''<svg xmlns="http://www.w3.org/2000/svg" width="2200" height="1120" viewBox="0 0 2200 1120" role="img" aria-label="Arquitectura del agente de prótesis de mano">
<defs>
<marker id="a" markerWidth="12" markerHeight="12" refX="10" refY="6" orient="auto"><path d="M1 1 L11 6 L1 11Z" fill="#41627d"/></marker>
<marker id="f" markerWidth="12" markerHeight="12" refX="10" refY="6" orient="auto"><path d="M1 1 L11 6 L1 11Z" fill="#d26344"/></marker>
<style>
text{font-family:Arial,'Segoe UI',sans-serif;fill:#153754}
.title{font-size:43px;font-weight:700;fill:#082d50}.sub{font-size:22px;fill:#527087}
.section{font-size:25px;font-weight:700;fill:#17486b;letter-spacing:1px}
.label{font-size:24px;font-weight:700}.body{font-size:18px;fill:#46637a}.note{font-size:17px;fill:#527087}
.flow{fill:none;stroke:#41627d;stroke-width:4;marker-end:url(#a)}
.feedback{fill:none;stroke:#d26344;stroke-width:4;marker-end:url(#f)}
</style></defs>
<rect width="2200" height="1120" fill="#f3f7fa"/>
<rect x="30" y="24" width="2140" height="1072" rx="30" fill="white" stroke="#d4e0e8" stroke-width="2"/>
<text x="85" y="86" class="title">Arquitectura del agente para prótesis de mano</text>
<text x="85" y="124" class="sub">Arquitectura implementada · MATLAB R2023b · apertura, cierre y reposo</text>
<rect x="72" y="154" width="2056" height="200" rx="22" fill="#eaf3f9"/>
<text x="102" y="195" class="section">A · PREPARACIÓN DEL MODELO (FUERA DE LÍNEA)</text>
<rect x="72" y="395" width="2056" height="330" rx="22" fill="#f8fafc" stroke="#dde7ee"/>
<text x="102" y="437" class="section">B · CONTROL EN MATLAB (MYO EN VIVO O CSV)</text>
<rect x="72" y="754" width="2056" height="300" rx="22" fill="#fff7f2" stroke="#f1d9c8"/>
<text x="102" y="796" class="section">C · RETROALIMENTACIÓN DE POSICIÓN</text>''']

def box(x, y, w, h, fill, stroke, title, lines, title_y=47):
    parts.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="17" fill="{fill}" stroke="{stroke}" stroke-width="2.5"/>')
    parts.append(f'<text x="{x+w/2}" y="{y+title_y}" text-anchor="middle" class="label">{escape(title)}</text>')
    for i, line in enumerate(lines):
        parts.append(f'<text x="{x+w/2}" y="{y+title_y+32+26*i}" text-anchor="middle" class="body">{escape(line)}</text>')

def line(path, cls="flow"):
    parts.append(f'<path class="{cls}" d="{path}"/>')

# Preparación: secuencia independiente del ciclo de control.
training = [
    (100, "Captura manual", ["MyoMex · 8 canales sEMG"]),
    (600, "Ensayos CSV", ["Reposo · abrir · cerrar"]),
    (1100, "Entrenamiento", ["Python / PyTorch"]),
    (1600, "Checkpoint", ["Time-LLM adaptado"]),
]
for x, title, lines in training:
    box(x, 226, 400, 100, "#fff", "#b9cfdd", title, lines, 39)
for x in (500, 1000, 1500):
    line(f'M{x+6} 276 H{x+82}')

# Una sola dirección de lectura para el ciclo principal.
runtime = [
    (75, "Entrada sEMG", ["MyoMex en vivo o CSV", "Ventana de 200 ms"], "#e9f7ef", "#56a67e"),
    (425, "Time-LLM", ["Intención desde 8 canales", "Checkpoint entrenado"], "#ebf2ff", "#6b91ca"),
    (775, "Filtro de decisión", ["−1 abrir · 0 reposo · +1 cerrar", "Confianza y votos"], "#ebf2ff", "#6b91ca"),
    (1125, "Planificador", ["Validado o LLM remoto", "move_hand / hold_position"], "#fff1e8", "#dc9460"),
    (1475, "Seguridad MATLAB", ["Límites, velocidad y tope", "Confirmación sEMG si LLM"], "#fceeee", "#d77e7e"),
    (1825, "Destino", ["Simulador o prótesis física", "Trama A–F o paro S"], "#e9f7ef", "#56a67e"),
]
for x, title, lines, fill, stroke in runtime:
    box(x, 494, 300, 160, fill, stroke, title, lines)
for x in (375, 725, 1075, 1425, 1775):
    line(f'M{x+4} 574 H{x+37}')

# El prompt solo entra en la rama LLM. No afecta al planificador validado.
box(1110, 363, 330, 83, "#fff9e9", "#dfbd6a", "Prompt + herramientas", ["Solo LLM remoto"], 35)
line('M1275 448 V480')

# Desde el destino se consulta una de dos fuentes de posición.
line('M1975 656 V830')
box(1650, 842, 475, 104, "#fff", "#e2b69c", "Telemetría según destino", ["Simulador: GET /api/state", "Prótesis: GET /status"], 35)

# Bus de feedback: los datos regresan al planificador y a las guardas.
parts.append('<path d="M1887 948 V1004 H1275" fill="none" stroke="#d26344" stroke-width="4"/>')
line('M1275 1004 V666', 'feedback')
line('M1625 1004 V666', 'feedback')
parts.append('<circle cx="1625" cy="1004" r="7" fill="#d26344"/>')
parts.append('<text x="1135" y="824" class="note">solo LLM remoto</text>')
parts.append('<text x="1535" y="824" class="note">siempre</text>')
parts.append('<text x="105" y="1025" class="note">La GUI muestra y registra las posiciones; el siguiente ciclo recalcula el paso con esa telemetría.</text>')
parts.append('<text x="105" y="1052" class="note">Simulador: posición calculada. Prótesis física: encóderes A, B, C, D y F.</text>')
parts.append('<text x="105" y="1080" class="note">La salida física permanece deshabilitada por defecto. El servo E carece de encóder y no se mueve automáticamente en hardware.</text>')
parts.append('</svg>')
OUT.write_text("\n".join(parts), encoding="utf-8")
print(OUT)
