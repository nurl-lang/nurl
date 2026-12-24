"""Writes tests/libpq_frames.txt: what libpq sends for a set of calls, what
the server answers it, and the cells libpq reads from that.

    PSQL_TEST_PORT=… PSQL_TEST_USER=… PSQL_TEST_PASSWORD=… \\
        python3 tools/capture_libpq.py > tests/libpq_frames.txt

libpq talks to the server through a socket in between that keeps the bytes.
Lines: `> NAME HEX` from the client, `< NAME HEX` from the server, and
`= NAME ROW COLUMN TYPE-OID HEX` (`-` for NULL) a cell.
"""
import ctypes as C
import os
import socket
import struct
import threading
import time

HOST, PORT = os.environ.get("PSQL_TEST_HOST", "127.0.0.1"), int(os.environ["PSQL_TEST_PORT"])
sent, got = [], []


def pump(src, dst, keep):
    while True:
        try:
            data = src.recv(65536)
        except OSError:
            data = b""
        if not data:
            try:
                dst.shutdown(socket.SHUT_WR)
            except OSError:
                pass
            return
        keep.append(data)
        dst.sendall(data)


def serve(listener):
    while True:
        a, _ = listener.accept()
        b = socket.create_connection((HOST, PORT))
        threading.Thread(target=pump, args=(a, b, sent), daemon=True).start()
        threading.Thread(target=pump, args=(b, a, got), daemon=True).start()


listener = socket.create_server(("127.0.0.1", 0))
threading.Thread(target=serve, args=(listener,), daemon=True).start()

pq = C.CDLL("libpq.so.5")
for f, res in {"PQconnectdb": C.c_void_p, "PQexec": C.c_void_p, "PQexecParams": C.c_void_p, "PQprepare": C.c_void_p,
               "PQexecPrepared": C.c_void_p, "PQdescribePrepared": C.c_void_p, "PQdescribePortal": C.c_void_p,
               "PQclosePrepared": C.c_void_p, "PQclosePortal": C.c_void_p, "PQgetResult": C.c_void_p, "PQcancelCreate": C.c_void_p,
               "PQgetvalue": C.c_void_p, "PQerrorMessage": C.c_char_p, "PQresultErrorMessage": C.c_char_p}.items():
    getattr(pq, f).restype = res


def p(x):
    return C.c_void_p(x)


def connect(more=""):
    c = pq.PQconnectdb(("host=127.0.0.1 port=%d user=%s password=%s dbname=%s gssencmode=disable %s" % (
        listener.getsockname()[1], os.environ["PSQL_TEST_USER"], os.environ.get("PSQL_TEST_PASSWORD", ""),
        os.environ.get("PSQL_TEST_DB", "postgres"), more)).encode())
    assert pq.PQstatus(p(c)) == 0, pq.PQerrorMessage(p(c))
    return c


def record(name, call):
    time.sleep(0.05)
    sent.clear()
    got.clear()
    r = call()
    time.sleep(0.05)
    print(">", name, b"".join(sent).hex())
    return r


def answer(name, res, fails=False):
    print("<", name, b"".join(got).hex())
    assert fails or pq.PQresultStatus(p(res)) in (1, 2), pq.PQresultErrorMessage(p(res))
    for r in range(pq.PQntuples(p(res))):
        for k in range(pq.PQnfields(p(res))):
            n = pq.PQgetlength(p(res), r, k)
            v = "-" if pq.PQgetisnull(p(res), r, k) else C.string_at(pq.PQgetvalue(p(res), r, k), n).hex() or "''"
            print("=", name, r, k, pq.PQftype(p(res), k), v)


def arrays(params):
    n = len(params)
    vals = (C.c_char_p * n)(*[v for _, v, _ in params])
    lens = (C.c_int * n)(*[len(v or b"") for _, v, _ in params])
    return n, vals, lens, (C.c_int * n)(*[f for _, _, f in params])


INT4 = (23, struct.pack(">i", -7), 1)
INT8 = (20, struct.pack(">q", 1 << 40), 1)
FLOAT8 = (701, struct.pack(">d", -2.5), 1)
TEXT = (25, "naïve".encode(), 0)
NULL = (25, None, 0)
CELLS = b"""SELECT (-2)::int2, 7::int4, 1099511627776::int8, 1.5::float4, -2.5::float8, true, false, 26::oid, '\\x00ff'::bytea,
'00112233-4455-6677-8899-aabbccddeeff'::uuid, date '2024-02-29', timestamp '2024-02-29 12:34:56.789', NULL::int4, ''::text, 'x'::text"""

c = connect("sslmode=disable")
answer("query", record("query", lambda: pq.PQexec(p(c), b"SELECT 1 AS one, 'two' AS two, NULL AS three")))
record("script", lambda: pq.PQexec(p(c), b"CREATE TEMP TABLE t (a int, b text); INSERT INTO t VALUES (1, 'x')"))
record("parse", lambda: pq.PQprepare(p(c), b"nurl_s0", b"SELECT $1::int4, $2::int8, $3::float8, $4::text, $5::text", 0, None))
record("describe", lambda: pq.PQdescribePrepared(p(c), b"nurl_s0"))
n, vals, lens, fmts = arrays([INT4, INT8, FLOAT8, TEXT, NULL])
answer("bind", record("bind", lambda: pq.PQexecPrepared(p(c), b"nurl_s0", n, vals, lens, fmts, 1)))
record("close", lambda: pq.PQclosePrepared(p(c), b"nurl_s0"))
record("close-portal", lambda: pq.PQclosePortal(p(c), b"nurl_p1"))
n, vals, lens, fmts = arrays([INT4, TEXT])
answer("once", record("once", lambda: pq.PQexecParams(p(c), b"SELECT $1, $2", 2, (C.c_uint * 2)(23, 25), vals, lens, fmts, 1)))
answer("cells", record("cells", lambda: pq.PQexecParams(p(c), CELLS, 0, None, None, None, None, 1)))
answer("cells-text", record("cells-text", lambda: pq.PQexecParams(p(c), CELLS, 0, None, None, None, None, 0)))
answer("error", record("error", lambda: pq.PQexec(p(c), b"SELECT 1/0")), True)


def copy_in(end):
    pq.PQexec(p(c), b"COPY t FROM STDIN")

    def go():
        pq.PQputCopyData(p(c), b"1\tone\n", 6)
        pq.PQputCopyEnd(p(c), end)
        while pq.PQgetResult(p(c)):
            pass
    return go


record("copy-done", copy_in(None))
record("copy-fail", copy_in(b"no more"))
record("terminate", lambda: pq.PQfinish(p(c)))

c = connect("sslmode=disable")
pq.PQsendQuery(p(c), b"SELECT pg_sleep(10)")
cc = pq.PQcancelCreate(p(c))
record("cancel", lambda: pq.PQcancelBlocking(p(cc)))
pq.PQfinish(p(c))
time.sleep(0.05)
sent.clear()
pq.PQfinish(p(connect("sslmode=disable application_name=nurl client_encoding=UTF8")))
time.sleep(0.05)
start = b"".join(sent)
print(">", "startup", start[:struct.unpack(">i", start[:4])[0]].hex())
sent.clear()
pq.PQfinish(p(connect("sslmode=require")))
time.sleep(0.05)
print(">", "ssl", sent[0][:8].hex())
