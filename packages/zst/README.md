# zst

Zstandard on the command line, with no Zstandard underneath.

```sh
nurlpkg install zst
```

```
zst c FILE        compress   → FILE.zst
zst d FILE.zst    decompress → FILE
zst t FILE…       verify: structure, sizes and content checksum
zst i FILE.zst    inspect: every frame and block, and how each was coded
zst b FILE        bench: compression and decompression speed here
```

With no file (or `-`) it is a filter — `cat x | zst c | zst d | cmp - x`
works, NUL bytes and all.

The frames it writes are ordinary Zstandard frames that `unzstd` reads,
and the frames the `zstd` CLI writes are read here. Both directions are
checked against that CLI on every build of the compiler repo
(`tools/zstd_gate.sh`): 1128 reference frames — every level, with and
without checksums and content sizes, concatenated, behind skippable
frames, in 1 kB blocks and in long-distance mode — decode byte for byte,
and 2520 frames we produce pass `zstd -t` and decode back through
`zstd -d`. 600 mutated frames are refused without a crash or a hang, and
resident size stays flat across hundreds of round trips.

There is no libzstd here. The codec is
[`stdlib/std/zstd.nu`](../../stdlib/std/zstd.nu), pure NURL, so this
binary links libc and nothing else and runs where no such library
exists.

## inspect — the part no other tool gives you

`zstd --list` tells you about the frame. It cannot tell you why your file
came out the size it did, because that is decided block by block, in the
choices each block made about its literals and its three sequence
tables. Those choices are announced in bytes at the front of each
section, so they can be read out without decoding anything:

```
$ zst i nurl-stdlib.tar.zst
nurl-stdlib.tar.zst — 338.3 KiB → 1.4 MiB  (4.31x)

frame 1  window 1.4 MiB  content 1.4 MiB  checksum yes
  block  type         size       literals                   seqs   tables (ll/of/ml)
  1      compressed  33.6 KiB  huffman/4 14.5 KiB→10.3 KiB 9460  fse/fse/fse
  2      compressed  31.9 KiB  huffman/4 13.0 KiB→9.6 KiB 8943  fse/fse/fse
  3      compressed  30.0 KiB  huffman/4 8.9 KiB→6.6 KiB 8949  fse/fse/repeat
  4      compressed  27.3 KiB  huffman/4 6.8 KiB→5.1 KiB 8467  fse/fse/fse
  …
  12     compressed  11.8 KiB  treeless/4 2.2 KiB→1.7 KiB 3635  fse/fse/fse
  12 blocks, checksum 0x08385538
```

Read left to right: whether the block was compressed at all, how big it
is on disk, whether its literals were sent raw, run-length encoded, or
Huffman-coded in one or four streams — and `treeless` when the block
reused the previous block's Huffman tree instead of sending one — how
many sequences it carries, and whether each of the three sequence tables
was predefined, sent as an FSE distribution, RLE, or repeated from the
block before.

Read that run and you can watch the encoder settle: block 3 stopped
sending a match-length table and repeated the previous one, and by block
12 it was reusing the whole Huffman tree (`treeless`) because the data
had stopped changing shape. A block whose literals say `raw` on text is
one whose tree did not pay for itself; `rle` is a block that is a single
byte repeated. This is the view you want when a file compresses worse
than you expected.

It reads any Zstandard file, whoever produced it.

## Levels

Levels 1–4 look for a match in two tables, one of the last place of each
hash of eight bytes and one of five; they differ in how large those are.
Levels 5–12 also walk back through the earlier places with the same four
bytes, 4 of them up to level 6, 16 up to level 9 and 48 above, and look
one byte ahead before they take a match.

From level 13 up the encoder stops choosing matches one at a time and
runs an **optimal parse**: a priced shortest path over every position in
the block, where an edge is one literal or one match and its weight is
the bits it will actually cost — literals at the integer lengths a
Huffman tree would assign, sequence codes at their share of the real
quantized FSE table, repeat offsets carried along the path the way the
decoder tracks them. The prices come from the parse itself: parse,
count what was chosen, reprice, parse again, and keep the cheapest
round. Level 19 runs that iteration from two different starting-price
families, because the fixed point it settles into depends on where it
starts, and which one wins is a property of the data.

Measured against the reference on this repository's `compiler/nurlc.nu`
(zst's frames have a checksum of four bytes, these of zstd have none):

| level | `zst` | `zstd` 1.5.5 |
| ---: | ---: | ---: |
| — | 9 083 255 | 9 083 255 |
| 1 | 2 439 623 | 2 622 979 |
| 3 | 2 365 445 | 2 360 232 |
| 5 | 2 132 058 | 2 189 976 |
| 9 | 2 077 006 | 1 997 561 |

At level 19 the two are within 2 % of each other, now the one ahead and now
the other (`nurlc.nu` of today, 9 315 129 bytes: 1 743 681 here, 1 749 186
there). Time is the price of the parse: level 19 takes about twice as long as
the reference's, some 0.7 MB a second.

```
$ zst b nurlc.nu
nurlc.nu  9 083 255 → 2 365 445 bytes  (26.0% of original, 3.83x)
  level 3   compress 193 MB/s   decompress 911 MB/s   (best of 3)
```

## Safety

* `zst` never deletes an input file. The reference CLI removes the source
  unless you pass `-k`; here the safe thing is the only thing.
* An existing output file is not overwritten without `-f`.
* `d --max BYTES` refuses to produce more than that. A 100 kB frame can
  legally declare gigabytes; on input you did not produce, say so.
* A truncated frame, a flipped bit, a reserved block type and a bad
  checksum are all reported by name and exit non-zero. None of them
  decodes to plausible-looking data.

Dictionaries are not supported: a frame that names a dictionary ID is
refused (`ZstdUnsupported`) rather than decoded into something wrong.

## Licence

MIT OR Apache-2.0.
