module

public import B.Vec
public import B.String
public import B.Rc
public import B.Map
public import B.Arc
public import B.ArcCount
public import B.ArcSteps
public import B.Channel
public import B.Cycle
public import B.CycleRelease
public import B.CycleRoots
public import B.Size
public import B.StdRc
public import B.StdRcSteps
public import B.StdRcBuf
public import B.StrRt
public import B.StrCmp
public import B.RtOut
public import B.StrToInt
public import B.Summaries
public import B.Callback
public import B.BTree
public import B.Layout
public import B.Box
public import B.Cell
public import B.Deque
public import B.SymTab
public import B.Mmap
public import B.RwLock
public import B.PFile
public import B.Term
public import B.Sha256
public import B.ChaCha
public import B.Gcm
public import B.Mlkem
public import B.RsaMont
public import B.Tls
public import B.RawHand
public import B.Exit

@[expose] public section

/-! Phase B: the standard library's `unsafe` base meets the semantic types
the rules give it. B1: `Vec`'s raw core (`B/Vec.lean`). B2: `String`'s NUL
discipline over it (`B/String.lean`). B3: `rcbox`, the counted block behind
library handles and `Shared` (`B/Rc.lean`). B4: `HashMap`'s slot code
(`B/Map.lean`). B5: `Arc` and `ArcWeak` (`B/Arc.lean`); their counter word over A2's count of shares (`B/ArcCount.lean`, AGORA-1077); and the counts of `Arc` and `rcbox` one
atomic instruction at a time under any interleaving (`B/ArcSteps.lean`). B6: `Channel`'s queue
(`B/Channel.lean`). B7: the `Rc` cycle collector's criterion (`B/Cycle.lean`), and, on an
abstract machine of the mutator and the root buffer, that with no release in progress every
garbage block is reached from a filed root, so a collection of the whole buffer leaves none
(`B/CycleRoots.lean`; that the runtime's C is that machine is phase D's). B8: allocation sizes never wrap
(`B/Size.lean`). B9: `std/rc.nu`'s `Rc`, `Weak` and the check-out (`B/StdRc.lean`), and its last
drop step by step, the value's drop in the middle (`B/StdRcSteps.lean`), and with the
collector's buffer beside it (`B/StdRcBuf.lean`). B11: a
caller's closure that panics part-way through a library move — at every
call the container holds each of its elements once (`B/Callback.lean`:
`sort_by`'s insertion and merge, `HashMap` / `Set` rehash,
`map_clone_with`; `B/BTree.lean`: `btree_remove`). B12: where a
payload sits in its block and the alignment its accesses claim, on the
16-aligned blocks every storage place has (`B/Layout.lean`). B13: `Box`, the
owned one-value block: one owner, the value handed out once, no access after its
release (`B/Box.lean`). B14: `Cell`, the shared byte block: every access
through a held handle lands inside its own live block, and the bytes are freed
once, at the last handle's drop (`B/Cell.lean`). B15: `Deque`, the ring
buffer: every push, pop, read, growth and clone on a represented deque
succeeds and represents the list it means, and a push never writes over a
live element (`B/Deque.lean`). B16: the symbol table, hash chains threaded
through parallel arrays: a lookup answers exactly the entry with its key, a
definition replaces or appends through any growth and rehash, and the free
hands every entry out once (`B/SymTab.lean`). B17: `MappedFile`, a file's
bytes over `Arc`: every read through a held handle lands inside a live block
of the bytes, and the last drop releases them once, unmapped or freed with the
`Vec` they were read into but never both (`B/Mmap.lean`). B18: `RwLocked`,
the reader-writer lock, its steps interleaved across threads: a write guard
is the only guard, readers share with no writer, every unlock gives up a lock
held, and the lock is destroyed once, unheld, after everything that could
touch it is gone (`B/RwLock.lean`). B19: `PFile`'s positional I/O loops,
against any kernel that answers at most the count asked: a read stores only
inside its buffer and commits only bytes it wrote, and a write hands the
kernel only ranges of its slice; so do the one-shot reads of `fs`, `net` and
`udp` (`B/PFile.lean`). B20: the terminal's foreign hand-offs, for any bytes
C stores: the termios save, raw switch and restore, the window-size `ioctl`
and the one-byte `read` store and read only inside their buffers, and the
restore checks the saved buffer's length first, so a buffer a callee emptied
is never read (`B/Term.lean`). B21: SHA-256's and HMAC's workspaces, one
block reached by pointer arithmetic: the regions fit and none overlaps;
`__sha256_absorb`, `__sha256_absorb_byte` and the padding of
`__sha256_finish_to` (on the block and on a snapshot's) store only inside
their regions and keep `blen < 64`; and `hmac_sha256_mac_in` stores the MAC
only inside `out` (`B/Sha256.lean`). B22: ChaCha20-Poly1305's raw ranges: the
range tests are exact, the XOR passes touch only `[0, n)`, the in-place
seal and open keep their 1728-byte workspace inside the room `vec_reserve`
made and apart from the AAD, the data and the tag, the tag's append
cannot move the buffer under its source, and the block counter never wraps
(`B/ChaCha.lean`). B23: AES-GCM's raw ranges, the same over its 368-byte
scratch: the software and the hardware path's regions each fit without
overlap and spare the nonce, the CTR pass touches only `[0, n)`, the tag's
appends cannot move the buffer under their source, and the 32-bit counter
never wraps to `J0` under GCM's cap (`B/Gcm.lean`). B24: ML-KEM's raw indexing: the transform
table's stores and zeta reads, the samplers' and the byte codec's
accesses stay inside their 256 coefficients and `64 η` or `32 d` bytes, the
encoder writes every byte its length commits, and a `d` it refuses leaves
the output as it was (`B/Mlkem.lean`). B25: RSA's Montgomery rows: the row
kernels zero only part of their `2 n + 1`-limb scratch, and every row reads
only limbs written before it, stores its carry where no earlier row's sum
lies, and leaves `[0, 2 n)` written; the generic multiply overwrites a q
digit only once no later column reads it (`B/RsaMont.lean`). B26: TLS's socket
hand-offs, against any kernel that answers at most the count asked: the
record writes, over one buffer or a head and a body, hand it only ranges of
their buffers and stop, and the kTLS read commits and copies only cells
the receive wrote (`B/Tls.lean`). B27: a raw-pointer field handed over
by a constant store (AGORA-1153): with a destructor that frees through
that field alone, storing a null or no live block's address into it leaves
the block read out of it allocated past the struct's release; storing it
back, one arm only, another field aliasing it, or a free between the read
and the store each leave it freed (`B/RawHand.lean`). -/
