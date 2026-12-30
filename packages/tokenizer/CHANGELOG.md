# Changelog

## [0.7.4] — 2026-12-30

### Performance

- **merges.txt is read in proportion to its size** (AGORA-2080). Each line measured all of the file before it: 16 seconds for 280,000 lines, 0.03 now.

## [0.7.3] — 2026-12-29

### Changed

- `_tk_pretoken_len*`, which the tests call too, are named with one underscore,
  and a character is decoded with `utf8_decode_at`, as the next NURL release
  asks. No behaviour changed.

## [0.7.2] — 2026-12-28

Requires NURL 0.106.0.

### Added

- `PRE_GPT4O` (AGORA-1933): the pre-split of GPT-4o's tokenizer, `gpt-4o` and
  `llama4` in a GGUF (Llama 4, Muse Glimmer). tekken's words, each with a
  contraction right after it (`don't` is one pre-token), and digits up to
  three at a time from the left.

### Fixed

- A contraction with a long s (`a'ſ`) is one, as in the regexes, which fold
  case.

## [0.7.1] — 2026-12-23

Requires NURL 0.106.0.

### Performance

- **BPE encoding takes time in proportion to the text, however long a word is**
  (AGORA-1419). Every merge looked up all the pairs of its word again, by the
  text of each: a run of 8 000 letters took 0.8 seconds, and takes about
  a millisecond now. Ordinary text encodes four to five times faster with the
  splits of qwen2, llama3 and tekken, three times with gemma4's, since a rule is
  found by the numbers of its two pieces and not by their text. The ids are the
  same.
- The merge rules take less memory: some 110 bytes less each, 30 MB for a
  vocabulary with 280 000 of them.

## [0.7.0] — 2026-12-23

Requires NURL 0.106.0 (`uc_is_upper`, `uc_is_lower`); an older toolchain keeps
0.6.4, which `^0.6` goes on selecting.

### Added

- `PRE_TEKKEN` and `PRE_TEKKEN3` (AGORA-1480): the pre-splits of Mistral's
  tokenizers, `tekken` and `tekken-num3` in a GGUF. A word also ends where
  the case turns from lower to upper (`camelCase` is two pre-tokens), a
  punctuation run takes a `/` among the newlines after it, a digit is a
  pre-token of its own, or with `PRE_TEKKEN3` digits go in threes from the
  right (`1234567` is 1, 234, 567). A pre-token that is a whole vocabulary
  piece is that piece.

### Fixed

- White space of more than one byte (U+3000, U+00A0) before a word: every
  pre-split cut the last byte off the run, in the middle of the character, where
  the regex leaves the whole last character to the word.

### Changed

- A program with this package links in seconds rather than minutes: the
  Unicode tables it reads are text in NURL 0.106.0 (AGORA-1513).

## [0.6.4] — 2026-12-07

### Added

- `PRE_QWEN4`: Qwen3.5's pre-split (the combining-mark split, single
  digits) with a whole-piece vocabulary lookup before merging, the
  `ignore_merges` of Qwen4's tokenizer. `anjutnya` is one token (155791),
  as HF's tokenizer gives it.

## [0.6.3] — 2026-12-07

### Fixed

- The byte-level BPE pre-split of qwen2, llama3 (and GLM-4.x / 5.x) and
  qwen35 attaches a lead character of any width to the letters after
  it. Their regex, `[^\r\n\p{L}\p{N}]?\p{L}+`, lets a run of letters
  open with one character that is no letter, digit or newline. The
  split looked for the letters one byte after that character's start,
  so a lead of two or more bytes in UTF-8 never qualified, and the
  character became a pre-token of its own: a CJK comma or exclamation
  mark (`，世界` came out as `，` and `世界`), French quotes (`«Bonjour`)
  and a combining accent before letters. Different pre-tokens merge into
  different ids. On LLaDA2.1-mini's vocabulary, `你好，世界！今天天气真好。`
  gave 8 ids where Hugging Face's tokenizers gives 6. The split now looks
  for the letters after the whole lead character.
  `tests/presplit_test.sh` holds the three splits against the same
  regexes run by Python's `regex` module, on ten lines that need no
  download. Before this fix 19 of its 30 splits matched; now all 30 do.

## [0.6.2] — 2026-12-05

### Added

- The gemma4 tokenizer, `PRE_GEMMA4`, as llama.cpp's
  `LLAMA_VOCAB_TYPE_BPE` with the gemma4 pre-type reads it. A space
  becomes `▁` with no prefix added. The text splits into newline runs and
  the runs between them, and a newline run that is a piece of its own
  stays whole. The rest is BPE over the raw UTF-8 characters by merge rank
  (lowest first, leftmost on ties). An unmerged symbol falls back to its
  `<0xNN>` byte pieces, and a byte the vocabulary has no piece for is
  dropped. Decoding turns `▁` back into spaces and byte pieces into their
  bytes. On Erebus-RP-Engine-26B-A4B's 262144-piece vocabulary, 25 strings
  (CJK, Devanagari, Cyrillic, emoji, astral-plane letters, CRLF, tabs,
  long runs, inline special tokens) tokenise exactly as `llama-tokenize`
  does.
- `tok_id_of t text`: the id of the piece whose stored text is exactly
  `text`, or -1. nurllama uses it to find a vocabulary's turn-end tokens.

## [0.6.1] — 2026-11-11

### Fixed

- `README.md` and the test data `tests/data/unigram_corpus.txt` and
  `tests/data/unigram_golden.txt` have LF line ends in the tarball. 0.6.0
  was packed from a checkout that held them with CRLF, so the registry's
  files differed from the repository's. No code changed.

## [0.6.0] — 2026-11-07

### Added

- **`PRE_LLAMA3`: the pre-tokenizer of llama3 (llama.cpp `llama-bpe`),
  GLM-4.x and GLM-5.x** (`tokenizer.ggml.pre = llama-bpe` / `glm4` /
  `glm5`). qwen2's split with digits
  grouped up to three (`\p{N}{1,3}` where qwen2 reads `\p{N}`), and the
  BPE's `ignore_merges`: a pre-token that is a whole vocabulary piece is
  that piece, whatever the merges would make of it — what GLM's
  `tokenizer.json` and llama.cpp both say. Checked against HF `tokenizers`
  on the GLM-5.3 vocabulary (English, accents, CJK mixed with Latin,
  runs of spaces, numbers and code). Agora #513.

## [0.5.0] — 2026-11-06

Requires NURL 0.89.0 (stdlib/std/unicat.nu's `uc_is_mark`).

### Added

- **`PRE_QWEN35`: the pre-tokenizer of Qwen3.5 and Qwen3.8**
  (`tokenizer.ggml.pre = qwen35`). It is qwen2's split with combining
  marks in the word class: `[\p{L}\p{M}]+` where qwen2 reads `\p{L}+`,
  and a mark is not punctuation. Under qwen2's rules a word with a
  combining vowel sign or accent (Devanagari, decomposed Latin) was cut at
  every mark. Checked against HF `tokenizers` on English, accented,
  Devanagari, polytonic Greek, half-width and Arabic-digit text.

### Known issues

- HF normalises the input to NFC before it splits (qwen2's and qwen35's
  `tokenizer.json` both say `NFC`); this package does not. Text that
  is already composed — nearly all text — tokenises the same; a
  decomposed accent (`e` + U+0301) gives other ids than HF's.

## [0.4.7] — 2026-10-21

### Fixed

- Installable as a dependency: the sources in `src/` imported their siblings as
  `src/<name>.nu`, which resolves only with the package root as the working
  directory, not under a consumer's `deps/tokenizer/`. They are written relative to
  the importing file (`<name>.nu`) now, which resolves in both layouts.

## [0.4.6] — 2026-10-15

### Added

- `tok_empty`: a tokenizer with no vocabulary, for an engine record built
  before its model's tokenizer is loaded (nurllama's blank engine).

## [0.4.5] — 2026-10-14

Requires NURL 0.73.0 with `map_get_with` (stdlib/std/hashmap.nu) and
stdlib/std/unicat.nu.

### Fixed

- The BPE pre-tokenizers (GPT-2 and qwen2) classify characters as HF's
  regexes do: `\p{L}`, `\p{N}` and `\s` by Unicode category. Every
  non-ASCII byte counted as a letter, so `(§`, `«q»`, `½`, Arabic digits or a
  no-break space split differently from the model's own tokenizer — 7 of 15
  texts under qwen2 and the GPT-2 split of this repository's docs gave other
  ids than HF `tokenizers`; all match now, at the same speed.

### Changed

- No `unsafe` function is left. The piece and merge-rank maps own copies of
  their keys (`( HashMap String i )`) and are looked up by a borrowed `s`
  with `map_get_with`, nothing allocated; they used to be keyed by views of
  the tokenizer's own strings.

## [0.4.4] — 2026-10-14

Requires NURL 0.73.0.

### Changed

- A tokenizer's state is built as a plain struct and shared frozen in its `Arc`: encode, decode and the accessors read it through `arc_get`, with no lock and no raw pointer. Text is walked through slices (`slice_byte`, `slice_window`, `string_push_window`, `slice_bytes_eq` — NURL 0.73.0), so a probe or a byte read can no longer run past the text. Encodings are bit-identical and as fast (a 400 kB SPM / BPE / Unigram run against the previous version).
- 42 fewer functions are `unsafe` than in 0.4.3 (1 left: `tok_build`, whose lookup maps are keyed by views of the tokenizer's own strings).

## [0.4.3] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.4.2 does not compile under it.

### Changed

- `Tok` and `Unigram` keep their state in an `Arc` (stdlib/std/arc.nu)
  instead of an `rcbox`. The share and drop hooks are ordinary safe
  functions — the Arc does the counting — and so are the constructors that
  build one from a whole value; every copy is still the same state, and
  its last owner releases it.
- 2 fewer functions are `unsafe` than in 0.4.2.

## [0.4.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.4.1 does not compile under 0.72.0. The functions that do are
declared `unsafe`. Bytes of a string are read through a bounds-checked
`Slice` of it (`slice_of_str`, `slice_byte`), where `nurl_str_at`
trusted the length its caller passed. No change in behaviour.

Byte-level BPE encoding is linear in the text. Both pre-tokenizers
(GPT-2's and qwen2's) and the word merger read the text through a view
measured once per encode, where each of them measured it again from its
start on every byte (`nurl_str_get`): encoding 1.2 MB of text took 50.7
s and now takes 0.37 s, with the same ids. SentencePiece emission reads
the same view.

SentencePiece encoding is O(n log n): the bigram merge keeps every
candidate pair in a max-heap and looks up only the two pairs each merge
creates (llama.cpp's llm_tokenizer_spm), where it rescanned every pair
for every merge; and the text is split into characters through
utf8_decode_at over a view measured once, where utf8_decode measured the
whole text per character. A 99 KB text took 222 s and now 0.05 s past
the vocabulary load; 1.2 MB, which would have taken hours, 0.9 s. The
same ids, ties included (highest score, leftmost first).

## [0.4.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.4.0 does
not compile under 0.71.0.

## [0.4.0] — 2026-10-03

Nothing is released by hand any more.

- `Tok` and `Unigram` are handles instead of `*Tok` / `*Unigram` pointers:
  every copy is the same tokenizer, and the last owner releases its
  vocabulary, merge table and maps. `tok_build`, `tok_from_hf`,
  `tok_from_tokenizer_json` → `!Tok String`; `uni_load` → `!Unigram String`;
  every operation takes the handle. `tok_free` / `uni_free` are optional
  early releases.
- `tok_build` takes its four vectors (`sink`); a rejected vocabulary lets
  go of them with the error instead of freeing them by hand.
- New: `tok_piece_str` — a piece's text as stored in the vocabulary
  (borrowed), for callers that read the private `_tk_piece_data`.
- Every `string_free` / `vec_free` / `json_free` / `args_free` in the
  library, the CLI and the tests is gone. The charsmap matcher's 8-byte
  result cell is an `inout` integer. Encoding runs 0.3–0.5 % fewer
  instructions, decoding and Unigram stay within ±0.3 % (whisper / gemma /
  bge-m3 vocabularies), with identical ids and text.

## 0.3.3

`tok_free` and `uni_free` take **`sink`** parameters: a free function must consume the
handle it releases, so the compiler-ownership hardening in the toolchain
(#1107) can prove the caller cannot use it again. The change landed in the
monorepo with that PR but this package was never republished, so the
registry kept serving 0.3.2 — the same source minus this one keyword. No
behaviour change; republished so dependents built against the monorepo
(whisper 1.2.0, embed 0.4.0) pass the publish gate's byte-identity check.

## 0.3.2

Unigram encoding was quadratic in the length of the text, twice over.

- **The Viterbi inner loop no longer copies or re-hashes a substring per
  candidate piece.** For every (start, end) pair on a character boundary
  it built the substring into a scratch `String` and looked that up in a
  `HashMap s i` — a copy, a full re-hash of the copy, and a `strcmp`
  per probe. It now keeps ONE rolling FNV-1a per start position,
  extended a byte at a time as the end advances, and probes an
  open-addressed table that stores each piece's hash beside its id: no
  copy, no re-hash, and a `memcmp` against the raw text only once the
  64-bit hashes already agree. The `HashMap` stays for the cold callers.

  The table interleaves hash and id in ONE array rather than keeping two
  parallel ones. At 250 k pieces it is 8 MB, so every probe is a cache
  miss by construction, and two arrays make it two misses for what fits
  in a single 64-byte line. Interleaving them: sixteen 120-word texts in
  one request, **154 → 101 ms** end to end.

- **The byte accessors in the hot loops are the O(1) ones.** The Viterbi
  scan, the FNV loop, and `uni_encode`'s lstrip/rstrip whitespace walks
  indexed with `nurl_str_get`, which re-runs `strlen` on every call for
  its bounds check — exactly the trap `stdlib/core/string.nu` documents
  above `nurl_str_at`, and exactly as quadratic as it warns. On a
  2000-word text `__strlen_avx2` was **41 % of the whole embedding
  request**, model forward included. Hoisting the length and indexing
  with `nurl_str_at` is the documented fix.

  Together, on a 2000-word text through packages/embed on a 4090:
  tokenize + forward **134 → 76 ms**, of which the forward is 64 ms —
  so tokenizing went from ~70 ms to ~12 ms. Token output is unchanged:
  all 27 lines of the multilingual corpus stay token-identical to
  Hugging Face `tokenizers`, and the ASan pass stays clean.

  Tokenizing is still the largest non-GPU term in an embedding request
  for short-to-medium texts; the remaining cost is the Viterbi's own
  `n × max_piece` probe count, which wants a trie rather than a hash
  table to prune. That is not done here.

## 0.3.0

Unigram engine (`src/unigram.nu`) — the Hugging Face tokenizer.json
Unigram family (XLM-RoBERTa, BGE, multilingual-e5, …):

- **Precompiled charsmap normalizer**: the sentencepiece NFKC-style
  replacement table, decoded from the file's base64 blob into a
  darts-clone double-array trie and applied by longest match.
- **Metaspace pre-tokenization** with HF's exact prepend rule (no double
  ▁ when the text already starts with one) and the Replace space-run
  collapse.
- **True Unigram Viterbi** over piece log-probabilities (greedy bigram
  merging does not reproduce it), unknown chars at min_score − 10 with
  consecutive unknowns fused, byte-exact UTF-8 boundary handling.
- **Added-token extraction** on raw text with lstrip/rstrip semantics
  (`<mask>` consumes preceding whitespace) and TemplateProcessing
  `<s> … </s>` ids read from the file.
- API: `uni_load` / `uni_encode` / `uni_free` + vocab accessors.
- `tests/unigram_test.sh`: token-for-token against a committed golden
  produced by Hugging Face `tokenizers` on a 27-line multilingual corpus
  (Latin/CJK/Cyrillic/Arabic, emoji, NFKC ligatures + fullwidth forms,
  whitespace edges, inline specials); ASan/LSan clean.
- Performance work landed in the stdlib while building this: FNV-1a+mix
  `hash_string` (real-world keys probed ~7–20× faster), linear-time
  base64 decode, and `utf8_decode_n` (the strlen-per-byte-access trap) —
  250 002-piece load 3.4 s → 0.24 s, 7 k-token encode 2.4 s → 0.13 s.

## 0.2.0

BPE vocabularies without merges accepted as decode-and-specials
vocabularies (transcriber use). See git history.

## 0.1.x

Initial extraction from nurllama: SentencePiece bigram merging + byte
BPE, GGUF and HF loaders.
