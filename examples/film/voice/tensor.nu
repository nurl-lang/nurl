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

@ dt_size i dt → i { ^ ? == dt F32 4 ? == dt I64 8 1 }

// p + k elements
unsafe inline @ fat * f32 p i k → *f32 { ^ # *f32 + # i p * k 4 }

unsafe inline @ iat * i p i k → *i { ^ # *i + # i p * k 8 }

unsafe inline @ uat * u p i k → *u { ^ # *u + # i p k }

unsafe @ copy_bytes * u dst * u src i n → v { ( nurl_memcpy # s dst # s src n ) }

unsafe @ words i n → *i { ^ # *i ( nurl_zalloc * 8 ( imax n 1 ) ) }

unsafe @ floats i n → *f32 { ^ # *f32 ( nurl_zalloc * 4 ( imax n 1 ) ) }

unsafe @ drop_words * i p → v { ( nurl_free # s p ) }

unsafe @ drop_floats * f32 p → v { ( nurl_free # s p ) }

// ── the buffer pool ──────────────────────────────────────────────────
//
// A buffer's data starts on a 64-byte line. The words before it:
//   -1  the block it was cut from      -2  tensors on it      -3  its bytes
// Large buffers wait in the pool for the next tensor of about their size:
// fresh pages cost more than most of the arithmetic done on them.

: i POOL_MIN 65536
: i POOL_SLOTS 48

: ~ i g_pool 0
: ~ i g_pooled 0
: ~ i g_live 0
: ~ i g_peak 0

unsafe @ buf_get i bytes → *u {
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

unsafe @ buf_free * u p → v {
    : *i h ( iat # *i p -3 )
    = g_live - g_live . h 0
    ( nurl_free # s . h 2 )
}

unsafe @ buf_drop * u p → v {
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

unsafe @ ten_head i dt i nd → *Ten {
    ? > nd MAXD { ( die `a tensor of more than 8 dimensions` ) } {}
    : *Ten t # *Ten ( nurl_zalloc + Z Ten * 8 MAXD )
    = . t dt dt
    = . t nd nd
    = . t d # *i + # i t Z Ten
    ^ t
}

// The element count from the shape, and room for them.
unsafe @ ten_room * Ten t → *Ten {
    : *i d . t d
    : ~ i n 1
    : ~ i k 0
    ~ < k . t nd { = n * n . d k = k + k 1 }
    = . t n n
    = . t p ( buf_get * n ( dt_size . t dt ) )
    ^ t
}

unsafe @ ten_new i dt i nd * i dims → *Ten {
    : *Ten t ( ten_head dt nd )
    : *i d . t d
    : ~ i k 0
    ~ < k nd { = . d k . dims k = k + k 1 }
    ^ ( ten_room t )
}

unsafe @ ten_like * Ten a i dt → *Ten { ^ ( ten_new dt . a nd . a d ) }

unsafe @ ten_1 i dt i n → *Ten {
    : *Ten t ( ten_head dt 1 )
    = . . t d 0 n
    ^ ( ten_room t )
}

unsafe @ ten_3 i a i b i c → *Ten {
    : *Ten t ( ten_head F32 3 )
    : *i d . t d
    = . d 0 a
    = . d 1 b
    = . d 2 c
    ^ ( ten_room t )
}

// The same values under another shape.
unsafe @ ten_view * Ten a i nd * i dims → *Ten {
    : *Ten t ( ten_head . a dt nd )
    : *i d . t d
    : ~ i n 1
    : ~ i k 0
    ~ < k nd { = . d k . dims k = n * n . dims k = k + k 1 }
    ? != n . a n { ( die `a reshape that changes the element count` ) } {}
    = . t n n
    = . t p . a p
    : *i h ( iat # *i . a p -3 )
    = . h 1 + . h 1 1
    ^ t
}

unsafe @ ten_drop * Ten t → v {
    ( buf_drop . t p )
    ( nurl_free # s t )
}

unsafe inline @ tf * Ten t → *f32 { ^ # *f32 . t p }

unsafe inline @ ti * Ten t → *i { ^ # *i . t p }

unsafe inline @ dim * Ten t i k → i { : *i d . t d ^ . d k }

// A dimension counted from the end: 1 is the last.
unsafe inline @ dim_end * Ten t i k → i { : *i d . t d ^ . d - . t nd k }

unsafe @ axis_of * Ten t i a → i { ^ ? < a 0 + a . t nd a }

// Product of the dimensions a … b-1.
unsafe @ span * Ten t i a i b → i {
    : *i d . t d
    : ~ i n 1
    : ~ i k a
    ~ < k b { = n * n . d k = k + k 1 }
    ^ n
}

// ── threads ──────────────────────────────────────────────────────────
//
// ( par n grain f ) runs f lo hi over 0 … n in pieces of `grain`, on up to
// g_threads threads. A thread takes the next piece when it is done with its
// last, so one that the machine slows down holds nobody up.

: ~ i g_threads 3

unsafe @ __lane * i next i n i grain ( @ v i i ) f → v {
    : ~ i lo ( nurl_atomic_i64_fetch_add # *u next grain )
    ~ < lo n {
        ( f lo ( imin n + lo grain ) )
        = lo ( nurl_atomic_i64_fetch_add # *u next grain )
    }
}

unsafe @ par i n i grain ( @ v i i ) f → v {
    ? | <= n grain <= g_threads 1 {
        ? > n 0 { ( f 0 n ) } {}
        ^
    } {}
    : *i next ( words 1 )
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
    ( drop_words next )
}
