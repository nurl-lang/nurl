// tensor.nu: tensors on raw memory, a buffer pool, and work shared by threads.
//
// A tensor is a type, a shape and a view of a counted buffer. Reshape and its
// relatives share the buffer; the last tensor on it hands it back to the pool.

$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`

: i F32 1
: i I64 7
: i BOOL 9
: i MAXD 8

// The most elements a tensor may have, and the longest stride, dilation or
// padding: with these no size worked out from a model file overflows.
: i MOST 17179869184
: i REACH 1048576

// `d` holds MAXD dimensions, of which the first `nd` count: none negative, `n`
// their product. `p` is a counted buffer with room for `n` elements of `dt`.
raw : Ten { i dt i nd i n * u p * i d }

// ── stopping on what the program does not know ───────────────────────

@ die s what → v {
    ( nurl_eprint `voice: ` )
    ( nurl_eprintln what )
    ( nurl_exit 1 )
}

@ need b ok s what → v { ? ok {} { ( die what ) } }

// ── small arithmetic ─────────────────────────────────────────────────

inline @ imin i a i b → i { ^ ? < a b a b }

inline @ imax i a i b → i { ^ ? > a b a b }

// a times b, for two sizes.
@ times i a i b → i {
    ( need & & >= a 0 >= b 0 | == b 0 <= a / MOST b `a size larger than the program takes` )
    ^ * a b
}

@ dt_size i dt → i { ^ ? == dt F32 4 ? == dt I64 8 1 }

// p + k elements
// SAFETY: only an address is made; the caller keeps 0 <= k <= the length of
// the f32 block at `p` before it reads or writes there.
inline raw @ fat * f32 p i k → *f32 { ^ # *f32 + # i p * k 4 }

// SAFETY: as fat, for a block of words (a buffer's header lies at k < 0).
inline raw @ iat * i p i k → *i { ^ # *i + # i p * k 8 }

// SAFETY: as fat, for bytes.
inline raw @ uat * u p i k → *u { ^ # *u + # i p k }

// SAFETY: the caller has `n` >= 0 bytes at both ends, in blocks that do not
// overlap.
raw @ copy_bytes * u dst * u src i n → v { ( nurl_memcpy # s dst # s src n ) }

// SAFETY: `times` stops a count that is negative or past MOST, and nurl_zalloc
// ends the program when there is no memory. The caller lets the block go, once,
// with drop_words.
raw @ words i n → *i { ^ # *i ( nurl_zalloc * 8 ( imax ( times n 1 ) 1 ) ) }

// SAFETY: as words; the caller lets the block go with drop_floats.
raw @ floats i n → *f32 { ^ # *f32 ( nurl_zalloc * 4 ( imax ( times n 1 ) 1 ) ) }

// SAFETY: `p` came from words and is not used again.
raw @ drop_words * i p → v { ( nurl_free # s p ) }

// SAFETY: `p` came from floats and is not used again.
raw @ drop_floats * f32 p → v { ( nurl_free # s p ) }

// ── the buffer pool ──────────────────────────────────────────────────
//
// A buffer's data starts on a 64-byte line. The words before it:
//   -1  the block it was cut from      -2  tensors on it      -3  its bytes
// Large buffers wait in the pool for the next tensor of about their size:
// fresh pages cost more than most of the arithmetic done on them. The pool has
// no lock: only the main thread makes and drops tensors.

: i POOL_MIN 65536
: i POOL_SLOTS 48

: ~ i g_pool 0
: ~ i g_pooled 0
: ~ i g_live 0
: ~ i g_peak 0

// SAFETY: a new block has 128 bytes more than `want`, for the header and the way
// to the next line; a pooled one has at least `want`, and leaves the pool here.
// The caller is on the main thread and ends with buf_drop.
raw @ buf_get i bytes → *u {
    ( need & >= bytes 0 <= bytes * 8 MOST `a buffer larger than the program takes` )
    : i want & + bytes 4159 ~ 4095
    ? >= bytes POOL_MIN {
        : *i pool # *i g_pool
        : ~ i best -1
        : ~ i k 0
        ~ < k g_pooled {
            : i cap . ( iat # *i . pool k -3 ) 0
            ? & >= cap want <= cap + want / want 2 {
                ? | < best 0 < cap . ( iat # *i . pool best -3 ) 0 { = best k } {}
            } {}
            = k + k 1
        }
        ? >= best 0 {
            : i p . pool best
            = g_pooled - g_pooled 1
            = k best
            ~ < k g_pooled { = . pool k . pool + k 1 = k + k 1 }
            = . ( iat # *i p -2 ) 0 1
            ^ # *u p
        } {}
    } {}
    : i blk # i ( nurl_malloc + want 128 )
    ? == blk 0 { ( die `out of memory` ) } {}
    : i p & + blk 127 ~ 63
    : *i h ( iat # *i p -3 )
    = . h 0 want
    = . h 1 1
    = . h 2 blk
    = g_live + g_live want
    ? > g_live g_peak { = g_peak g_live } {}
    ^ # *u p
}

// SAFETY: `p` came from buf_get, no tensor is on it, and it is not in the pool
// or has just been taken out: word -1 is the block, released once.
raw @ buf_free * u p → v {
    : *i h ( iat # *i p -3 )
    = g_live - g_live . h 0
    ( nurl_free # s . h 2 )
}

// SAFETY: `p` came from buf_get and the caller, on the main thread, gives up
// one of its counts. The pool's array has POOL_SLOTS words, and a full pool
// lets one buffer go before it takes another.
raw @ buf_drop * u p → v {
    : *i h ( iat # *i p -3 )
    = . h 1 - . h 1 1
    ? > . h 1 0 { ^ } {}
    ? < . h 0 POOL_MIN { ( buf_free p ) ^ } {}
    ? == g_pool 0 { = g_pool # i ( words POOL_SLOTS ) } {}
    : *i pool # *i g_pool
    ? == g_pooled POOL_SLOTS {
        ( buf_free # *u . pool 0 )
        = g_pooled - g_pooled 1
        : ~ i k 0
        ~ < k g_pooled { = . pool k . pool + k 1 = k + k 1 }
    } {}
    = . pool g_pooled # i p
    = g_pooled + g_pooled 1
}

// ── tensors ──────────────────────────────────────────────────────────

// SAFETY: the block holds the Ten and MAXD zeros for its dimensions. It has no
// buffer yet: the caller fills the dimensions and calls ten_room, or releases
// the head with nurl_free.
raw @ ten_head i dt i nd → *Ten {
    ( need & >= nd 0 <= nd MAXD `a tensor that does not have 0 to 8 dimensions` )
    : *Ten t # *Ten ( nurl_zalloc + Z Ten * 8 MAXD )
    = . t dt dt
    = . t nd nd
    = . t d # *i + # i t Z Ten
    ^ t
}

// How many elements a shape has. A zero does not hide the other dimensions:
// the product of any run of them stays within MOST too.
// SAFETY: the caller has `nd` words at `d`.
raw @ count_of * i d i nd → i {
    : ~ i n 1
    : ~ b none F
    : ~ i k 0
    ~ < k nd {
        ? == . d k 0 { = none T } { = n ( times n . d k ) }
        = k + k 1
    }
    ^ ? none 0 n
}

// The element count from the shape, and room for them.
// SAFETY: `t` is a head whose dimensions are filled in and that has no buffer
// yet; count_of stops a negative or an enormous shape.
raw @ ten_room * Ten t → *Ten {
    : i n ( count_of . t d . t nd )
    = . t n n
    = . t p ( buf_get * n ( dt_size . t dt ) )
    ^ t
}

// SAFETY: ten_head has checked `nd` before `dims` is read; the caller has that
// many words there, and drops the tensor.
raw @ ten_new i dt i nd * i dims → *Ten {
    : *Ten t ( ten_head dt nd )
    : *i d . t d
    : ~ i k 0
    ~ < k nd { = . d k . dims k = k + k 1 }
    ^ ( ten_room t )
}

// SAFETY: `a` is a live tensor, so its dimensions are `nd` words.
raw @ ten_like * Ten a i dt → *Ten { ^ ( ten_new dt . a nd . a d ) }

// SAFETY: one dimension of the eight is written; ten_room checks it. The caller
// drops the tensor.
raw @ ten_1 i dt i n → *Ten {
    : *Ten t ( ten_head dt 1 )
    = . . t d 0 n
    ^ ( ten_room t )
}

// SAFETY: as ten_1, with three of the eight.
raw @ ten_3 i a i b i c → *Ten {
    : *Ten t ( ten_head F32 3 )
    : *i d . t d
    = . d 0 a
    = . d 1 b
    = . d 2 c
    ^ ( ten_room t )
}

// The same values under another shape.
// SAFETY: `a` is a live tensor and `dims` has `nd` words. The shape is counted
// without overflow and has to have `a`'s element count, so the buffer is as
// long as the view says; it gains one count, which the view's drop gives back.
raw @ ten_view * Ten a i nd * i dims → *Ten {
    : *Ten t ( ten_head . a dt nd )
    : *i d . t d
    : ~ i k 0
    ~ < k nd { = . d k . dims k = k + k 1 }
    ( need == . a n ( count_of d nd ) `a reshape that changes the element count` )
    = . t n . a n
    = . t p . a p
    : *i h ( iat # *i . a p -3 )
    = . h 1 + . h 1 1
    ^ t
}

// SAFETY: `t` is a live tensor with a buffer, and the caller's last use of it is
// behind it.
raw @ ten_drop * Ten t → v {
    ( buf_drop . t p )
    ( nurl_free # s t )
}

// The elements as f32, and as words. The type is asked: the words of a tensor
// of f32 would reach twice as far as its buffer.
// SAFETY: `t` is a live tensor; what is read through the result is below its
// `n`, and before it is dropped.
inline raw @ tf * Ten t → *f32 {
    ( need == . t dt F32 `floats were expected, and the tensor holds something else` )
    ^ # *f32 . t p
}

// SAFETY: as tf.
inline raw @ ti * Ten t → *i {
    ( need == . t dt I64 `whole numbers were expected, and the tensor holds something else` )
    ^ # *i . t p
}

// SAFETY: `t` is a live tensor or a head; `k` is checked against its rank.
inline raw @ dim * Ten t i k → i {
    ( need & >= k 0 < k . t nd `a tensor of fewer dimensions than its use needs` )
    : *i d . t d
    ^ . d k
}

// A dimension counted from the end: 1 is the last.
// SAFETY: as dim, which checks the index.
inline raw @ dim_end * Ten t i k → i { ^ ( dim t - . t nd k ) }

// An axis as the model writes it, negative from the end.
// SAFETY: as dim; the result is an axis `t` has.
raw @ axis_of * Ten t i a → i {
    : i k ? < a 0 + a . t nd a
    ( need & >= k 0 < k . t nd `an axis the tensor does not have` )
    ^ k
}

// Product of the dimensions a … b-1.
// SAFETY: `t` is a live tensor or a head, and the caller has 0 <= a and
// b <= its rank.
raw @ span * Ten t i a i b → i {
    : *i d . t d
    : ~ i n 1
    : ~ i k a
    ~ < k b { = n * n . d k = k + k 1 }
    ^ n
}

// ── threads ──────────────────────────────────────────────────────────
//
// ( par n piece f ) runs f lo hi over 0 … n in pieces of `piece`, on up to
// g_threads threads. A thread takes the next piece when it is done with its
// last, so one that the machine slows down holds nobody up.

: ~ i g_threads 3

@ __lane Atomic next i n i grain ( @ v i i ) f → v {
    : ~ i lo ( atomic_add next grain )
    ~ < lo n {
        ( f lo ( imin n + lo grain ) )
        = lo ( atomic_add next grain )
    }
}

@ par i n i piece ( @ v i i ) f → v {
    : i grain ( imax piece 1 )
    ? | <= n grain <= g_threads 1 {
        ? > n 0 { ( f 0 n ) } {}
        ^
    } {}
    : Atomic next ( atomic_new 0 )
    : i helpers - ( imin g_threads / + n - grain 1 grain ) 1
    : ( Vec Thread ) ts ( vec_new [Thread] )
    : ~ i k 0
    ~ < k helpers {
        ?? ( thread_spawn \ → v { ( __lane next n grain f ) } ) { T t → ( vec_push [Thread] ts t ) F _ → {} }
        = k + k 1
    }
    ( __lane next n grain f )
    = k 0
    ~ < k ( vec_len [Thread] ts ) {
        : i _j ( thread_join ( vec_at [Thread] ts k ) )
        = k + k 1
    }
}
