---
name: nurl
description: Write, check and build programs in NURL, a compiled prefix-notation language (.nu files) that lowers to LLVM IR. Use when a task asks for NURL code, touches .nu files, or needs a NURL program built for Linux, Windows, macOS, WebAssembly, RISC-V/ARM64 or a unikernel.
---

# Writing NURL

NURL is a prefix-notation language unlike the ones you were trained on at
length. Do not write it from memory: read the reference, copy the shape
of a working example, and let the compiler check every draft.

## 1. Get the reference into context

- Cheat sheet (all of the syntax): https://nurl-lang.org/docs/cheat-sheet.md
- Common pitfalls (read before the first draft): https://nurl-lang.org/docs/common-pitfalls.md
- Ownership and borrowing: https://nurl-lang.org/docs/memory-and-ownership.md
- Every docs page as Markdown: https://nurl-lang.org/llms.txt (index) or
  https://nurl-lang.org/llms-full.txt (all pages in one file)
- The grammar (EBNF): https://github.com/nurl-lang/nurl/blob/main/spec/grammar.ebnf

## 2. Use the NURL MCP server when you can

The hosted MCP server needs no auth and no local toolchain:

```bash
claude mcp add --transport http nurl https://play.nurl-lang.org/mcp
```

Its tools:

- `nurl_read_grammar`, `nurl_read_readme`, `nurl_docs` — the spec and prose docs
- `nurl_list_examples` / `nurl_read_example`, `nurl_list_stdlib` / `nurl_read_stdlib`,
  `nurl_api` (a module's signatures), `nurl_grep` — find working code to copy
- `nurl_build_native`, `nurl_build_wasm`, `nurl_build_windows`, `nurl_build_macos`,
  `nurl_build_target`, `nurl_build_unikernel` — compile; each returns the
  compiler diagnostics as `{file, line, col, severity, message}`, and the
  binary (a download URL, or base64 for WebAssembly)
- `nurl_changelog`, `nurl_read_roadmap` — the release notes and the open work

Without MCP, the same build endpoints are plain HTTP:
https://play.nurl-lang.org/openapi.json (OpenAPI 3.1). The hosted service is
public and unauthenticated: never send secrets in source code.

## 3. The loop

1. Find the closest example or stdlib module (`nurl_grep`, `nurl_list_examples`)
   and read it before writing.
2. Write the smallest program that compiles, then grow it.
3. Compile after every change. Locally: `nurlc --check file.nu` for a fast
   parse, type and borrow check; `nurl file.nu && ./file` to build and run.
   Remotely: `nurl_build_native` or `nurl_build_wasm`. The hosted server does
   not run native binaries; `nurl_build_unikernel` with `boot=true` runs the
   program in a virtual machine and returns what it prints.
4. Fix the first diagnostic, not all of them; later ones are often fallout.
5. Before you finish, run the program and compare its output with what the
   task asked for.

## 4. Common first mistakes

- Calls always need parentheses: ``( nurl_print `hello` )``. A bare name is a
  lookup, not a call.
- `^` is return; XOR is `^^` (no space between the carets).
- Every operator takes a fixed number of operands: a and b and c is `& a & b c`.
- A binding is type, name, value: `: i n 0`. It is immutable; `: ~ i n 0` is mutable.
- Struct parameters are copies; declare a parameter `inout` to change the
  caller's value.
- `vec_get` returns an option. `vec_at` returns the element and panics when
  the index is out of range.
- An `Rc` cannot cross to another thread or fiber. Share a read-only value with
  `Arc`, and one that changes with `Locked`.

## 5. When asked to prove it

`nurl --certify prog.nu prog` builds the program and then writes
`prog.cert/`: a certificate of what the program does with memory and what it
never does, checked by Lean's kernel.

- It needs a local toolchain and [elan](https://github.com/leanprover/elan)
  (Lean's version manager). The first certificate on a machine downloads
  Lean and builds the proof library, which takes several minutes; the ones
  after it take seconds.
- Report each claim with the status it has: `proved`, `assumed` (it rests on
  something the certificate names) or `open`. Never report `assumed` or
  `open` as proved.
- The sentences to show the user are in `prog.cert/manifest.json`, under
  `claims[].sentence.en`. `nurl-cert report prog.cert` writes a review
  document. `nurl verify prog.cert --binary prog` checks the certificate again.
- Small programs without `unsafe` functions of their own, over numbers,
  strings and `Vec`s, are the ones most likely to be proved whole;
  https://github.com/nurl-lang/nurl/blob/main/examples/gameoflife.nu is one.

## Install a local toolchain

```bash
curl -fsSL https://nurl-lang.org/install.sh | sh     # Linux, FreeBSD
```

Windows: `irm https://nurl-lang.org/install.ps1 | iex`. macOS: build from
source. Guide:
https://nurl-lang.org/docs/install.md
