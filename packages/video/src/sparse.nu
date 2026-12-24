// packages/video/src/sparse.nu — an index that does not grow with the file.
//
// A demuxer walks its packets with a cursor, a small value that says where
// it stands. Seeking needs cursors to start from, and keeping one for every
// packet would cost memory in proportion to the length. So this keeps at
// most VID_SPARSE_MAX of them, evenly apart: one every `every` positions, and
// when the list is full every second one goes and `every` doubles. A walk
// from the nearest one before a target is then at most `every` steps.
//
// The list is filled by the walks themselves: a place no walk has reached
// yet is found by walking on from the last cursor known, once.

$ `stdlib/core/vec.nu`

: i VID_SPARSE_MAX 4096

: VidSparse [S] {
    i every
    ( Vec i ) at  // positions, ascending
    ( Vec S ) cur  // the cursor that stood there
}

@ vid_sparse_new [S] → ( VidSparse S ) { ^ @ ( VidSparse S ) { 1 ( vec_new [i] ) ( vec_new [S] ) } }

// A walk stands at position `pos` with cursor `c`. Kept when it lies far
// enough past the last one kept.
@ vid_sparse_note [S] inout ( VidSparse S ) l i pos S c → v {
    : i n ( vec_len [i] . l at )
    ? > n 0 {
        ? < pos + ( vec_at [i] . l at - n 1 ) . l every { ^ } {}
    } {}
    ( vec_push [i] . l at pos )
    ( vec_push [S] . l cur c )
    ? >= + n 1 VID_SPARSE_MAX {
        : ( Vec i ) at ( vec_new [i] )
        : ( Vec S ) cur ( vec_new [S] )
        : ~ i k 0
        ~ <= k n {
            ( vec_push [i] at ( vec_at [i] . l at k ) )
            ( vec_push [S] cur ( vec_at [S] . l cur k ) )
            = k + k 2
        }
        = . l at at
        = . l cur cur
        // What is left is this far apart, and what comes shall be too: else
        // the beginning is thinned out over and over.
        : i apart / - pos ( vec_at [i] . l at 0 ) - ( vec_len [i] . l at ) 1
        = . l every ? > apart * . l every 2 apart * . l every 2
    } {}
}

// The last cursor kept at or before `pos`.
@ vid_sparse_find [S] ( VidSparse S ) l i pos → ?S {
    : ~ i lo 0
    : ~ i hi ( vec_len [i] . l at )
    ~ < lo hi {
        : i mid / + lo hi 2
        ? <= ( vec_at [i] . l at mid ) pos { = lo + mid 1 } { = hi mid }
    }
    ? == lo 0 { ^ @ ?S { F } } {}
    ^ @ ?S { T ( vec_at [S] . l cur - lo 1 ) }
}
