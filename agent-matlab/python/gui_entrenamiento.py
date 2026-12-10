"""GUI para preparar, lanzar y revisar el entrenamiento Time-LLM con n usuarios.

Solo usa la biblioteca estandar (tkinter). El entrenamiento corre en un
proceso aparte (train_time_llm_usuarios.py), asi la ventana no se congela y
se puede detener en cualquier momento.

Uso:  python gui_entrenamiento.py      (o desde MATLAB: abrir_entrenamiento_gui)
"""
from __future__ import annotations

import json
import os
import queue
import re
import subprocess
import sys
import threading
import tkinter as tk
from pathlib import Path
from tkinter import filedialog, font as tkfont, messagebox, ttk

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent                      # agent-matlab
REPO = ROOT.parent
sys.path.insert(0, str(HERE))
from dataset_sesiones import discover_sessions  # noqa: E402

NAVY, NAVY_DARK, YELLOW, RED = "#002A5C", "#001B3D", "#FDBE57", "#EE2E24"
GREEN, ORANGE, BLUE = "#23965A", "#DB7F12", "#2F80D1"
BG, CARD, BORDER, MUTED, TEXT = "#EEF1F6", "#FFFFFF", "#D6DEE8", "#5B6678", "#1B2433"
VARIANTS = [
    ("combinado", "Combinado", "El modelo de la GUI en vivo", NAVY),
    ("solo_time_llm", "Solo Time-LLM", "Sin la rama de características", ORANGE),
    ("solo_caracteristicas", "Solo características", "Línea base clásica (MAV, RMS, WL…)", GREEN),
]
MODES = [
    ("auto", "Automático", "Con 2 o más participantes deja fuera una persona; con uno solo, "
                           "deja fuera una sesión."),
    ("loso", "Dejar fuera una persona", "Cada ronda entrena con todos menos una persona y la evalúa "
                                       "con ella. Mide la generalización a personas nuevas."),
    ("sesiones", "Dejar fuera una sesión", "Cada ronda evalúa con una sesión completa que no vio. "
                                          "Mide el cambio entre días o posturas."),
    ("fijo", "División fija", "Una sola división por persona: entrenamiento, validación y prueba. "
                              "Es la evaluación final de la tesis."),
    ("interna", "Interna (una sesión)", "Repeticiones 1–3 entrenan, 4 valida y 5 prueba."),
]
METRICS = [("macro_recall", "Recall macro"), ("movement_accuracy", "Movimiento"),
           ("segment_accuracy", "Por gesto (votos)")]


def local_config():
    try:
        return json.loads((REPO / "config_local.json").read_text(encoding="utf-8-sig"))
    except (OSError, ValueError):
        return {}


def python_executable():
    env = os.environ.get("TIME_LLM_PYTHON", "")
    if env and Path(env).is_file():
        return env
    saved = local_config().get("python", "")
    if saved and Path(saved).is_file():
        return saved
    return sys.executable


def hf_home():
    env = os.environ.get("TIME_LLM_HF_HOME", "")
    return env or local_config().get("hf_home", "") or os.environ.get("HF_HOME", "")


class Card(tk.Frame):
    """Tarjeta blanca con borde, numero y titulo."""

    def __init__(self, parent, title, subtitle=""):
        super().__init__(parent, bg=CARD, highlightbackground=BORDER, highlightthickness=1)
        tk.Label(self, text=title, bg=CARD, fg=NAVY, font=("TkDefaultFont", 12, "bold"),
                 anchor="w").pack(fill="x", padx=14, pady=(10, 0))
        if subtitle:
            tk.Label(self, text=subtitle, bg=CARD, fg=MUTED, anchor="w", justify="left",
                     font=("TkDefaultFont", 9)).pack(fill="x", padx=14)
        self.body = tk.Frame(self, bg=CARD)
        self.body.pack(fill="both", expand=True, padx=14, pady=(6, 12))


class TrainingApp(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Entrenamiento Time-LLM · n participantes")
        self.configure(bg=BG)
        width = min(1560, self.winfo_screenwidth() - 60)
        height = min(940, self.winfo_screenheight() - 90)
        self.geometry(f"{width}x{height}+20+20")
        self.minsize(1220, 760)
        self.setup_fonts()
        self.setup_style()
        self.dataset = tk.StringVar(value=str(ROOT / "dataset"))
        self.mode = tk.StringVar(value="auto")
        self.variant_vars = {key: tk.BooleanVar(value=True) for key, *_ in VARIANTS}
        self.epochs = tk.IntVar(value=16)
        self.patience = tk.IntVar(value=4)
        self.final_model = tk.BooleanVar(value=False)
        self.session_vars, self.sessions = {}, []
        self.val_vars, self.test_vars = {}, {}
        self.process, self.output_dir, self.summary = None, None, None
        self.lines = queue.Queue()
        self.build()
        self.reload_sessions()
        self.after(120, self.poll_output)
        self.protocol("WM_DELETE_WINDOW", self.on_close)

    # ------------------------------------------------------------- estilo
    def setup_fonts(self):
        families = set(tkfont.families())
        family = next((f for f in ("Segoe UI", "Inter", "Helvetica Neue", "DejaVu Sans")
                       if f in families), "TkDefaultFont")
        for name in ("TkDefaultFont", "TkTextFont", "TkMenuFont", "TkHeadingFont"):
            tkfont.nametofont(name).configure(family=family, size=10)
        self.mono = ("Consolas", 9) if "Consolas" in families else ("DejaVu Sans Mono", 9)

    def setup_style(self):
        style = ttk.Style(self)
        style.theme_use("clam")
        style.configure(".", background=CARD, foreground=TEXT)
        style.configure("TCheckbutton", background=CARD)
        style.configure("TRadiobutton", background=CARD)
        style.map("TCheckbutton", background=[("active", CARD)])
        style.map("TRadiobutton", background=[("active", CARD)])
        style.configure("Bar.Horizontal.TProgressbar", troughcolor="#E1E6EE", background=GREEN,
                        bordercolor="#E1E6EE", lightcolor=GREEN, darkcolor=GREEN, thickness=14)
        style.configure("TSpinbox", arrowsize=12)

    def button(self, parent, text, command, color=NAVY, fg="white", bold=True):
        return tk.Button(parent, text=text, command=command, bg=color, fg=fg,
                         activebackground=color, activeforeground=fg, relief="flat", bd=0,
                         padx=14, pady=7, cursor="hand2",
                         font=("TkDefaultFont", 10, "bold" if bold else "normal"))

    # ------------------------------------------------------------- layout
    def build(self):
        header = tk.Frame(self, bg=NAVY, height=66)
        header.pack(fill="x")
        header.pack_propagate(False)
        tk.Label(header, text="Entrenamiento Time-LLM con n participantes", bg=NAVY, fg="white",
                 font=("TkDefaultFont", 16, "bold")).pack(side="left", padx=20, pady=(10, 0), anchor="n")
        tk.Label(header, text="Prepara la evaluación, lánzala y revisa los resultados para la tesis",
                 bg=NAVY, fg="#C9D6EA").place(x=21, y=40)
        tk.Frame(self, bg=YELLOW, height=3).pack(fill="x")
        path_bar = tk.Frame(self, bg=BG)
        path_bar.pack(fill="x", padx=18, pady=(10, 0))
        tk.Label(path_bar, text="Carpeta de datos:", bg=BG, fg=MUTED).pack(side="left")
        tk.Label(path_bar, textvariable=self.dataset, bg=BG, fg=TEXT).pack(side="left", padx=6)
        self.button(path_bar, "Cambiar…", self.choose_dataset, "#E1E6EE", NAVY, False).pack(side="left")
        self.button(path_bar, "Ver resultados anteriores…", self.open_previous, "#E1E6EE", NAVY,
                    False).pack(side="right")

        body = tk.Frame(self, bg=BG)
        body.pack(fill="both", expand=True, padx=18, pady=12)
        body.columnconfigure(0, weight=0, minsize=340)
        body.columnconfigure(1, weight=0, minsize=330)
        body.columnconfigure(2, weight=1)
        body.rowconfigure(0, weight=1)
        self.build_data(body)
        self.build_setup(body)
        right = tk.Frame(body, bg=BG)
        right.grid(row=0, column=2, sticky="nsew")
        right.rowconfigure(0, weight=1)
        right.rowconfigure(1, weight=1)
        right.columnconfigure(0, weight=1)
        self.build_progress(right)
        self.build_results(right)

    def build_data(self, parent):
        card = Card(parent, "1   Datos", "Marca las sesiones que entran al entrenamiento.")
        card.configure(width=330)
        card.pack_propagate(False)
        card.grid(row=0, column=0, sticky="nsew", padx=(0, 12))
        tools = tk.Frame(card.body, bg=CARD)
        tools.pack(fill="x")
        for text, cmd in (("Todas", lambda: self.mark_all(True)), ("Ninguna", lambda: self.mark_all(False)),
                          ("Recargar", self.reload_sessions)):
            self.button(tools, text, cmd, "#E9EEF5", NAVY, False).pack(side="left", padx=(0, 6))
        holder = tk.Frame(card.body, bg=CARD)
        holder.pack(fill="both", expand=True, pady=(8, 0))
        canvas = tk.Canvas(holder, bg=CARD, highlightthickness=0)
        scroll = ttk.Scrollbar(holder, orient="vertical", command=canvas.yview)
        self.session_frame = tk.Frame(canvas, bg=CARD)
        self.session_frame.bind("<Configure>", lambda e: canvas.configure(scrollregion=canvas.bbox("all")))
        window = canvas.create_window((0, 0), window=self.session_frame, anchor="nw")
        canvas.bind("<Configure>", lambda e: canvas.itemconfigure(window, width=e.width))
        canvas.configure(yscrollcommand=scroll.set)
        canvas.pack(side="left", fill="both", expand=True)
        scroll.pack(side="right", fill="y")
        canvas.bind_all("<MouseWheel>", lambda e: canvas.yview_scroll(int(-e.delta / 120), "units"))
        self.data_summary = tk.Label(card.body, text="", bg=CARD, fg=NAVY, anchor="w", justify="left",
                                     wraplength=290, font=("TkDefaultFont", 10, "bold"))
        self.data_summary.pack(fill="x", pady=(8, 0))

    def build_setup(self, parent):
        column = tk.Frame(parent, bg=BG, width=320)
        column.pack_propagate(False)
        column.grid(row=0, column=1, sticky="nsew", padx=(0, 12))
        card = Card(column, "2   Evaluación", "Cómo se separan los datos que el modelo no ve.")
        card.pack(fill="x")
        for key, label, _ in MODES:
            ttk.Radiobutton(card.body, text=label, value=key, variable=self.mode,
                            command=self.update_plan).pack(anchor="w", pady=1)
        self.mode_help = tk.Label(card.body, text="", bg="#F4F6FA", fg=MUTED, wraplength=270,
                                  justify="left", anchor="w", padx=8, pady=6)
        self.mode_help.pack(fill="x", pady=(6, 0))
        self.fixed_frame = tk.Frame(card.body, bg=CARD)
        self.fixed_frame.pack(fill="x")

        variants = Card(column, "Variantes a comparar", "Ablación con los mismos datos y rondas.")
        variants.pack(fill="x", pady=(12, 0))
        for key, label, help_text, color in VARIANTS:
            row = tk.Frame(variants.body, bg=CARD)
            row.pack(fill="x", pady=1)
            tk.Frame(row, bg=color, width=4, height=34).pack(side="left", fill="y", padx=(0, 8))
            box = tk.Frame(row, bg=CARD)
            box.pack(side="left", fill="x")
            ttk.Checkbutton(box, text=label, variable=self.variant_vars[key],
                            command=self.update_plan).pack(anchor="w")
            tk.Label(box, text=help_text, bg=CARD, fg=MUTED, font=("TkDefaultFont", 9), wraplength=250,
                     justify="left").pack(anchor="w")

        params = Card(column, "Parámetros")
        params.pack(fill="x", pady=(12, 0))
        grid = tk.Frame(params.body, bg=CARD)
        grid.pack(fill="x")
        for row, (label, var, lo, hi) in enumerate((("Épocas máximas", self.epochs, 1, 60),
                                                    ("Paciencia (épocas sin mejora)", self.patience, 1, 20))):
            tk.Label(grid, text=label, bg=CARD, fg=TEXT).grid(row=row, column=0, sticky="w", pady=2)
            ttk.Spinbox(grid, from_=lo, to=hi, textvariable=var, width=6,
                        command=self.update_plan).grid(row=row, column=1, sticky="e", padx=(10, 0))
        grid.columnconfigure(0, weight=1)
        ttk.Checkbutton(params.body, text="Guardar modelo final",
                        variable=self.final_model).pack(anchor="w", pady=(6, 0))
        tk.Label(params.body, text="Entrenado con todas las sesiones marcadas. No reemplaza el modelo "
                 "de la GUI en vivo.", bg=CARD, fg=MUTED, wraplength=270, justify="left",
                 font=("TkDefaultFont", 9)).pack(anchor="w")


    def build_progress(self, parent):
        card = Card(parent, "3   Ejecución")
        card.grid(row=0, column=0, sticky="nsew", pady=(0, 12))
        action = tk.Frame(card.body, bg="#F4F6FA")
        action.pack(fill="x", pady=(0, 8))
        self.stop_button = self.button(action, "■  Detener", self.stop, RED)
        self.stop_button.pack(side="right", padx=(6, 8), pady=8)
        self.stop_button.configure(state="disabled")
        self.start_button = self.button(action, "▶  Iniciar entrenamiento", self.start, GREEN)
        self.start_button.pack(side="right", pady=8)
        self.plan_label = tk.Label(action, text="", bg="#F4F6FA", fg=NAVY, justify="left", anchor="w",
                                   font=("TkDefaultFont", 10, "bold"), padx=10, pady=8)
        self.plan_label.pack(side="left", fill="x", expand=True)
        self.plan_label.bind("<Configure>",
                             lambda e: self.plan_label.configure(wraplength=max(120, e.width - 20)))
        self.status = tk.Label(card.body, text="Listo para entrenar.", bg=CARD, fg=TEXT, anchor="w",
                               font=("TkDefaultFont", 11, "bold"))
        self.status.pack(fill="x")
        self.substatus = tk.Label(card.body, text="", bg=CARD, fg=MUTED, anchor="w")
        self.substatus.pack(fill="x")
        self.progress = ttk.Progressbar(card.body, style="Bar.Horizontal.TProgressbar", maximum=1.0)
        self.progress.pack(fill="x", pady=(6, 8))
        frame = tk.Frame(card.body, bg=CARD)
        frame.pack(fill="both", expand=True)
        self.log = tk.Text(frame, height=6, bg="#101826", fg="#D6DEE8", insertbackground="white",
                           relief="flat", font=self.mono, wrap="none", padx=8, pady=6)
        scroll = ttk.Scrollbar(frame, command=self.log.yview)
        self.log.configure(yscrollcommand=scroll.set, state="disabled")
        self.log.tag_configure("result", foreground="#7EE2A8")
        self.log.tag_configure("step", foreground="#FDBE57")
        self.log.tag_configure("error", foreground="#FF8A80")
        self.log.pack(side="left", fill="both", expand=True)
        scroll.pack(side="right", fill="y")

    def build_results(self, parent):
        card = Card(parent, "4   Resultados", "Media ± desviación entre rondas, con datos no vistos.")
        card.grid(row=1, column=0, sticky="nsew")
        top = tk.Frame(card.body, bg=CARD)
        top.pack(fill="x")
        self.result_title = tk.Label(top, text="Todavía no hay resultados.", bg=CARD, fg=MUTED, anchor="w",
                                     justify="left")
        self.open_md = self.button(top, "Abrir resumen", self.open_summary, "#E9EEF5", NAVY, False)
        self.open_md.pack(side="right")
        self.open_dir = self.button(top, "Abrir carpeta", self.open_folder, "#E9EEF5", NAVY, False)
        self.open_dir.pack(side="right", padx=6)
        self.result_title.pack(side="left", fill="x", expand=True)
        charts = tk.Frame(card.body, bg=CARD)
        charts.pack(fill="both", expand=True, pady=(6, 0))
        charts.columnconfigure(0, weight=3)
        charts.columnconfigure(1, weight=2, minsize=270)
        charts.rowconfigure(0, weight=1)
        self.bars = tk.Canvas(charts, bg=CARD, highlightthickness=0, height=240)
        self.bars.grid(row=0, column=0, sticky="nsew")
        right = tk.Frame(charts, bg=CARD)
        right.grid(row=0, column=1, sticky="nsew", padx=(10, 0))
        self.matrix_variant = tk.StringVar(value="combinado")
        self.matrix_picker = ttk.Combobox(right, textvariable=self.matrix_variant, state="readonly",
                                          values=[k for k, *_ in VARIANTS], width=22)
        self.matrix_picker.pack(anchor="e")
        self.matrix_picker.bind("<<ComboboxSelected>>", lambda e: self.draw_matrix())
        self.matrix = tk.Canvas(right, bg=CARD, highlightthickness=0, height=230)
        self.matrix.pack(fill="both", expand=True)
        self.bars.bind("<Configure>", lambda e: self.draw_bars())
        self.matrix.bind("<Configure>", lambda e: self.draw_matrix())

    # ------------------------------------------------------------- datos
    def choose_dataset(self):
        folder = filedialog.askdirectory(initialdir=self.dataset.get(), title="Carpeta dataset")
        if folder:
            self.dataset.set(folder)
            self.reload_sessions()

    def reload_sessions(self):
        for child in self.session_frame.winfo_children():
            child.destroy()
        used, skipped = discover_sessions(self.dataset.get(), include_legacy=True, min_trials=8)
        legacy = {item["key"] for item in used if not item["protocol"]}
        short = [(item, why) for item, why in skipped if "tomas" in why]
        everything = sorted([(i, "") for i in used] + short, key=lambda p: p[0]["key"])
        self.sessions = [item for item, _ in everything]
        previous = {k: v.get() for k, v in self.session_vars.items()}
        self.session_vars = {}
        subject = None
        for item, why in everything:
            if item["subject"] != subject:
                subject = item["subject"]
                count = sum(1 for s in self.sessions if s["subject"] == subject)
                tk.Label(self.session_frame, text=f"{subject}  ·  {count} sesión(es)", bg=CARD,
                         fg=NAVY, font=("TkDefaultFont", 10, "bold"), anchor="w"
                         ).pack(fill="x", pady=(8, 2))
            if why:
                state, color, default = "Pocas tomas", RED, False
            elif item["key"] in legacy:
                state, color, default = "Protocolo anterior", MUTED, False
            else:
                state, color, default = "Lista", GREEN, True
            var = tk.BooleanVar(value=previous.get(item["key"], default))
            self.session_vars[item["key"]] = var
            row = tk.Frame(self.session_frame, bg="#F7F9FC", highlightbackground="#E3E8EF",
                           highlightthickness=1)
            row.pack(fill="x", pady=2)
            top = tk.Frame(row, bg="#F7F9FC")
            top.pack(fill="x", padx=6, pady=(4, 0))
            check = ttk.Checkbutton(top, text=item["session"], variable=var, command=self.update_plan)
            check.pack(side="left")
            tk.Label(top, text=f"●  {state}", bg="#F7F9FC", fg=color,
                     font=("TkDefaultFont", 9, "bold")).pack(side="right")
            if why:
                check.state(["disabled"])
            ratio = item.get("activation_median")
            detail = f"{item['gesture_trials']} gestos · {item['weak']} débiles"
            if ratio:
                detail += f" · activación {ratio:.1f}×"
            line = tk.Frame(row, bg="#F7F9FC")
            line.pack(fill="x", padx=28, pady=(0, 4))
            tk.Label(line, text=detail, bg="#F7F9FC", fg=MUTED, font=("TkDefaultFont", 9)).pack(side="left")
        if not everything:
            tk.Label(self.session_frame, text="No se encontraron sesiones en esta carpeta.", bg=CARD,
                     fg=RED).pack(anchor="w", pady=10)
        self.build_fixed_split()
        self.update_plan()

    def mark_all(self, value):
        for key, var in self.session_vars.items():
            item = next(s for s in self.sessions if s["key"] == key)
            if item["gesture_trials"] >= 8:
                var.set(value)
        self.update_plan()

    def selected(self):
        return [s for s in self.sessions if self.session_vars.get(s["key"], tk.BooleanVar()).get()
                and s["gesture_trials"] >= 8]

    def subjects(self):
        return sorted({s["subject"] for s in self.selected()})

    def build_fixed_split(self):
        for child in self.fixed_frame.winfo_children():
            child.destroy()
        subjects = sorted({s["subject"] for s in self.sessions})
        old_val = {k: v.get() for k, v in self.val_vars.items()}
        old_test = {k: v.get() for k, v in self.test_vars.items()}
        self.val_vars = {s: tk.BooleanVar(value=old_val.get(s, False)) for s in subjects}
        self.test_vars = {s: tk.BooleanVar(value=old_test.get(s, False)) for s in subjects}
        for title, store in (("Validación (elige épocas):", self.val_vars),
                             ("Prueba (no se usa para entrenar):", self.test_vars)):
            tk.Label(self.fixed_frame, text=title, bg=CARD, fg=NAVY, anchor="w",
                     font=("TkDefaultFont", 9, "bold")).pack(fill="x", pady=(8, 0))
            chips = tk.Frame(self.fixed_frame, bg=CARD)
            chips.pack(fill="x")
            for k, subject in enumerate(subjects):
                ttk.Checkbutton(chips, text=subject, variable=store[subject],
                                command=self.update_plan).grid(row=k // 5, column=k % 5, sticky="w", padx=(0, 6))

    # ------------------------------------------------------------- plan
    def effective_mode(self):
        mode = self.mode.get()
        if mode != "auto":
            return mode
        sel = self.selected()
        if len({s["subject"] for s in sel}) >= 2:
            return "loso"
        return "sesiones" if len(sel) >= 2 else "interna"

    def update_plan(self):
        mode = self.mode.get()
        self.mode_help.configure(text=next(h for k, _, h in MODES if k == mode))
        if mode == "fijo":
            self.fixed_frame.pack(fill="x")
        else:
            self.fixed_frame.pack_forget()
        sel = self.selected()
        subjects = {s["subject"] for s in sel}
        trials = sum(s["gesture_trials"] for s in sel)
        self.data_summary.configure(text=f"Seleccionado: {len(subjects)} participante(s) · "
                                         f"{len(sel)} sesión(es) · {trials} tomas de gesto")
        variants = [k for k, v in self.variant_vars.items() if v.get()]
        effective = self.effective_mode()
        rounds = {"loso": len(subjects), "sesiones": len(sel)}.get(effective, 1)
        problem = self.plan_problem(effective, sel, subjects, variants)
        if problem:
            self.plan_label.configure(text="⚠  " + problem, fg=RED)
            self.start_button.configure(state="disabled", bg="#9AA3B2")
        else:
            names = {"loso": "dejar fuera una persona", "sesiones": "dejar fuera una sesión",
                     "fijo": "división fija", "interna": "interna"}
            self.plan_label.configure(
                text=f"Plan: {names[effective]} · {rounds} ronda(s) × {len(variants)} variante(s) "
                     f"= {rounds * len(variants)} entrenamientos", fg=NAVY)
            if self.process is None:
                self.start_button.configure(state="normal", bg=GREEN)

    def plan_problem(self, mode, sel, subjects, variants):
        if not sel:
            return "Marca al menos una sesión."
        if not variants:
            return "Marca al menos una variante."
        if mode == "loso" and len(subjects) < 2:
            return "Dejar fuera una persona necesita 2 o más participantes."
        if mode == "sesiones" and len(sel) < 2:
            return "Dejar fuera una sesión necesita 2 o más sesiones."
        if mode == "fijo":
            test = {s for s, v in self.test_vars.items() if v.get()}
            val = {s for s, v in self.val_vars.items() if v.get()}
            if not test:
                return "En división fija, marca al menos un participante de prueba."
            if test & val:
                return "Un participante no puede estar en validación y prueba a la vez."
            if not (test | val) <= subjects:
                return "Validación y prueba deben estar entre las sesiones marcadas."
            if not subjects - test - val:
                return "No queda ningún participante para entrenar."
        return ""

    # ----------------------------------------------------------- ejecucion
    def command(self):
        sel = self.selected()
        args = [python_executable(), "-u", str(HERE / "train_time_llm_usuarios.py"),
                "--dataset", self.dataset.get(), "--modo", self.mode.get(),
                "--sesiones", ",".join(s["key"] for s in sel),
                "--variantes", ",".join(k for k, v in self.variant_vars.items() if v.get()),
                "--epocas", str(self.epochs.get()), "--paciencia", str(self.patience.get())]
        if any(not s["protocol"] for s in sel):
            args.append("--incluir-protocolo-anterior")
        if self.mode.get() == "fijo":
            args += ["--prueba", ",".join(s for s, v in self.test_vars.items() if v.get())]
            val = [s for s, v in self.val_vars.items() if v.get()]
            if val:
                args += ["--validacion", ",".join(val)]
        if self.final_model.get():
            args.append("--modelo-final")
        return args

    def start(self):
        if self.process is not None:
            return
        args = self.command()
        env = dict(os.environ, PYTHONIOENCODING="utf-8", PYTHONUNBUFFERED="1",
                   TRANSFORMERS_OFFLINE="0")
        if hf_home():
            env["HF_HOME"] = hf_home()
        self.clear_log()
        self.write_log("$ " + " ".join(f'"{a}"' if " " in a else a for a in args) + "\n", "step")
        flags = subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0
        try:
            self.process = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                            text=True, encoding="utf-8", errors="replace", env=env,
                                            cwd=str(HERE), creationflags=flags)
        except OSError as error:
            messagebox.showerror("No se pudo iniciar", str(error))
            self.process = None
            return
        self.output_dir, self.total = None, 1
        self.progress.configure(value=0)
        self.status.configure(text="Cargando datos y el modelo…", fg=TEXT)
        self.substatus.configure(text="")
        self.start_button.configure(state="disabled", bg="#9AA3B2")
        self.stop_button.configure(state="normal")
        threading.Thread(target=self.reader, args=(self.process,), daemon=True).start()

    def reader(self, process):
        for line in process.stdout:
            self.lines.put(line)
        self.lines.put(("__fin__", process.wait()))

    def stop(self):
        if self.process and messagebox.askyesno("Detener", "¿Detener el entrenamiento en curso?"):
            self.process.terminate()
            self.write_log("Entrenamiento detenido por el usuario.\n", "error")

    def poll_output(self):
        try:
            while True:
                item = self.lines.get_nowait()
                if isinstance(item, tuple):
                    self.finished(item[1])
                else:
                    self.handle_line(item)
        except queue.Empty:
            pass
        self.after(120, self.poll_output)

    def handle_line(self, line):
        tag = None
        step = re.match(r"\[(\d+)/(\d+)\] prueba (.+?) · (\S+)", line)
        if step:
            k, total = int(step.group(1)), int(step.group(2))
            self.total = total
            self.progress.configure(value=(k - 1) / total)
            label = next((n for key, n, *_ in VARIANTS if key == step.group(4)), step.group(4))
            self.status.configure(text=f"Entrenamiento {k} de {total} · no visto: {step.group(3)} · {label}")
            tag = "step"
        epoch = re.search(r"epoca (\d+): perdida ([\d.]+)(?: val_macro_recall ([\d.]+))?", line)
        if epoch:
            text = f"Época {epoch.group(1)} · pérdida {epoch.group(2)}"
            if epoch.group(3):
                text += f" · validación {float(epoch.group(3)):.3f}"
            self.substatus.configure(text=text)
        if "->" in line:
            tag = "result"
            self.progress.configure(value=min(1.0, self.progress["value"] + 1 / max(self.total, 1)))
        if "Modelo final" in line:
            self.status.configure(text="Entrenando el modelo final con todas las sesiones…")
        found = re.search(r"Resultados en (.+)$", line.strip())
        if found:
            self.output_dir = Path(found.group(1).strip())
        if "Error" in line or "Traceback" in line:
            tag = "error"
        self.write_log(line, tag)

    def finished(self, code):
        self.process = None
        self.stop_button.configure(state="disabled")
        self.update_plan()
        if code == 0 and self.output_dir:
            self.progress.configure(value=1.0)
            self.status.configure(text="Entrenamiento terminado.", fg=GREEN)
            self.substatus.configure(text=str(self.output_dir))
            self.load_results(self.output_dir)
        else:
            self.status.configure(text=f"El entrenamiento terminó con error (código {code}).", fg=RED)
            self.substatus.configure(text="Revisa el registro de abajo.")

    def write_log(self, text, tag=None):
        self.log.configure(state="normal")
        self.log.insert("end", text, tag or ())
        self.log.see("end")
        self.log.configure(state="disabled")

    def clear_log(self):
        self.log.configure(state="normal")
        self.log.delete("1.0", "end")
        self.log.configure(state="disabled")

    # ----------------------------------------------------------- resultados
    def open_previous(self):
        base = REPO / "resultados" / "time_llm_usuarios"
        folder = filedialog.askdirectory(initialdir=str(base if base.exists() else REPO),
                                         title="Carpeta de resultados")
        if folder:
            self.load_results(Path(folder))

    def load_results(self, folder):
        try:
            self.summary = json.loads((folder / "resumen.json").read_text(encoding="utf-8"))
        except (OSError, ValueError):
            messagebox.showwarning("Resultados", f"No hay resumen.json en {folder}")
            return
        self.output_dir = folder
        variants = list(self.summary.get("variantes", {}))
        self.matrix_picker.configure(values=variants)
        if variants and self.matrix_variant.get() not in variants:
            self.matrix_variant.set(variants[0])
        best = max(variants, key=lambda v: self.summary["variantes"][v]["macro_recall"]["media"],
                   default=None)
        folds = self.summary["variantes"][variants[0]]["pliegues"] if variants else 0
        text = f"{folder.name} · modo {self.summary.get('modo')} · {folds} ronda(s)"
        if best:
            e = self.summary["variantes"][best]["macro_recall"]
            name = next((n for k, n, *_ in VARIANTS if k == best), best)
            text += f"\nMejor recall macro: {name} ({e['media']:.3f} ± {e['desv']:.3f})"
        self.result_title.configure(text=text, fg=NAVY)
        self.draw_bars()
        self.draw_matrix()

    def draw_bars(self):
        c = self.bars
        c.delete("all")
        w, h = c.winfo_width(), c.winfo_height()
        if not self.summary or w < 50:
            c.create_text(w / 2, h / 2, text="Las barras aparecen al terminar un entrenamiento.",
                          fill=MUTED)
            return
        data = self.summary["variantes"]
        variants = [v for v, *_ in VARIANTS if v in data]
        left, right, top, bottom = 44, 10, 26, 46
        plot_w, plot_h = w - left - right, h - top - bottom
        for k in range(6):
            value = k / 5
            y = top + plot_h * (1 - value)
            c.create_line(left, y, w - right, y, fill="#E7EBF1")
            c.create_text(left - 8, y, text=f"{value:.1f}", anchor="e", fill=MUTED,
                          font=("TkDefaultFont", 8))
        group_w = plot_w / len(METRICS)
        bar_w = min(36, group_w / (len(variants) + 1.2))
        colors = {k: col for k, _, _, col in VARIANTS}
        for g, (metric, label) in enumerate(METRICS):
            x0 = left + g * group_w + (group_w - bar_w * len(variants)) / 2
            for i, variant in enumerate(variants):
                stat = data[variant][metric]
                mean, sd = stat["media"], stat["desv"]
                if mean != mean:
                    continue
                x = x0 + i * bar_w
                y = top + plot_h * (1 - mean)
                c.create_rectangle(x + 3, y, x + bar_w - 3, top + plot_h, fill=colors[variant], width=0)
                if sd > 0:
                    cx = x + bar_w / 2
                    hi, lo = top + plot_h * (1 - min(1, mean + sd)), top + plot_h * (1 - max(0, mean - sd))
                    c.create_line(cx, hi, cx, lo, fill=TEXT)
                    c.create_line(cx - 5, hi, cx + 5, hi, fill=TEXT)
                    c.create_line(cx - 5, lo, cx + 5, lo, fill=TEXT)
                label_y = top + plot_h * (1 - min(1, mean + sd)) - 9
                c.create_text(x + bar_w / 2, label_y, text=f"{mean:.2f}", fill=TEXT,
                              font=("TkDefaultFont", 8, "bold"))
            c.create_text(left + g * group_w + group_w / 2, top + plot_h + 14, text=label, fill=TEXT,
                          width=group_w - 6, justify="center", font=("TkDefaultFont", 8, "bold"))
        x = 4
        for variant in variants:
            name = next(n for k, n, *_ in VARIANTS if k == variant)
            c.create_rectangle(x, h - 14, x + 10, h - 4, fill=colors[variant], width=0)
            item = c.create_text(x + 14, h - 9, text=name, anchor="w", fill=TEXT, font=("TkDefaultFont", 8))
            x = c.bbox(item)[2] + 12

    def draw_matrix(self):
        c = self.matrix
        c.delete("all")
        w, h = c.winfo_width(), c.winfo_height()
        variant = self.matrix_variant.get()
        if not self.summary or variant not in self.summary.get("variantes", {}) or w < 50:
            c.create_text(w / 2, h / 2, text="Matriz de confusión", fill=MUTED)
            return
        m = self.summary["variantes"][variant]["confusion_total"]
        names = ("Abrir", "Reposo", "Cerrar")
        left, top = 78, 34
        size = min((w - left - 10) / 3, (h - top - 10) / 3)
        c.create_text(left + 1.5 * size, 12, text="Predicción", fill=MUTED, font=("TkDefaultFont", 9))
        for j, name in enumerate(names):
            c.create_text(left + (j + 0.5) * size, 26, text=name, fill=TEXT, font=("TkDefaultFont", 9, "bold"))
        for i, name in enumerate(names):
            total = max(sum(m[i]), 1)
            c.create_text(left - 6, top + (i + 0.5) * size, text=name, anchor="e", fill=TEXT,
                          font=("TkDefaultFont", 9, "bold"))
            for j in range(3):
                share = m[i][j] / total
                good = i == j
                base = (35, 150, 90) if good else (219, 64, 52)
                mix = tuple(int(255 - (255 - b) * (0.15 + 0.85 * share)) for b in base)
                color = "#%02X%02X%02X" % mix
                x, y = left + j * size, top + i * size
                c.create_rectangle(x + 1, y + 1, x + size - 1, y + size - 1, fill=color, outline="white")
                fg = "white" if share > 0.55 else TEXT
                c.create_text(x + size / 2, y + size / 2 - 7, text=f"{share * 100:.0f} %", fill=fg,
                              font=("TkDefaultFont", 11, "bold"))
                c.create_text(x + size / 2, y + size / 2 + 10, text=f"{m[i][j]} vent.", fill=fg,
                              font=("TkDefaultFont", 8))
        c.create_text(12, top + 1.5 * size, text="Real", angle=90, fill=MUTED, font=("TkDefaultFont", 9))

    def open_folder(self):
        if self.output_dir:
            open_path(self.output_dir)

    def open_summary(self):
        if self.output_dir and (self.output_dir / "resumen.md").exists():
            open_path(self.output_dir / "resumen.md")

    def on_close(self):
        if self.process and not messagebox.askyesno(
                "Salir", "Hay un entrenamiento en curso. ¿Detenerlo y salir?"):
            return
        if self.process:
            self.process.terminate()
        self.destroy()


def open_path(path):
    if os.name == "nt":
        os.startfile(str(path))  # noqa: S606
    elif sys.platform == "darwin":
        subprocess.Popen(["open", str(path)])
    else:
        subprocess.Popen(["xdg-open", str(path)])


if __name__ == "__main__":
    if os.name == "nt":
        try:
            import ctypes
            ctypes.windll.shcore.SetProcessDpiAwareness(1)
        except (AttributeError, OSError):
            pass
    TrainingApp().mainloop()
