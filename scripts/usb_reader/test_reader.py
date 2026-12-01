import csv
from pathlib import Path
import queue
import tempfile
import threading
import unittest
from unittest.mock import patch

from telemetry import Decoder, LineBuffer, Sample
import monitor

L1 = "Posicion Actual del Motor 1: 0\t Motor 2: -2\t Motor 3: 0"
L2 = "Posicion Actual del Motor 4: 1\t Motor 5: -4\t Servomotor: 0"


class DecoderTests(unittest.TestCase):
    def test_actual_usb_capture(self):
        decoder = Decoder()
        self.assertIsNone(decoder.line("Dato pulgar F: 592\t Nucleo: 1", 1))
        self.assertIsNone(decoder.line(L1, 1))
        self.assertEqual(decoder.line(L2, 1.1), Sample(0, -2, 0, 1, -4, 0))
        self.assertIsNone(decoder.line(L2, 1.2))  # sin repetir primera mitad

    def test_missing_or_old_half(self):
        decoder = Decoder()
        self.assertIsNone(decoder.line(L2, 1))
        decoder.line(L1, 1)
        self.assertIsNone(decoder.line(L2, 3))

    def test_new_first_half_replaces_old(self):
        decoder = Decoder()
        decoder.line(L1, 1)
        decoder.line(L1.replace("1: 0", "1: 20"), 1.1)
        self.assertEqual(decoder.line(L2, 1.2).a, 20)

    def test_bad_half_and_reset_do_not_mix_samples(self):
        for bad in ("Posicion Actual del Motor 1: BAD", "rst:0x1 boot:0x13"):
            decoder = Decoder()
            decoder.line(L1, 1)
            decoder.line(bad, 1.1)
            self.assertIsNone(decoder.line(L2, 1.2))

    def test_bluetooth_angles_are_not_accepted_as_counts(self):
        self.assertIsNone(Decoder().line("130J104J110J88J121J26J0", 1))

    def test_signed_64_bit_range(self):
        decoder = Decoder()
        decoder.line(L1.replace("1: 0", f"1: {-2**63}"), 1)
        self.assertEqual(decoder.line(L2, 1.1).a, -2**63)
        decoder.line(L1.replace("1: 0", f"1: {2**63}"), 2)
        self.assertIsNone(decoder.line(L2, 2.1))

    def test_partial_bytes_and_crlf(self):
        buffer = LineBuffer()
        payload = (L1 + "\r\n" + L2 + "\n").encode()
        lines = []
        for byte in payload:
            lines.extend(buffer.feed(bytes([byte])))
        self.assertEqual(lines, [L1, L2])

    def test_overlong_or_binary_line_is_discarded(self):
        buffer = LineBuffer(limit=80)
        self.assertEqual(buffer.feed(b"x" * 81 + L1.encode() + b"\n"), [""])
        self.assertEqual(buffer.feed(b"\x00" + L1.encode() + b"\n"), [""])
        self.assertEqual(buffer.feed(b"\xff\n"), [""])
        self.assertEqual(buffer.feed(L1.encode() + b"\n"), [L1])

    def test_worker_only_receives_and_records(self):
        stop = threading.Event()
        events = queue.Queue()
        class ReceiveOnlySerial:
            def __init__(self, **kwargs):
                self.chunks = [b"Dato pulgar F: 592\r\n", (L1 + "\r\n" + L2 + "\r\n").encode()]
                self.is_closed = False
                self.opened = False
            @property
            def in_waiting(self):
                return len(self.chunks[0]) if self.chunks else 0
            def open(self):
                self.opened = True
            def read(self, size):
                chunk = self.chunks.pop(0)
                if not self.chunks:
                    stop.set()
                return chunk
            def write(self, data):
                raise AssertionError("El lector no debe transmitir")
            def close(self):
                self.is_closed = True
        device = ReceiveOnlySerial()
        with tempfile.TemporaryDirectory() as folder:
            with patch.object(monitor, "ROOT", Path(folder)), patch.object(monitor.serial, "Serial", return_value=device):
                monitor.receive("COM_TEST", stop, events)
            files = list((Path(folder) / "resultados" / "usb").glob("*.csv"))
            self.assertEqual(len(files), 1)
            with files[0].open(encoding="utf-8", newline="") as stream:
                rows = list(csv.DictReader(stream))
            self.assertEqual(len(rows), 1)
            self.assertEqual(rows[0]["B_counts"], "-2")
            self.assertEqual(rows[0]["E_target_deg"], "0")
            self.assertTrue(rows[0]["received_at"].endswith("-05:00"))
        self.assertTrue(device.opened and device.is_closed)
        messages = []
        while not events.empty():
            messages.append(events.get())
        self.assertFalse(any(kind == "error" for kind, _ in messages))
        self.assertEqual(sum(kind == "sample" for kind, _ in messages), 1)


if __name__ == "__main__":
    unittest.main()
