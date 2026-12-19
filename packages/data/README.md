# data

A minibatch loader for training: seeded reproducible shuffling, epochs,
drop-last, sharding across workers, and streaming from disk.

**Status:** experimental. **Requires:** NURL 0.75.0 or later.

## Install

```toml
[dependencies]
data = "^0.2"
```

```nurl
$ `deps/data/src/data.nu`
```

No dependencies beyond the standard library (`std/rng`, `std/pfile`, `std/arc`,
`std/bytes`, `std/thread`).

## Example

```nurl
$ `stdlib/core/vec.nu`
$ `deps/data/src/data.nu`

@ main → i {
    // 100 examples, 2 features and 1 label each.
    : ( Vec f ) x ( vec_new [f] )
    : ( Vec f ) y ( vec_new [f] )
    : ~ i k 0
    ~ < k 100 {
        ( vec_push [f] x # f k ) ( vec_push [f] x * 2.0 # f k )
        ( vec_push [f] y # f k )
        = k + k 1
    }
    : DataSet ds ( data_new x y 100 2 1 )
    : DataLoader dl ( dl_new ds 32 F 42 )      // batch 32, keep the last partial batch, seed 42
    : ( Vec f ) bx ( vec_new [f] )
    : ( Vec f ) by ( vec_new [f] )
    : ~ i epoch 0
    ~ < epoch 3 {
        : ~ i rows ( dl_next dl bx by )        // bx: rows·2 features, by: rows·1 labels
        ~ > rows 0 {
            // train on the batch here
            = rows ( dl_next dl bx by )
        }
        = epoch + epoch 1
        ( dl_reset dl + 42 epoch )             // next epoch: rewind, new permutation
    }
    ^ 0
}
```

## API

A dataset is `n` examples of `d` features and `l` labels (`l` may be 0). In
memory it is two flat vectors, `x` (`n·d`) and `y` (`n·l`), row-major.

| Call | Result |
| --- | --- |
| `( data_new x y n d l )` | `DataSet`; takes ownership of `x` and `y` |
| `( data_n ds )`, `( data_d ds )`, `( data_l ds )` | `i`: the dimensions |
| `( dl_new ds batch drop_last seed )` | `DataLoader` over the whole dataset |
| `( dl_new_shard ds batch drop_last seed nshards shard )` | `DataLoader` over shard `shard` of `nshards` |
| `( dl_next dl bx by )` | `i`: the next batch's row count, 0 at the end of the epoch. When it returns a batch it first clears `bx` / `by` and fills them; on 0 they keep their previous contents |
| `( dl_reset dl seed )` | rewinds and reshuffles for the next epoch |
| `( dl_num_batches dl )` | `i`: batches per epoch |
| `( dl_last_rows dl )` | `i`: the row count the most recent `dl_next` returned (0 after the end of the epoch or a dropped last batch) |
| `( data_save_ndf path ds )` | `!v String`: writes `ds` as an `.ndf` file |
| `( ndf_open path )` | `!NdfStream String` |
| `( ndf_n st )`, `( ndf_d st )`, `( ndf_l st )` | `i`: the dimensions from the header |
| `( ndf_read_row st idx x_out y_out )` | `b`: appends example `idx`; `F` when it cannot be read |
| `( dl_stream st batch drop_last seed )` | `DataLoader` reading from the file |
| `( dl_stream_shard st batch drop_last seed nshards shard )` | the same, one shard |
| `( data_free ds )`, `( ndf_close st )`, `( dl_free dl )` | early releases (optional) |

`DataSet`, `NdfStream` and `DataLoader` are handles: every copy is the same
object, and the last owner releases it (an `NdfStream` closes its file). A
loader holds a share of its source, so the source lives as long as any
loader over it. A loader's cursor is behind a lock, so copies of one loader
on several threads take batches in turn.

Behaviour:

- **Shuffle.** The order is a Fisher–Yates permutation from `std/rng`,
  determined by the seed alone: `dl_reset dl s` gives the same order for
  the same `s` whatever the loader did before. A seed of 0 or less keeps the
  examples in order.
- **Drop-last.** With `drop_last` true a final batch shorter than `batch`
  is not returned, so an epoch yields `floor(n / batch) · batch` rows.
- **Shards.** Shard `s` of `N` is the contiguous range
  `[s·n/N, (s+1)·n/N)`; the shards are disjoint and cover every example
  once. Shuffling permutes within the shard.
- **Streaming.** A streamed loader reads each row of a batch with one
  positioned read (`pread`), so only the rows of the current batch are in
  memory. Streamed batches equal in-memory batches for the same seed.

## The `.ndf` format

| Bytes | Content |
| --- | --- |
| 0–3 | magic `NDF1` |
| 4–11 | `n`, u64 little-endian |
| 12–19 | `d`, u64 little-endian |
| 20–27 | `l`, u64 little-endian |
| 28– | `n` rows of `d + l` f64 little-endian: the features, then the labels |

## Limits

- `ndf_open` checks the magic and the header length, not that the file holds
  `n` rows. In a streamed batch a row that cannot be read is left out of
  `bx` / `by` while `dl_next` still counts it.
- `data_save_ndf` builds the whole file in memory before writing it.
- Features and labels are `f64` only.
- `batch` must be positive; it is not checked, and with `batch` 0 every
  `dl_next` call clears `bx` / `by` and returns 0.

## Tests

`tests/data_test.nu` checks that the seeded order is a permutation and
reproducible, that an epoch covers every example once with features and
labels aligned, drop-last, shard partitioning, the `.ndf` round trip, and
that streamed batches equal in-memory ones:

```sh
NURL_STDLIB=$PWD/../.. ../../nurl.sh tests/data_test.nu /tmp/data_test && /tmp/data_test
```
