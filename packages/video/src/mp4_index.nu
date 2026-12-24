// packages/video/src/mp4_index.nu — to a sample without walking there.
//
// The tables of a track (mp4_samples.nu) are runs: so many samples of one
// length, so many chunks of one size. Which key sample comes before a time,
// and what a cursor in front of it looks like, follows from the runs, of
// which there are few where a video was made at an even pace, and at worst
// one a sample. Where a search ended is remembered, and the next one steps on
// or back from there, or from the nearest of a bounded number of places
// earlier ones came by (sparse.nu): each table is gone through once.

$ `stdlib/core/vec.nu`
$ `timebase.nu`
$ `source.nu`
$ `sparse.nu`
$ `mp4_box.nu`
$ `mp4_samples.nu`

// The run a table is at, and the first sample in it; `at` is for stts when
// that is decoded. For the sizes in stsz, whose runs are the chunks: the
// chunk, a sample in it, and where that lies.
: Mp4RunAt { i run i n i at }

// The same with the places remembered: those of stts by time, the others by
// sample.
: Mp4Search { Mp4RunAt now ( VidSparse Mp4RunAt ) known }

: Mp4Runs { Mp4Search stts Mp4Search ctts Mp4Search stsc Mp4Search stsz }

@ __mi_search i run → Mp4Search { ^ @ Mp4Search { @ Mp4RunAt { run 0 0 } ( vid_sparse_new [Mp4RunAt] ) } }

@ _mp4_runs → Mp4Runs { ^ @ Mp4Runs { ( __mi_search 0 ) ( __mi_search 0 ) ( __mi_search 0 ) ( __mi_search -1 ) } }

inline @ __mi_put inout Mp4Search s i pos Mp4RunAt r → v {
    = . s now r
    ( vid_sparse_note [Mp4RunAt] . s known pos r )
}

// Go on from the place remembered before `pos` if that is nearer than
// `here`, where the search stands.
@ __mi_near inout Mp4Search s i pos i here b timed → v {
    ?? ( vid_sparse_find [Mp4RunAt] . s known pos ) {
        F → {}
        T r → {
            : i far - pos ? timed . r at . r n
            ? < far ? < pos here - here pos - pos here { = . s now r } {}
        }
    }
}

// Into the run of stts that time `time` is in, or, with `n` 0 or more, the
// one sample `n` is in, which is near. Past the table's end its last length
// goes on. F where times are none any more.
@ __mi_stts inout Mp4Pages g %VidSource src Mp4Tables t inout Mp4Search s i n i time → b {
    ? < n 0 { ( __mi_near s time . . s now at T ) } {}
    ~ & > . . s now run 0 ? < n 0 < time . . s now at < n . . s now n {
        : i k - . . s now run 1
        : i many ( _mp4_entry . g stts src . t stts k 0 )
        = . s now @ Mp4RunAt { k - . . s now n many - . . s now at * many ( _mp4_entry . g stts src . t stts k 4 ) }
    }
    ~ T {
        : Mp4RunAt r . s now
        : i many ( _mp4_entry . g stts src . t stts . r run 0 )
        : i each ( _mp4_entry . g stts src . t stts . r run 4 )
        : i in ? >= n 0 - n . r n ? == each 0 many / - time . r at each
        ? | < in many >= + . r run 1 . . t stts count { ^ T } {}
        ? & > each 0 > many / MP4_FAR each { ^ F } {}
        : i at + . r at * many each
        ? > at MP4_FAR { ^ F } {}
        ( __mi_put s at @ Mp4RunAt { + . r run 1 + . r n many at } )
    }
    ^ F
}

// Into the run of ctts in which sample `n` is, or behind the last.
@ __mi_ctts inout Mp4Pages g %VidSource src Mp4Tables t inout Mp4Search s i n → v {
    ( __mi_near s n . . s now n F )
    ~ & > . . s now run 0 < n . . s now n {
        : i k - . . s now run 1
        = . s now @ Mp4RunAt { k - . . s now n ( _mp4_entry . g ctts src . t ctts k 0 ) 0 }
    }
    ~ < . . s now run . . t ctts count {
        : Mp4RunAt r . s now
        : i many ( _mp4_entry . g ctts src . t ctts . r run 0 )
        ? < - n . r n many { ^ } {}
        ( __mi_put s + . r n many @ Mp4RunAt { + . r run 1 + . r n many 0 } )
    }
}

// The chunks of a run of stsc, whose table is in order.
@ __mi_chunks inout Mp4Pages g %VidSource src Mp4Tables t i run → i {
    : i from - ( _mp4_entry . g stsc src . t stsc run 0 ) 1
    : i to ? < + run 1 . . t stsc count - ( _mp4_entry . g stsc src . t stsc + run 1 0 ) 1 . . t stco count
    ^ ? > to from - to from 0
}

// Into the run of stsc in which sample `n` is; F when no chunk holds it.
@ __mi_stsc inout Mp4Pages g %VidSource src Mp4Tables t inout Mp4Search s i n → b {
    ( __mi_near s n . . s now n F )
    ~ & > . . s now run 0 < n . . s now n {
        : i k - . . s now run 1
        = . s now @ Mp4RunAt { k - . . s now n * ( __mi_chunks g src t k ) ( _mp4_entry . g stsc src . t stsc k 4 ) 0 }
    }
    ~ < . . s now run . . t stsc count {
        : Mp4RunAt r . s now
        : i chunks ( __mi_chunks g src t . r run )
        : i per ( _mp4_entry . g stsc src . t stsc . r run 4 )
        ? & > per 0 < / - n . r n per chunks { ^ T } {}
        ( __mi_put s + . r n * chunks per @ Mp4RunAt { + . r run 1 + . r n * chunks per 0 } )
    }
    ^ F
}

// The last key sample at or before sample `n`: its place in stss, and the
// sample. The place is -1 when there is none.
: Mp4Key { i at i n }

@ __mi_key inout Mp4Pages g %VidSource src Mp4Tables t i n → Mp4Key {
    ? . t all_key { ^ @ Mp4Key { 0 n } } {}
    : ~ i lo 0
    : ~ i hi . . t stss count
    ~ < lo hi {
        : i mid / + lo hi 2
        ? <= ( _mp4_entry . g stss src . t stss mid 0 ) + n 1 { = lo + mid 1 } { = hi mid }
    }
    ? == lo 0 { ^ @ Mp4Key { -1 0 } } {}
    ^ @ Mp4Key { - lo 1 - ( _mp4_entry . g stss src . t stss - lo 1 0 ) 1 }
}

// Where sample `n` lies, `within` samples into its chunk: their sizes are
// added up, or taken off from a later one in the same chunk.
@ __mi_off inout Mp4Pages g %VidSource src Mp4Tables t inout Mp4Search s i chunk i n i within → i {
    ( __mi_near s n . . s now n F )
    ? | != chunk . . s now run & < . . s now n n > - n . . s now n within {
        : i e + . . t stco off * chunk . . t stco width
        = . s now @ Mp4RunAt { chunk - n within ? == . . t stco width 8 ( vid_pager_u64be . g stco src e ) ( vid_pager_u32be . g stco src e ) }
    } {}
    : ~ i k . . s now n
    : ~ i off . . s now at
    ? != . t same 0 { = off + off * - n k . t same = k n } {}
    ~ > k n { = k - k 1 = off - off ( _mp4_size g src t k ) }
    ~ < k n {
        = off + off ( _mp4_size g src t k )
        = k + k 1
        ? == 0 & k 255 { ( vid_sparse_note [Mp4RunAt] . s known k @ Mp4RunAt { chunk k off } ) } {}
    }
    = . s now @ Mp4RunAt { chunk n off }
    ^ off
}

// A cursor before sample `n`, whose place among the keys is `key`.
@ __mi_cursor inout Mp4Pages g %VidSource src Mp4Tables t inout Mp4Runs r i n i key → ?Mp4At {
    ? | ! ( __mi_stsc g src t . r stsc n ) ! ( __mi_stts g src t . r stts n 0 ) { ^ @ ?Mp4At { F } } {}
    ( __mi_ctts g src t . r ctts n )
    : Mp4RunAt c . . r stsc now
    : i per ( _mp4_entry . g stsc src . t stsc . c run 4 )
    : i chunk + - ( _mp4_entry . g stsc src . t stsc . c run 0 ) 1 / - n . c n per
    : i within % - n . c n per
    : i off ( __mi_off g src t . r stsz chunk n within )
    : Mp4RunAt d . . r stts now
    : i many - ( _mp4_entry . g stts src . t stts . d run 0 ) - n . d n
    : i each ( _mp4_entry . g stts src . t stts . d run 4 )
    ? & > each 0 > - n . d n / MP4_FAR each { ^ @ ?Mp4At { F } } {}
    : Mp4RunAt l . . r ctts now
    : b said < . l run . . t ctts count
    ^ @ ?Mp4At { T @ Mp4At {
            n + . d at * - n . d n each
            . d run ? > many 0 many 0
            ? said . l run - . . t ctts count 1
            ? said - ( _mp4_entry . g ctts src . t ctts . l run 0 ) - n . l n 0
            . c run chunk - per within off key
        } }
}

// A cursor before a key sample shown at or before `time`, a late one; F when
// the tables have none, or walking there is as good.
@ _mp4_find_key inout Mp4Pages g %VidSource src Mp4Tables t inout Mp4Runs r i time → ?Mp4At {
    ? | | > . t group 1 == . t count 0 | ! . t in_order == . . t stts count 0 { ^ @ ?Mp4At { F } } {}
    // A sample is decoded `early` before it is shown, or sooner.
    : i by + time . t early
    ? | < by 0 ! ( __mi_stts g src t . r stts -1 by ) { ^ @ ?Mp4At { F } } {}
    : Mp4RunAt d . . r stts now
    : i each ( _mp4_entry . g stts src . t stts . d run 4 )
    : ~ i n ? == each 0 - . t count 1 + . d n / - by . d at each
    ? >= n . t count { = n - . t count 1 } {}
    : ~ i tries 0
    // no picture is stored more than 16 places from where it is shown
    ~ & >= n 0 < tries 17 {
        : Mp4Key k ( __mi_key g src t n )
        ? | < . k at 0 | < . k n 0 > . k n n { ^ @ ?Mp4At { F } } {}
        ?? ( __mi_cursor g src t r . k n . k at ) {
            F → { ^ @ ?Mp4At { F } }
            T c → {
                // when it is shown: read with a copy of the cursor
                : ~ Mp4At look c
                : ?Mp4Sample s ?? ( _mp4_sample g src t look ) { T x → x F _ → @ ?Mp4Sample { F } }
                ?? s {
                    F → { ^ @ ?Mp4At { F } }
                    T x → { ? <= . x cts time { ^ @ ?Mp4At { T c } } {} }
                }
            }
        }
        // It is shown later than decoded, past the time: the one before.
        = n - . k n 1
        = tries + tries 1
    }
    ^ @ ?Mp4At { F }
}
