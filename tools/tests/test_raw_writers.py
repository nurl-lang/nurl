#!/usr/bin/env python3
"""The functions nurlc makes itself, or declares of the runtime, that are handed
a pointer: which of them safe code may call, and which write through it.

nurlc knows both from lists of names in compiler/nurlc.nu (`__bck_raw_call_l`,
`__raw_writer`). One that is on neither list was taken for harmless: the vector
loads and stores could be called on any text in safe code, and a function over
them that wrote its slice was a reader to every rule (AGORA-2236). So every
such function is named here, and a new one fails until it is.
"""
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
COMPILER = Path(os.environ.get("NURLC", ROOT / "build" / "nurlc"))

# Safe code may call these: each reads its texts up to their NUL and no
# further (nurl_prefetch reads nothing), and writes through none of them.
SAFE = set("""
    access atof atoll getenv nurl_dir_list_open nurl_eprint nurl_eprintln
    nurl_http_perform_full nurl_http_perform_full_to nurl_http_stream_open_to
    nurl_panic nurl_prefetch nurl_print nurl_println nurl_proc_spawn
    nurl_read_file nurl_strdup nurl_tcp_listen nurl_tcp_listen_tls
    nurl_tcp_listen_tls_alpn puts strcmp strdup strlen strncmp strnlen strstr
""".split())

# Only `unsafe` code may call these.
RAW = set("""
    fclose feof fopen fputc fputs fread free fseek ftell fwrite memcmp memcpy
    memmem nurl_block_free nurl_byte_substr nurl_bytes_same nurl_closure_clone
    nurl_closure_drop nurl_closure_own nurl_closure_slice_drop nurl_count_byte
    nurl_fast_atof nurl_free nurl_init nurl_memcpy nurl_memmove nurl_memset
    nurl_peek nurl_poke nurl_proc_run nurl_proc_spawn_write nurl_put_float
    nurl_put_int nurl_realloc nurl_recover nurl_scan_byte3 nurl_strdup_n
    nurl_tcp_read nurl_tcp_tls_add_sni nurl_tcp_tls_reload
    nurl_tcp_tls_require_client_cert nurl_tcp_write nurl_v128_ld nurl_v128_ldn
    nurl_v128_st nurl_v128_stn nurl_v256_ld nurl_v256_st nurl_v512_ld
    nurl_v512_st nurl_vctl_data nurl_vctl_get nurl_vctl_set realpath strtod
""".split())

# Their arguments cannot be written down for a call here: pointers to other
# than bytes, of functions, or a variable count of them.
OTHER = set("""
    nurl_fast_atof_ex nurl_vec_clone nurl_vec_clone_held nurl_vec_drop printf
    nurl_mac_row nurl_p256_mulm nurl_p256_sqrm nurl_x25519_mulm nurl_x25519_sqrm
""".split())

# A raw function that hands `b` to each writer: `b` is what it changes.
WRITERS = {
    "fread": "( fread # s b 1 4 # s 0 )",
    "memcpy": "( memcpy # s b `abcd` 4 )",
    "nurl_memcpy": "( nurl_memcpy # s b `abcd` 4 )",
    "nurl_memmove": "( nurl_memmove # s b `abcd` 4 )",
    "nurl_memset": "( nurl_memset # s b 0 4 )",
    "nurl_poke": "( nurl_poke # s b 0 1 )",
    "nurl_tcp_read": "( nurl_tcp_read 0 # s b 4 )",
    "nurl_v128_st": "( nurl_v128_st b ( nurl_v128_zero ) )",
    "nurl_v128_stn": "( nurl_v128_stn b 4 ( nurl_v128_zero ) )",
    "nurl_v256_st": "( nurl_v256_st b ( nurl_v256_zero ) )",
    "nurl_v512_st": "( nurl_v512_st b ( nurl_v512_zero ) )",
    "nurl_vctl_set": "( nurl_vctl_set # s b 0 1 )",
    "realpath": "( realpath `x` # s b )",
    "nurl_mac_row": "( nurl_mac_row # *i b c 4 # u64 1 )",
    "nurl_p256_mulm": "( nurl_p256_mulm # *i b c c )",
    "nurl_p256_sqrm": "( nurl_p256_sqrm # *i b c )",
    "nurl_x25519_mulm": "( nurl_x25519_mulm # *i b c c )",
    "nurl_x25519_sqrm": "( nurl_x25519_sqrm # *i b c )",
}

ARG = {"i8*": "`ab`", "i64": "64", "i32": "# i32 64", "double": "1.0", "i1": "T",
       "<4 x i32>": "( nurl_v128_zero )", "<4 x i64>": "( nurl_v256_zero )",
       "<8 x i64>": "( nurl_v512_zero )"}


def declared():
    """Each function a program can name that is handed a pointer, with its
    parameters as nurlc declares or defines it."""
    text = (ROOT / "compiler" / "nurlc.nu").read_text(encoding="utf-8")
    named = set(re.findall(r"nurl_sym_def syms `([a-z_0-9]+)` `", text))
    out = {}
    for m in re.finditer(r"(?:declare|define)[^`\n]*@([a-z_0-9]+)\(([^`\n]*)\)", text):
        ps = [p.strip() for p in m[2].split(",") if p.strip()]
        if m[1] in named and any("*" in p or p.startswith("ptr") for p in ps):
            out.setdefault(m[1], ps)
    return out


class RawWriters(unittest.TestCase):
    def nurlc(self, *flags, source):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "p.nu"
            path.write_text(source, encoding="utf-8")
            return subprocess.run([str(COMPILER), *flags, str(path)], capture_output=True,
                                  env=dict(os.environ, NURL_STDLIB=str(ROOT)), timeout=120)

    def test_each_is_named_here(self):
        found = set(declared())
        self.assertGreater(len(found), 60)
        self.assertEqual(found - SAFE - RAW - OTHER, set(),
                         "handed a pointer, and on no list here: is it a writer (__raw_writer)? "
                         "may safe code call it (__bck_raw_call_l)?")
        self.assertEqual((SAFE | RAW | OTHER) - found, set(), "gone from the compiler")

    def test_safe_code_calls_only_the_safe_ones(self):
        for name, ps in sorted(declared().items()):
            if name in OTHER:
                continue
            args = " ".join(next(v for k, v in ARG.items() if p.startswith(k)) for p in ps)
            run = self.nurlc("--check", source=f"@ main → i {{ ( {name} {args} ) ^ 0 }}\n")
            with self.subTest(name=name):
                if name in SAFE:
                    self.assertEqual(run.returncode, 0, run.stderr.decode()[:400])
                else:
                    self.assertNotEqual(run.returncode, 0, "safe code may call it")
                    self.assertIn(b"only an 'unsafe' function may", run.stderr)

    def test_a_writer_is_said_to_write(self):
        fns = [f"unsafe @ w{i} *u b *i c → v {{ {call} }}" for i, call in enumerate(WRITERS.values())]
        run = self.nurlc("--emit-core", source="\n".join(fns) + "\n@ main → i { ^ 0 }\n")
        self.assertEqual(run.returncode, 0, run.stderr.decode()[:400])
        sums = {l.split("\t")[1]: l.split("\t")[3:] for l in run.stdout.decode().splitlines()
                if l.startswith("sum\tw")}
        for i, name in enumerate(WRITERS):
            with self.subTest(name=name):
                said = [v for v in sums[f"w{i}"] if v.startswith("mutates=")]
                self.assertEqual(said, ["mutates=0"], f"{name} writes through what it is handed")


if __name__ == "__main__":
    unittest.main()
