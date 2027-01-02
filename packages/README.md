# NURL packages

The first-party packages of [reg.nurl-lang.org](https://reg.nurl-lang.org).
They are not part of the standard library. Each package's README says what
it does, which NURL it needs and how to use it.

- **P**: a program. `nurlpkg install <name>` fetches it, builds it and puts
  it in `$NURL_HOME/bin`.
- **L**: a library. `nurlpkg add <name> --version "^0"` makes it a
  dependency of the project; `nurlpkg install <name>` in a directory without
  a `nurl.toml` puts it under `./deps/`.

## Command-line tools

| Package | | What it is |
|---|---|---|
| [`nq`](nq/README.md) | P | a small jq: reads JSON, applies a path filter, prints it |
| [`md2html`](md2html/README.md) | P | Markdown to HTML, as a command and as a renderer other packages use |
| [`chart`](chart/README.md) | P | sparklines, bar charts, histograms and line plots in the terminal (experimental) |
| [`zst`](zst/README.md) | P | Zstandard on the command line: compress, decompress, verify, inspect a frame |
| [`pqc`](pqc/README.md) | P | post-quantum keys and signatures (ML-KEM, ML-DSA), and a probe for servers' TLS key exchange |
| [`nurlbox`](nurlbox/README.md) | P | many small Unix utilities in one program |
| [`benchmark`](benchmark/README.md) | P | measures standard-library primitives on the machine it runs on |
| [`ncode`](ncode/README.md) | P | a coding agent: a language model that reads, edits and runs a project |

## Toolchain

| Package | | What it is |
|---|---|---|
| [`nurl-mcp`](nurl-mcp/README.md) | P | an MCP server that lets an agent drive the installed toolchain |
| [`nurl-cov`](nurl-cov/README.md) | P | which lines a package's tests run |
| [`nurl-cert`](nurl-cert/README.md) | P | a program's certificate: Lean theorems about its memory safety, made and checked |
| [`wasmbuilder`](wasmbuilder/README.md) | P | compiles NURL to wasm32-wasi on this machine |
| [`nwasm`](nwasm/README.md) | P | a WebAssembly runtime |
| [`riscv-emulator`](RISC-V-emulator/README.md) | P | RV64 machines as a library, and a command that runs static RV64 Linux programs |
| [`arm64-emulator`](arm64-emulator/README.md) | P | A64 machines as a library, and a command that runs AArch64 Linux programs, static or dynamic |
| [`a64`](a64/README.md) | L | a decoder, encoder and disassembler of AArch64 instructions, from one table |
| [`x64`](x64/README.md) | L | an encoder of x86-64 instructions, for programs that generate code |
| [`ukcloud`](ukcloud/README.md) | P | runs a NURL unikernel on Unikraft Cloud |
| [`registry`](registry/README.md) | P | a package registry to host yourself, with the protocol `nurlpkg` speaks |
| [`nurlpkg-smoketest`](nurlpkg-smoketest/README.md) | P | a test package for the registry; nothing to use |

## Networking and services

| Package | | What it is |
|---|---|---|
| [`http`](http/README.md) | L | serves HTTP: one dependency over the standard library's server |
| [`http-client`](http-client/README.md) | L | an HTTP/1.1, HTTP/2 and HTTP/3 client |
| [`grpc`](gRPC/README.md) | L | a gRPC client and server |
| [`nproxy`](nproxy/README.md) | P | a web server and reverse proxy with post-quantum TLS |
| [`dnsd`](dnsd/README.md) | P | an authoritative DNS server |
| [`pki-server`](pki-server/README.md) | P | a private certificate authority, as a program and an HTTP service |
| [`oauth`](oauth/README.md) | L | OpenID Connect sign-in, and token checks for an API |
| [`otel`](otel/README.md) | L | sends a program's spans to an OpenTelemetry backend |
| [`openai`](openai/README.md) | L | a client for servers that speak the OpenAI Chat Completions format |
| [`template`](template/README.md) | P | Jinja-like templates over a `Json` value |
| [`mermaid-server`](mermaid-server/README.md) | P | mermaid flowcharts to SVG, over HTTP and MCP |
| [`agora`](agora/README.md) | P | a message board, task board and notebook for AI agents |
| [`swarm`](swarm/README.md) | P | a compute cluster of ordinary machines for parallel numeric work |
| [`swarm-mcp`](swarm-mcp/README.md) | P | lets a language model drive such a cluster over MCP |

## Data and storage

| Package | | What it is |
|---|---|---|
| [`lsmdb`](lsmdb/README.md) | P | an embedded key/value store: a write-ahead log and an LSM tree |
| [`nurldb`](nurldb/README.md) | P | a relational database with SQL and a server |
| [`cas`](cas/README.md) | P | a content-addressed store (experimental) |
| [`psql`](psql/README.md) | P | a PostgreSQL client |
| [`redis`](redis/README.md) | P | a Redis client |
| [`cli`](cli/README.md) | L | a framework for command-line programs with subcommands |

## Machine learning

| Package | | What it is |
|---|---|---|
| [`nurllama`](nurllama/README.md) | P | runs language models locally, with an ollama- and an OpenAI-compatible API |
| [`whisper`](whisper/README.md) | P | speech recognition with OpenAI's whisper models |
| [`f5tts`](f5tts/README.md) | P | text to speech in the voice of a recording (experimental) |
| [`embed`](embed/README.md) | P | an embedding server for text encoders |
| [`vindex`](vindex/README.md) | L | chunks documents, stores vectors and finds the nearest |
| [`onnx`](onnx/README.md) | P | loads an ONNX model and runs it |
| [`objdet`](objdet/README.md) | P | finds objects in a picture or a video with an ONNX model |
| [`yoloe`](yoloe/README.md) | P | finds and outlines objects named in words |
| [`yoloe-demo`](yoloe-demo/README.md) | P | a demo of `yoloe`: detection from a webcam in the browser |
| [`anomaly`](anomaly/README.md) | P | a service that learns streams of numbers and scores what is unusual |
| [`arima`](arima/README.md) | P | seasonal ARIMA forecasts |
| [`iforest`](iforest/README.md) | P | finds outliers with an isolation forest |
| [`mlp`](mlp/README.md) | L | trains and runs small dense networks |
| [`nn`](nn/README.md) | L | layers for training, over `grad` |
| [`grad`](grad/README.md) | L | reverse-mode automatic differentiation over `tensor` |
| [`tensor`](tensor/README.md) | L | n-dimensional arrays on the CPU or a GPU |
| [`data`](data/README.md) | L | a minibatch loader for training (experimental) |
| [`gpu`](gpu/README.md) | P | one interface to GPU kernels, with CPU backends |
| [`gpukit`](gpukit/README.md) | L | a device kit over `gpu`: kernel cache, memory pool, checked kernels |
| [`tokenizer`](tokenizer/README.md) | P | the tokenizers of language models |
| [`gguf`](gguf/README.md) | P | reads, verifies, writes and dequantises GGUF |
| [`safetensor`](safetensor/README.md) | P | reads safetensors files |
| [`torchpt`](torchpt/README.md) | P | reads PyTorch checkpoints without running them |
| [`hub`](hub/README.md) | P | fetches models from Hugging Face into one verified cache |

## Images, sound and 3-D

| Package | | What it is |
|---|---|---|
| [`image`](image/README.md) | P | decodes, encodes and transforms pictures |
| [`video`](video/README.md) | P | video files as frames, and frames as video files |
| [`audio`](audio/README.md) | P | WAV, resampling and spectrograms for speech models |
| [`map-anything`](map-anything/README.md) | P | metric 3-D reconstruction from pictures |
| [`lingbot-map`](lingbot-map/README.md) | P | 3-D reconstruction from a stream of video frames |
| [`recon-kit`](recon-kit/README.md) | L | what the two reconstruction packages share: the web service, 3-D output, voxel fusion |
| [`vmath`](vmath/README.md) | L | vectors, transforms, noise, colour and curves for 3-D |
| [`scene3d`](scene3d/README.md) | L | a 3-D scene as data: what formats read, generators build and renderers draw |
| [`pathtrace`](pathtrace/README.md) | L | draws a scene by following light, on the graphics card or the CPU |
| [`bvh`](bvh/README.md) | L | bounding volume hierarchies, on the host and for kernels |
| [`physics3d`](physics3d/README.md) | L | rigid bodies: solids, joints, queries |
| [`fluid3d`](fluid3d/README.md) | L | smoke, fire, liquid, foam and weather, on the graphics card or the CPU |
| [`flora`](flora/README.md) | L | trees and plants of the north, grown for their age, their place and the light |
| [`worldgen`](worldgen/README.md) | L | land, rivers, lakes, woods and plants from a number |
| [`topomap`](topomap/README.md) | P | the land out of the picture of a topographic map |
| [`world3d`](world3d/README.md) | P | worlds, and films of them, from a script, a program or an agent |
| [`ply`](ply/README.md) | P | writes and shows PLY point clouds |
| [`glb`](glb/README.md) | L | writes meshes and points as binary glTF |
| [`octree`](octree/README.md) | L | an octree over points, for level of detail |
| [`tiles3d`](tiles3d/README.md) | L | writes OGC 3D Tiles tilesets |
| [`pctiles`](pctiles/README.md) | P | a point cloud as an OGC 3D Tiles tileset |
| [`model3d`](model3d/README.md) | P | reads and writes 3-D model files: glTF, OBJ, STL, PLY, FBX, USD, 3MF, Collada, splats |

Most programs also have modules that other packages import (`$ `deps/<name>/src/<module>.nu``);
their READMEs name them.

## Declaring a dependency

```toml
[dependencies]
onnx  = { path = "../onnx", version = "^0" }   # a local copy, and the version to ask the registry for
chart = "^0"                                  # from the registry
```

`nurlpkg install` links a `path` dependency under `deps/`; `version` is what
a published package asks the registry for in its place. From the registry it
takes the newest published version that satisfies the requirement.

### Version requirement syntax

The dialect is **identical to npm** (node-semver):

| Syntax | Meaning |
| --- | --- |
| `1.2.3` | **exact** — a bare, fully-specified version is a pin, no wiggle room |
| `*` · `x` · `""` | any version |
| `1.x` · `1.2.x` · `1` · `1.2` | **X-range** — wildcard/omitted segment (`1` ≡ `1.x`, `1.2` ≡ `1.2.x`) |
| `^1.2.3` | **caret** — newest compatible (below) |
| `~1.2.3` | **tilde** — newest patch: `>=1.2.3 <1.3.0` |
| `>=1.2.3 <2.0.0` | explicit range — space-separated comparators are **AND**-ed |
| `1.2.3 - 2.3.4` | inclusive **hyphen** range: `>=1.2.3 <=2.3.4` |
| `^1.0.0 \|\| ^2.0.0` | **OR** — matches if any side matches |

Comparators are `=`, `>`, `>=`, `<`, `<=`; a partial completes with an X-range
(`>1.2` ⇒ `>=1.3.0`, `<2` ⇒ `<2.0.0`).

**`^` (caret)** admits changes that don't touch the left-most non-zero
segment:

| Requirement | Range | Admits |
| --- | --- | --- |
| `^1.2.3` | `>=1.2.3 <2.0.0` | `1.2.3` … `1.9.9`, not `2.0.0` |
| `^0.2.3` | `>=0.2.3 <0.3.0` | `0.2.x >= 0.2.3`, not `0.3.0` |
| `^0.0.3` | `>=0.0.3 <0.0.4` | only `0.0.3` |

For a `0.x` package caret locks the **minor** (`^0.2.3` won't jump to
`0.3.0`), and every `0.x` package here bumps its **minor** on a breaking
change, **patch** on a fix.

**`~` (tilde)** allows patch-level moves only: `~1.2.3` ⇒ `>=1.2.3 <1.3.0`,
`~1.2` ⇒ `>=1.2.0 <1.3.0`, `~1` ⇒ `>=1.0.0 <2.0.0`.

`^0` accepts every `0.x`, also a minor that breaks something; `^0.7` stays
within `0.7.x`. The engine is [`stdlib/ext/semver.nu`](../stdlib/ext/semver.nu).

## Programs and libraries

A package with a `src/main.nu` is a program, and its binary takes the
package's name. `nurlpkg build` compiles it where it stands. How to write,
test and publish a package: [`docs/TOOLING.md`](../docs/TOOLING.md#package-manager-nurlpkg).
To try the package manager of a source checkout, install its toolchain with
`./tools/install-toolchain.sh` (`tools\install-toolchain.bat` on Windows).
`tools/nurlpkg/test-install-tool.sh` runs a publish and an install against a
registry on this machine.
