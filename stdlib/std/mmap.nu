// stdlib/std/mmap.nu — a file's bytes, mapped read-only.
//
//   ( file_map path )               → !MappedFile IoErr   the whole file
//   ( file_map_stat path )          → !MappedStat IoErr   the same, and
//                                     what the file was (FileStat), asked
//                                     of the handle the bytes are mapped
//                                     from
//   ( mapped_len MappedFile m )     → i
//   ( mapped_bytes MappedFile m )   → ( Slice u )   a checked view of the
//                                     bytes that lives no longer than `m`
//   ( mapped_willneed m off n )     → v    read bytes [off, off+n) ahead
//                                     (a hint: madvise MADV_WILLNEED)
//   ( mapped_dontneed m off n )     → v    done with them: out of the
//                                     resident set (MADV_DONTNEED)
//   ( mapped_ptr MappedFile m )     → *u   raw (spec §3.3e): the address,
//                                     for a zero-copy hand-off (a device
//                                     upload) whose caller keeps `m` alive
//
// The bytes are mapped read-only — mmap PROT_READ / MAP_PRIVATE on POSIX
// and the unikernel, CreateFileMappingW / MapViewOfFile on Windows — and
// paged in as they are read: opening a 10 GB model costs nothing until its
// tensors are touched. Only wasm, which maps no files, reads the file
// whole; the bytes are the same either way. The last owner of a
// MappedFile unmaps it. A mapping is read-only, so its copies may be
// shared between threads.
//
// What every model loader used to write by hand — open / lseek / mmap /
// munmap and peek-through-a-pointer reads — with the view the borrow
// checker can hold to the mapping's lifetime.

$ `stdlib/core/posix.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/errors.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/arc.nu`

// `mapped`: the bytes are the mapping `map`, to unmap; otherwise `map` is
// empty and they are `owned`'s.
raw : MappedFileImpl { ( Slice u ) map b mapped ( Vec u ) owned }

% Drop MappedFileImpl {
    // SAFETY: `mapped` is T only on the state __file_map / file_map_stat built
    // from a mapping of exactly `map`'s length (the struct is sealed), and
    // the Arc runs this once, after the last handle and every view of it.
    unsafe @ drop MappedFileImpl x → v {
        ? . x mapped { ( nurl_file_unmap ( slice_data [u] . x map ) ( slice_len [u] . x map ) ) } {}
    }
}

: MappedFile { ( Arc MappedFileImpl ) a }

@ MappedFile_share MappedFile h → MappedFile { ^ @ MappedFile { ( arc_clone [MappedFileImpl] . h a ) } }

@ MappedFile_drop sink MappedFile h → v {}

// SAFETY: nothing writes the bytes, the view of them or `mapped` once they are
// made: what mapped_bytes lends is an Arc's payload, which is read-only, and
// madvise(2) changes what lies in memory, not what a read finds. Not derived:
// the view is an address.
% Sync MappedFile {}

// A file read whole: the MappedFile owns the bytes.
@ __mf_of_vec sink ( Vec u ) v → MappedFile {
    ^ @ MappedFile { ( arc_new [MappedFileImpl] @ MappedFileImpl { ( slice_empty [u] ) F v } ) }
}

// Map the whole of `path` read-only (or read it, where the platform does
// not map files).
@ file_map s path → !MappedFile IoErr { ^ ( __file_map path F ) }

// The same for a loader that reads the whole file once, front to back (a
// model's weights onto a device): every page is mapped in one pass
// (MAP_POPULATE on Linux, PrefetchVirtualMemory on Windows), so copy
// threads do not each take a page fault at a time, and the kernel reads
// ahead for the one sequential sweep (MADV_SEQUENTIAL, FILE_FLAG_SEQUENTIAL_SCAN).
// Where a hint is unknown the mapping is file_map's.
@ file_map_stream s path → !MappedFile IoErr { ^ ( __file_map path T ) }

// The runtime maps the file (stdlib/runtime_core.c): the mapping, its
// length in `len[0]` — -1 on failure with errno set, 0 for an empty file
// (nothing to map), -2 where the platform maps no files (wasm).
& `c` @ nurl_file_map in s path i stream *i len → *u

& `c` @ nurl_file_map_stat in s path i stream *i len inout FileStat st → *u

& `c` @ nurl_file_unmap *u p i n → v

// SAFETY: `len` is the one word nurl_file_map writes, and m[0 .. n) is a
// mapping of its own when n > 0. The pages are the file's: another process
// that cuts the file short makes a read past its new end fault (SIGBUS),
// as with every mapping; no other memory is reached.
unsafe @ __file_map s path b stream → !MappedFile IoErr {
    ? == # i path 0 { ^ @ !MappedFile IoErr { F @ IoErr { Other } } } {}
    : ( Vec i ) len ( vec_zeroed [i] 1 )
    : *u m ( nurl_file_map path ? stream 1 0 ( vec_data [i] len ) )
    : i n ( vec_at [i] len 0 )
    ? > n 0 { ^ @ !MappedFile IoErr { T @ MappedFile { ( arc_new [MappedFileImpl] @ MappedFileImpl { ( slice_from_raw [u] m n ) T ( vec_new [u] ) } ) } } } {}
    ? == n 0 { ^ @ !MappedFile IoErr { T ( __mf_of_vec ( vec_new [u] ) ) } } {}
    ? == n -1 { ^ @ !MappedFile IoErr { F ( _io_err_of_kind ( errno_kind ) ) } } {}
    ?? ( read_file_bytes path ) {
        T data → { ^ @ !MappedFile IoErr { T ( __mf_of_vec data ) } }
        F e → { ^ @ !MappedFile IoErr { F e } }
    }
}

// A file's bytes and what the file was, both from one open of it: `st` is
// about the bytes mapped, whatever the path names a moment later. F where
// the platform maps no files (wasm): the bytes are then read, a second open.
: MappedStat { MappedFile file ? FileStat st }

// SAFETY: as __file_map; `st` is written during the call only.
unsafe @ file_map_stat s path → !MappedStat IoErr {
    ? == # i path 0 { ^ @ !MappedStat IoErr { F @ IoErr { Other } } } {}
    : ( Vec i ) len ( vec_zeroed [i] 1 )
    : ~ FileStat st ( _fs_stat_zero )
    : *u m ( nurl_file_map_stat path 0 ( vec_data [i] len ) st )
    : i n ( vec_at [i] len 0 )
    ? == n -1 { ^ @ !MappedStat IoErr { F ( _io_err_of_kind ( errno_kind ) ) } } {}
    ? < n 0 { ^ @ !MappedStat IoErr { T @ MappedStat { \ ( file_map path ) @ ?FileStat { F } } } } {}
    : MappedFile f ? > n 0 @ MappedFile { ( arc_new [MappedFileImpl] @ MappedFileImpl { ( slice_from_raw [u] m n ) T ( vec_new [u] ) } ) } ( __mf_of_vec ( vec_new [u] ) )
    ^ @ !MappedStat IoErr { T @ MappedStat { f @ ?FileStat { T st } } }
}

// The same over bytes already in memory (a test, a download): the
// MappedFile owns them.
@ mapped_of_bytes sink ( Vec u ) v → MappedFile { ^ ( __mf_of_vec v ) }

@ mapped_len MappedFile m → i { ^ ( slice_len [u] ( mapped_bytes m ) ) }

// The bytes as a checked view: it lives no longer than `m` (the borrow
// checker holds it to that), and every index is bounds-checked — a loop
// over a slice_window of it keeps its checks out of the loop. It is
// read-only: it is lent out of the Arc's payload, so a write through it,
// which would fault on the mapping's pages, does not compile.
@ mapped_bytes MappedFile m → ( Slice u ) {
    : MappedFileImpl x ( arc_get [MappedFileImpl] . m a )
    ? . x mapped { ^ . x map } {}
    ^ ( slice_from_vec [u] . x owned )
}

// The bytes of a page of memory here: what the kernel reads a mapping in,
// and what an advice about one starts at. 64 KiB, a whole number of pages
// everywhere, where the platform does not say.
@ __mf_page → i {
    : i p ( posix_const `PAGESIZE` )
    ^ ? < p 1 65536 p
}

// Ask for bytes [off, off + n) of the mapping before they are read
// (madvise MADV_WILLNEED): the kernel starts reading them now, in the
// background and at the device's queue depth, and the page faults of the
// later read find them in memory — a loader that knows what it reads next
// overlaps the disk with its work. A hint and nothing else: the range is
// clamped to the mapping, its start rounded down to a page — a row of a
// table too large for memory brings the page or two it lies in, no more —
// and where there is no such advice (Windows, wasm) or no
// mapping (a buffer, already in memory) nothing happens.
//
// Safe, both this and mapped_dontneed: the advice reaches only a mapping
// (a buffer's heap pages are never advised), only inside it (the range is
// clamped), and the mapping is read-only and private — never written, so
// dropping a page loses nothing a read can tell from the file's own bytes
// (formal/B/Mmap.lean: mfAdvise_read). No argument makes either touch memory
// it does not own.
@ mapped_willneed MappedFile m i off i n → v {
    : MappedFileImpl x ( arc_get [MappedFileImpl] . m a )
    ? . x mapped {} { ^ }
    : ( Slice u ) all . x map
    : i size ( slice_len [u] all )
    : i adv ( posix_const `MADV_WILLNEED` )
    ? < adv 0 { ^ } {}
    // (no sum that can overflow: the start inside the mapping first, the
    // length then held to what is left of it)
    ? | < n 1 >= off size { ^ } {}
    // (a start before the mapping: what of [off, off + n) is inside it)
    : i n1 ? < off 0 + n off n
    ? < n1 1 { ^ } {}
    : i lo0 ? < off 0 0 off
    : i hi ? > n1 - size lo0 size + lo0 n1
    : i lo - lo0 % lo0 ( __mf_page )
    ? <= hi lo { ^ } {}
    : i _r ( madvise # *u + # i ( slice_data [u] all ) lo - hi lo # i32 adv )
}

// Let go of bytes [off, off + n) of the mapping in this process (madvise
// MADV_DONTNEED on the read-only private mapping): a reader done with them
// — a loader that copied them to a device — takes them out of its resident
// set. The file's pages stay in the page cache for whoever reads them next,
// and a later read here faults them back in. The range is clamped to the
// mapping and narrowed to the whole pages inside it, so no byte
// outside it is dropped; where there is no such advice or no mapping nothing
// happens.
@ mapped_dontneed MappedFile m i off i n → v {
    : MappedFileImpl x ( arc_get [MappedFileImpl] . m a )
    ? . x mapped {} { ^ }
    : ( Slice u ) all . x map
    : i size ( slice_len [u] all )
    : i adv ( posix_const `MADV_DONTNEED` )
    ? < adv 0 { ^ } {}
    // (no sum that can overflow: the start inside the mapping first, the
    // length then held to what is left of it; rounding up stays within
    // a page of a start inside the mapping)
    ? | < n 1 >= off size { ^ } {}
    // (a start before the mapping: what of [off, off + n) is inside it)
    : i n1 ? < off 0 + n off n
    ? < n1 1 { ^ } {}
    : i lo0 ? < off 0 0 off
    : i hi0 ? > n1 - size lo0 size + lo0 n1
    : i pg ( __mf_page )
    : i lo ? == % lo0 pg 0 lo0 + - lo0 % lo0 pg pg
    : i hi ? == hi0 size hi0 - hi0 % hi0 pg
    ? <= hi lo { ^ } {}
    : i _r ( madvise # *u + # i ( slice_data [u] all ) lo - hi lo # i32 adv )
}

// The address of the bytes, for a hand-off that takes a pointer (a device
// upload).
// SAFETY: a read of the view's address. The caller keeps `m` for as long as
// it uses the address, reads mapped_len bytes at most, and writes none.
raw @ mapped_ptr MappedFile m → *u { ^ ( slice_data [u] ( mapped_bytes m ) ) }
