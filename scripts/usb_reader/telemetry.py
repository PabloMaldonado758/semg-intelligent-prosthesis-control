"""Decodifica exclusivamente el texto USB del firmware original Handi.

USB imprime getCount() sin map(); E es targetServoPos, no feedback medido.
"""
from dataclasses import dataclass
import re

FIRST = re.compile(r"^Posicion Actual del Motor 1:\s*([+-]?\d+)\s+Motor 2:\s*([+-]?\d+)\s+Motor 3:\s*([+-]?\d+)\s*$")
SECOND = re.compile(r"^Posicion Actual del Motor 4:\s*([+-]?\d+)\s+Motor 5:\s*([+-]?\d+)\s+Servomotor:\s*([+-]?\d+)\s*$")


@dataclass(frozen=True)
class Sample:
    a: int
    b: int
    c: int
    d: int
    f: int
    servo_target: int


class Decoder:
    def __init__(self, max_pair_age=1.5):
        self.max_pair_age = max_pair_age
        self.pending = None

    def reset(self):
        self.pending = None

    def line(self, text, tick):
        text = text.strip()
        if any(token in text for token in ("rst:", "ESP-ROM", "boot:")):
            self.reset()
            return None
        first, second = FIRST.fullmatch(text), SECOND.fullmatch(text)
        if first or second:
            values = tuple(int(v) for v in (first or second).groups())
            if any(not -(2**63) <= v <= 2**63 - 1 for v in values):
                self.reset()
                return None
            if first:
                self.pending = (values, tick)
                return None
            pending = self.pending
            self.reset()
            if pending and 0 <= tick - pending[1] <= self.max_pair_age:
                return Sample(*pending[0], *values)
        elif text.startswith("Posicion Actual del Motor"):
            self.reset()
        return None


class LineBuffer:
    """Acumula fragmentos UART; descarta lineas largas sin aceptar su cola."""
    def __init__(self, limit=2048):
        self.limit = limit
        self.data = bytearray()
        self.discard = False

    def feed(self, chunk):
        lines = []
        for byte in chunk:
            if byte == 10:
                if not self.discard:
                    try:
                        lines.append(self.data.rstrip(b"\r").decode("ascii"))
                    except UnicodeDecodeError:
                        lines.append("")
                else:
                    lines.append("")
                self.data.clear()
                self.discard = False
            elif not self.discard:
                if byte == 0 or len(self.data) >= self.limit:
                    self.data.clear()
                    self.discard = True
                else:
                    self.data.append(byte)
        return lines
