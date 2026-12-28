#!/usr/bin/env python3
"""tests/echo_server.py — tiny TCP echo server for tests/socket.sh.

Usage: echo_server.py PORT

Listens on 127.0.0.1:PORT forever. Each accepted connection echoes one
recv back to the sender and then closes, so a client's second read sees
EOF — exactly the behaviour tests/guests/socktest.s expects. Used as
the common host-side peer for BOTH the qemu-aarch64 reference run and
the emulator run, so their outputs are comparable byte-for-byte.
"""
import socket
import sys

port = int(sys.argv[1])
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", port))
s.listen(4)
while True:
    c, _ = s.accept()
    try:
        d = c.recv(65536)
        if d:
            c.sendall(d)
    finally:
        c.close()
