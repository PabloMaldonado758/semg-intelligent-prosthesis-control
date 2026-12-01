"""Monitor USB pasivo: no transmite comandos ni cambia el firmware."""
from collections import deque
from datetime import datetime, timedelta, timezone
from pathlib import Path
import csv
import queue
import threading
import time
import tkinter as tk
from tkinter import messagebox, ttk

import serial
from serial.tools import list_ports
from telemetry import Decoder, LineBuffer

ROOT = Path(__file__).resolve().parents[2]
ECUADOR = timezone(timedelta(hours=-5))
COLORS = ("#2364aa", "#d1495b", "#198754", "#9c5cb5", "#d58200")


def now():
    return datetime.now(ECUADOR)


def receive(port, stop, events):
    device = None
    def publish(kind, value):
        try:
            events.put_nowait((kind, value))
        except queue.Full:
            pass  # Los registros en disco no dependen del refresco de pantalla.
    try:
        folder = ROOT / "resultados" / "usb"
        folder.mkdir(parents=True, exist_ok=True)
        stem = now().strftime("usb_%Y%m%d_%H%M%S_%f")
        csv_path = folder / (stem + ".csv")
        with csv_path.open("x", newline="", encoding="utf-8") as output, \
                (folder / (stem + ".txt")).open("x", encoding="utf-8") as raw:
            writer = csv.writer(output)
            writer.writerow(["received_at", "elapsed_s", "A_counts", "B_counts",
                             "C_counts", "D_counts", "F_counts", "E_target_deg"])
            device = serial.Serial(port=None, baudrate=115200, timeout=0.1)
            # Reducir transiciones de control al abrir. El hardware/driver aun
            # puede reiniciar la placa: no es una garantia contra el reset.
            device.dtr = False
            device.rts = False
            device.port = port
            device.open()
            publish("connected", str(csv_path))
            decoder, buffer = Decoder(), LineBuffer()
            started = time.monotonic()
            while not stop.is_set():
                data = device.read(min(max(device.in_waiting, 1), 4096))
                for line in buffer.feed(data):
                    tick = time.monotonic()
                    timestamp = now().isoformat(timespec="milliseconds")
                    raw.write(f"{timestamp}\t{line}\n")
                    raw.flush()
                    publish("raw", line)
                    if not line:
                        decoder.reset()
                        continue
                    sample = decoder.line(line, tick)
                    if sample:
                        writer.writerow([timestamp, round(tick - started, 3),
                                         sample.a, sample.b, sample.c, sample.d,
                                         sample.f, sample.servo_target])
                        output.flush()
                        publish("sample", (sample, tick))
    except Exception as error:
        publish("error", str(error))
    finally:
        if device is not None:
            device.close()
        # La interfaz tambien detecta fin por is_alive, aunque la cola se llene.
        publish("done", None)


class Monitor:
    def __init__(self, root):
        self.root = root
        root.title("Handi | Lectura USB sin comandos")
        root.geometry("960x700")
        self.events = queue.Queue(maxsize=2000)
        self.worker = None
        self.stop = threading.Event()
        self.last_sample = None
        self.started = None
        self.failure = None
        self.history = deque(maxlen=120)
        self.ports = {}
        self.closing = False
        frame = ttk.Frame(root, padding=16)
        frame.pack(fill="both", expand=True)
        ttk.Label(frame, text="Feedback USB · firmware original", font=("Segoe UI", 17, "bold")).pack(anchor="w")
        ttk.Label(frame, text="Abrir USB puede reiniciar el ESP32. Prótesis en banco; corte de potencia accesible.",
                  foreground="#a12c20", wraplength=900).pack(anchor="w", pady=(8, 4))
        ttk.Label(frame, text="Solo recepción a 115200 baudios. No envía S, ARM, posiciones ni otras órdenes.").pack(anchor="w")
        controls = ttk.Frame(frame)
        controls.pack(fill="x", pady=12)
        self.port = ttk.Combobox(controls, state="readonly", width=60)
        self.port.pack(side="left")
        self.refresh_button = ttk.Button(controls, text="Actualizar puertos", command=self.refresh)
        self.refresh_button.pack(side="left", padx=6)
        self.connect_button = ttk.Button(controls, text="Conectar", command=self.connect)
        self.connect_button.pack(side="left")
        self.disconnect_button = ttk.Button(controls, text="Desconectar", command=self.disconnect, state="disabled")
        self.disconnect_button.pack(side="left", padx=6)
        self.state = tk.StringVar(value="Sin conexión")
        ttk.Label(frame, textvariable=self.state, font=("Segoe UI", 11, "bold")).pack(anchor="w")
        self.values = tk.StringVar(value="Esperando una muestra completa de los cinco encóderes.")
        ttk.Label(frame, textvariable=self.values, font=("Consolas", 12), wraplength=900).pack(anchor="w", pady=8)
        ttk.Label(frame, text="A–D y F: cuentas crudas · E: consigna del servo, sin medición independiente").pack(anchor="w")
        self.canvas = tk.Canvas(frame, height=200, background="white", highlightthickness=1)
        self.canvas.pack(fill="x", pady=10)
        self.canvas.bind("<Configure>", lambda _: self.draw())
        legend = ttk.Frame(frame)
        legend.pack(anchor="w")
        for key, color in zip("ABCDF", COLORS):
            ttk.Label(legend, text=f"  {key}  ", foreground=color).pack(side="left")
        self.log = tk.Text(frame, height=9, state="disabled", font=("Consolas", 9))
        self.log.pack(fill="both", expand=True, pady=8)
        self.path = tk.StringVar(value="Los registros se guardan en resultados/usb al conectar.")
        ttk.Label(frame, textvariable=self.path, wraplength=900).pack(anchor="w")
        self.refresh()
        root.protocol("WM_DELETE_WINDOW", self.close)
        root.after(100, self.poll)

    def refresh(self):
        self.ports = {f"{p.device} — {p.description}": p.device for p in list_ports.comports()}
        self.port["values"] = list(self.ports)
        preferred = next((label for label, name in self.ports.items() if name == "COM13"), None)
        self.port.set(preferred or next(iter(self.ports), ""))

    def connect(self):
        port = self.ports.get(self.port.get())
        if not port:
            messagebox.showinfo("Puerto", "Seleccione un puerto USB disponible.")
            return
        if not messagebox.askokcancel("Antes de abrir USB",
                "Abrir el puerto puede reiniciar el firmware actual y provocar movimiento.\n\n"
                "Conecte solo con la prótesis en banco y la alimentación de actuadores aislada. "
                "Este lector no puede impedir acciones del firmware ni sustituye el corte físico.\n\n"
                "¿Continuar con la apertura del puerto?"):
            return
        self.stop.clear()
        self.failure = None
        self.last_sample = None
        self.started = time.monotonic()
        self.history.clear()
        self.draw()
        self.values.set("Esperando una muestra completa; no hay datos actuales.")
        self.state.set("Abriendo puerto…")
        self.connect_button["state"] = "disabled"
        self.refresh_button["state"] = "disabled"
        self.port["state"] = "disabled"
        self.disconnect_button["state"] = "normal"
        self.worker = threading.Thread(target=receive, args=(port, self.stop, self.events), daemon=True)
        self.worker.start()

    def disconnect(self):
        self.stop.set()
        self.state.set("Cerrando puerto; no se envían órdenes de parada.")
        self.disconnect_button["state"] = "disabled"

    def poll(self):
        for _ in range(500):
            try:
                kind, value = self.events.get_nowait()
            except queue.Empty:
                break
            if kind == "raw":
                self.log["state"] = "normal"
                self.log.insert("end", value + "\n")
                if int(self.log.index("end-1c").split(".")[0]) > 200:
                    self.log.delete("1.0", "50.0")
                self.log.see("end")
                self.log["state"] = "disabled"
            elif kind == "sample":
                sample, self.last_sample = value
                self.values.set(f"A={sample.a}  B={sample.b}  C={sample.c}  D={sample.d}  F={sample.f}"
                                f"   |   E objetivo={sample.servo_target}°")
                self.history.append((sample.a, sample.b, sample.c, sample.d, sample.f))
                self.draw()
            elif kind == "connected":
                self.path.set(value)
            elif kind == "error":
                self.failure = value
        if self.worker and not self.worker.is_alive() and self.events.empty():
            self.worker = None
            self.connect_button["state"] = "normal"
            self.refresh_button["state"] = "normal"
            self.port["state"] = "readonly"
            self.disconnect_button["state"] = "disabled"
            self.state.set("Error: " + self.failure + " · sin datos actuales" if self.failure
                           else "Desconectado · los valores mostrados son históricos")
        elif self.worker and not self.stop.is_set():
            age = time.monotonic() - (self.last_sample or self.started)
            self.state.set("Sin feedback completo durante más de 2 s · datos no actuales" if age > 2
                           else "Recibiendo feedback" if self.last_sample else "Conectado · esperando feedback")
        if self.closing and not self.worker:
            self.root.destroy()
        else:
            self.root.after(100, self.poll)

    def draw(self):
        self.canvas.delete("all")
        if not self.history:
            self.canvas.create_text(15, 15, anchor="nw", text="Historial de cuentas · últimas 120 muestras")
            return
        width, height = max(self.canvas.winfo_width(), 100), 200
        low = min(min(row) for row in self.history)
        high = max(max(row) for row in self.history)
        if high == low:
            low, high = low - 1, high + 1
        self.canvas.create_text(4, 8, anchor="nw", text=str(high))
        self.canvas.create_text(4, height - 18, anchor="nw", text=str(low))
        for index, color in enumerate(COLORS):
            points = []
            for i, row in enumerate(self.history):
                points.extend((50 + i * (width - 65) / max(len(self.history) - 1, 1),
                               15 + (high - row[index]) * (height - 35) / (high - low)))
            if len(points) >= 4:
                self.canvas.create_line(*points, fill=color, width=2)
            else:
                x, y = points
                self.canvas.create_oval(x - 2, y - 2, x + 2, y + 2, fill=color)

    def close(self):
        self.closing = True
        self.disconnect()


if __name__ == "__main__":
    root = tk.Tk()
    Monitor(root)
    root.mainloop()
