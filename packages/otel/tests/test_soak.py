#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""A program that tells thousands of things a second to a backend that comes
and goes: its memory stays what it was, and it ends in its time.

    python -m pip install -r requirements.txt
    SOAK_SECONDS=600 python test_soak.py
"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
import signal
import socket
import subprocess
import threading
import time
import unittest

import test_otel

SECONDS = int(os.environ.get("SOAK_SECONDS", "45"))
MOODS = ("well", "busy", "slow", "well", "nonsense", "hangs", "gone")


class Moody:
    """A backend that has another mood every second."""

    def __init__(self):
        self.mood, self.kept, self.asked, outer = "well", 0, 0, self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def do_POST(self):
                body, mood = self.rfile.read(int(self.headers["Content-Length"])), outer.mood
                outer.asked += 1
                if mood == "gone":
                    self.connection.shutdown(socket.SHUT_RDWR)
                    self.close_connection = True
                    return
                if mood == "hangs":
                    time.sleep(3)
                if mood == "nonsense":
                    self.wfile.write(os.urandom(300))
                    self.close_connection = True
                    return
                self.send_response(503 if mood == "busy" else 200)
                self.send_header("Content-Length", "0")
                self.end_headers()
                if mood == "slow":
                    time.sleep(0.3)
                outer.kept += mood != "busy" and len(body)

            def log_message(self, *args):
                pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.server.daemon_threads = True
        self.server.handle_error = lambda *_: None
        self.url = f"http://127.0.0.1:{self.server.server_port}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()


def resident(pid):
    with open(f"/proc/{pid}/statm") as f:
        return int(f.read().split()[1]) * os.sysconf("SC_PAGE_SIZE")


class Soak(test_otel.OtelTest):
    def test_memory_stays(self):
        b = Moody()
        p = subprocess.Popen([self.program("soak")], stderr=subprocess.PIPE, text=True, env=self.environment(
            b.url, OTEL_BSP_SCHEDULE_DELAY="200", OTEL_BLRP_SCHEDULE_DELAY="200", OTEL_METRIC_EXPORT_INTERVAL="500",
            OTEL_EXPORTER_OTLP_TIMEOUT="2000"))
        said = []
        reader = threading.Thread(target=lambda: said.extend(p.stderr), daemon=True)
        reader.start()
        memory = []
        for n in range(SECONDS):
            b.mood = MOODS[n % len(MOODS)]
            time.sleep(1)
            self.assertIsNone(p.poll(), said)
            memory.append(resident(p.pid))
        b.mood = "gone"
        began = time.monotonic()
        p.send_signal(signal.SIGTERM)
        p.wait(20 * test_otel.SLOW)
        self.assertLess(time.monotonic() - began, 7 * test_otel.SLOW)
        reader.join(5)
        p.stderr.close()
        third = SECONDS // 3
        middle, last = max(memory[third:2 * third]), max(memory[2 * third:])
        print(f"{b.asked} requests, {b.kept >> 20} MiB kept; resident {memory[0] >> 10} KiB after 1 s, "
              f"at most {middle >> 10} KiB in the middle third and {last >> 10} KiB in the last")
        self.assertGreater(b.kept, 100_000 * SECONDS // 10)
        self.assertLess(last, middle * 1.05 + (1 << 20))
        # (Two queues, and what is on its way.)
        self.assertLess(last, 160 << 20)
        self.assertTrue(any("not delivered" in line for line in said), said[:5])
        # A line a minute and a signal, not one for each request.
        self.assertLess(len(said), 10 + SECONDS // 15)


if __name__ == "__main__":
    unittest.main()
