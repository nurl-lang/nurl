# cas

A content-addressed store: bytes are stored under their BLAKE3-256 hash,
every read re-hashes what it finds, and a manifest names a whole directory
tree with one hash.

**Status:** experimental. **Requires:** NURL 0.73.0 or later.

## Install

As a program:

```sh
nurlpkg install cas
```

As a library:

```toml
[dependencies]
cas = "^0.1"
```

```nurl
$ `deps/cas/src/manifest.nu`
```

`manifest.nu` imports `cas.nu`; import `cas.nu` alone for blobs without
manifests. No dependencies beyond the standard library.

## Example

```sh
cas put artifact.wasm                  # prints the 64-hex BLAKE3 name
cas snapshot ./build-output            # prints the manifest's name
cas checkout <manifest-hash> ./copy    # writes the tree, every file verified
cas verify <manifest-hash>             # re-hashes the manifest and every object
```

```nurl params="( Vec u ) wasm_bytes s hex s snap_hex"
$ `deps/cas/src/manifest.nu`

: !Cas String co ( cas_open `/var/lib/mycache` )
?? co { T c → {
    : !String String h ( cas_put c wasm_bytes )        // the hex name
    : !( Vec u ) String back ( cas_get c hex )         // verified read
    : !String String snap ( cas_snapshot c `./out` )   // a tree → one name
    : !i String n ( cas_checkout c snap_hex `./dest` )
} F e → { ( nurl_eprintln ( string_data e ) ) } }
```

## How it works

- **Put.** `cas_put` hashes the bytes; if an object of that name exists it
  returns the name (deduplication by existence). Otherwise it writes the
  bytes to `tmp/` and renames them into place, so a reader never sees a
  partial object and concurrent writers of the same bytes end with the same
  file.
- **Get.** `cas_get` reads the object, hashes it and returns the bytes only
  if the hash equals the name; otherwise it returns an error naming the
  object. A store copied with `rsync`, mirrored or fetched from an untrusted
  cache returns the original bytes or an error.
- **Manifest.** A snapshot stores every regular file of a tree and then a
  manifest of it, itself a CAS object:

  ```text
  cas-manifest v1
  <64-hex> <size> <path>
  ```

  one line per file, sorted bytewise by path, paths relative and
  `/`-separated. `manifest_encode` writes this canonical form, so the same
  tree always gives the same manifest hash; `manifest_decode` also accepts
  some non-canonical spellings (a size written `007`), which re-encode
  differently.
  `cas_checkout` refuses a manifest whose paths start with `/` or `..` or
  contain `../`.

Store layout (plain files; no index, database or lock):

```text
<store>/objects/<hex[0:2]>/<hex[2:64]>   immutable objects
<store>/tmp/                             staging for atomic writes
```

## CLI

```text
cas put <file>                       store a file, print its hash
cas hash <file>                      print the hash without storing
cas get <hash> [-o FILE]             verified read, to stdout or FILE
cas snapshot <dir>                   store a tree, print the manifest hash
cas ls <manifest-hash>               print a manifest
cas checkout <manifest-hash> <dir>   write a snapshot to <dir>, verified
cas verify <hash>                    verify a blob, or a manifest and every object in it
```

Options: `--store DIR` (`-s`), `--output FILE` (`-o`), `--help` (`-h`),
`--version`. Exit codes: `0` success; `1` an operation failed, including a store that
cannot be opened (checked before the command name) and most missing
operands (`cas get` without a hash); `2` an option error, no command, or an
unknown command.

## API

`cas.nu`:

| Call | Result |
| --- | --- |
| `( cas_open root )` | `!Cas String`: creates `objects/` and `tmp/` under `root` |
| `( cas_put c bytes )` | `!String String`: the hex name |
| `( cas_put_file c path )` | `!String String` |
| `( cas_get c hex )` | `!( Vec u ) String`: verified bytes |
| `( cas_has c hex )` | `b` |
| `( cas_object_path c hex )` | `String`: the object's path (`hex` must be a 64-hex name) |
| `( cas_hash_hex bytes )` | `String`: BLAKE3-256, lowercase hex |
| `( cas_free c )` | early release (optional) |

`manifest.nu`:

| Call | Result |
| --- | --- |
| `( cas_snapshot c dir )` | `!String String`: the manifest's hex name |
| `( cas_checkout c manifest_hex dest )` | `!i String`: files written |
| `( cas_verify c hex )` | `!i String`: objects verified, the manifest included |
| `( manifest_new )`, `( manifest_add m hex size path )` | build a manifest |
| `( manifest_encode m )` | `( Vec u )`: canonical bytes |
| `( manifest_decode bytes )` | `!CasManifest String` |
| `( manifest_is bytes )` | `b`: starts with the manifest header |
| `( manifest_len m )`, `( manifest_hash m k )`, `( manifest_size m k )`, `( manifest_path m k )` | entries; the strings are copies |
| `( manifest_free m )` | early release (optional) |

`Cas` and `CasManifest` are plain values; nothing is released by hand.

## Configuration

| Variable | Effect |
| --- | --- |
| `CAS_STORE` | the CLI's store when `--store` is not given |
| `HOME` | the default store is `$HOME/.cas` |

## Limits

- Files are read and written whole: an object must fit in memory.
- A snapshot records regular files with their size, not empty directories,
  file modes or symbolic links (a symbolic link is followed).
- Nothing removes objects that no manifest refers to.
- `cas checkout <hash>` without a destination writes the tree into the
  current directory, overwriting files of the same names.

## Tests

`./tests/cas_test.sh` checks that `put` and `hash` agree and deduplicate,
that `get` returns the original bytes, that snapshots are deterministic,
that `checkout` reproduces the tree byte for byte, and that a byte flipped
inside the store makes `get`, `verify` and `checkout` fail.
