# benchmark

A command that measures the throughput of standard-library primitives
(hashing, JSON and CBOR decoding, sorting, UTF-8 decoding, an integer loop,
a CSV sort) on the machine it runs on.

**Status:** stable. **Requires:** NURL 0.73.0 or later.

## Install

```sh
nurlpkg install benchmark
```

`benchmark` is a program, not a library. It has no dependencies beyond the
standard library and needs no GPU, network, model or configuration.

## Example

```text
$ benchmark
NURL benchmark suite — pure-NURL throughput on this machine

  sha256              1760 MB/s    (595776 ns/op, 5 allocs/op)
  json parse           273 MB/s    (278779 ns/op, 9603 allocs/op)
  sort i64              25 M/s     (1953956 ns/op, 2 allocs/op)
  cbor decode           51 MB/s    (115780 ns/op, 6002 allocs/op)
  utf8 decode          556 MB/s    (471413 ns/op, 0 allocs/op)
  int loop             569 M/s     (3510946 ns/op, 0 allocs/op)
  csv sort 1M×8        19 M/s     (52549365 ns/op, 0 allocs/op)

$ benchmark --json sha256
[{"name":"sha256","ns_per_op":600874,"allocs_per_op":5,"throughput":1745,"unit":"MB/s"}]
```

The numbers depend on the machine; these are one run's.

## Usage

```text
benchmark                 run every benchmark and print a table
benchmark <name…>         run only the named benchmarks, e.g. benchmark sha256 "utf8 decode"
benchmark --list          print the benchmark names
benchmark --json          print the results as a JSON array
benchmark --help, -h      print the usage
```

`--json` prints one object per benchmark with `name`, `ns_per_op`,
`allocs_per_op`, `throughput` and `unit`.

## What it measures

| Name | One operation | Unit |
| --- | --- | --- |
| `sha256` | hash a 1 MiB buffer | MB/s |
| `json parse` | parse a generated JSON array of 1 200 objects | MB/s |
| `sort i64` | sort 50 000 integers | million elements/s |
| `cbor decode` | decode a generated CBOR array of 2 000 integers | MB/s |
| `utf8 decode` | decode a 256 KiB string of mixed ASCII and multi-byte characters | MB/s |
| `int loop` | 2 000 000 iterations of a data-dependent xorshift mix | million iterations/s |
| `csv sort 1M×8` | sort 1 000 000 keys taken from an 8-column CSV | million rows/s |

Method:

- Each benchmark runs through the standard library's `std/bench`
  (`bench_auto`): an untimed warm-up, then the iteration count is scaled
  until a timed pass takes about 50 ms, and the reported pass runs at that
  count. Time comes from the monotonic clock.
- `allocs/op` is the number of NURL heap allocations per operation, counted
  by the runtime over the timed loop only.
- Inputs are generated deterministically before timing starts, so every
  run measures the same data.
- `int loop` feeds each iteration's result into the next, so the compiler
  cannot reduce the loop to a closed form.
- `csv sort 1M×8` generates a 1 000 000-row CSV, parses it with
  `csv_table_from_string` and packs each row's `(type, date, uuid)` into one
  `i64`, all before timing. The timed operation copies the keys and sorts
  them with `sort_by`.

`throughput` is `units_per_op × 1000 / ns_per_op`: MB/s when the unit is
bytes, millions per second when it is elements or iterations.

## Limits

- Results vary between runs and machines; the program does not repeat
  measurements or report variance.
- It measures the standard library only. Package benchmarks are
  `benches/*.nu` in each package, run with `nurlpkg bench`.

## Tests

`./tests/benchmark_test.sh` builds the program and checks `--list`, that a
full run prints a row with a unit for every benchmark, that `--json` is a
well-formed array with the expected fields, and that a name filter runs only
that benchmark. It asserts no throughput.
