# Additional benchmarks

Library work and data layouts, beside the language roster of [`../README.md`](../README.md). They are
not part of the published suite: nothing here is in `../manifest.tsv`, and no CI job runs them.

| Program | What it times |
|---|---|
| [`lib.nu`](lib.nu) | 42 rows of the standard library's own work: JSON, deflate and inflate, zstd, text to `f`, regular expressions, CSV, images, hashes and checksums, base64, sorting, maps |
| [`layout.nu`](layout.nu) | the same 64-byte record as an array of structs and as a struct of arrays: 5 operations, 4,096 and 1,048,576 records |

```sh
pip install pillow numpy zstandard
python3 bench/additional/gen_corpora.py /tmp/corpora          # 160 MB
python3 bench/additional/run.py --corpora /tmp/corpora        # this tree
python3 bench/additional/run.py --corpora /tmp/corpora --tree ../before --tree . --rows crc32,inflate
```

`run.py` needs `clang` (or what `CLANG` names: the one the trees were built with), `lld` and `taskset`, and each tree built (`./build.sh --no-tests`): it takes
`build/nurlc` and the runtime from it, and builds the program as the tree's `nurl.sh` makes a release of it. Make the inputs once and use them for every run that is
compared: `source.txt` is made of the checkout's own `stdlib`, the rest comes from fixed seeds.

With two trees the last column is the first tree's time over the last one's: above 1 is a gain. Each
tree runs its own copy of the program, so a row is what a caller would write there, and `none` where that
copy has no such row. A tree from before this folder needs one of its own: `run.py`, whose list says
which rows there are, with a `lib.nu` and a `layout.nu` that its library can compile.

A program does one row's work a few times and prints a checksum of the answer, its best time in
nanoseconds and the size of what it wrote. The timer covers the work alone; reading the input and
checking the answer lie outside it. `run.py` pins each process to one core, takes the trees in turns,
reports the median over the runs and stops at a row whose checksums differ between the trees.

The inputs have the shape of files that library benchmarks like to
use (coordinates, a ticket catalogue, records of long strings, a server log, a 4K photo).
