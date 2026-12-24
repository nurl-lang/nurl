// packages/video/src/avi_write.nu — AVI's headers and index around Motion
// JPEG. avi.nu says how the file is laid out.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `timebase.nu`

// What a writer knows of its file: the size of the pictures, how long one
// lasts, the bytes written, and of each picture its bytes and for how many it
// stays.
: VidOut { i w i h VidTimebase tick b mov i at ( Vec i32 ) sizes ( Vec i32 ) holds }

// A RIFF size has 32 bits.
: i VID_AVI_MOST 4294967295

// The header's length, up to the first chunk of a picture.
: i __AW_HEAD 224

@ __aw_tag ( Vec u ) v s tag → v { ( bytes_extend_str v tag ) }

@ __aw_32 ( Vec u ) v i x → v { ( bytes_push_u32_le v # u32 x ) }

@ __aw_16 ( Vec u ) v i x → v { ( bytes_push_u16_le v # u16 x ) }

// The whole header, by what is known: written once to hold the place, and
// again when all pictures are there.
@ _vd_avi_head VidOut o → ( Vec u ) {
    : i frames ( vec_len [i32] . o sizes )
    : i index * 16 frames
    : i data ? > . o at __AW_HEAD - . o at __AW_HEAD 0
    // (with the index behind them, once there is one)
    : i pictures ? > data 0 - data + 8 index 0
    : ~ i biggest 0
    : ~ i k 0
    ~ < k frames { : i n # i ( vec_at [i32] . o sizes k ) ? > n biggest { = biggest n } {} = k + k 1 }
    : ( Vec u ) v ( vec_with_cap [u] __AW_HEAD )
    ( __aw_tag v `RIFF` ) ( __aw_32 v - + __AW_HEAD data 8 ) ( __aw_tag v `AVI ` )
    ( __aw_tag v `LIST` ) ( __aw_32 v 192 ) ( __aw_tag v `hdrl` )
    ( __aw_tag v `avih` ) ( __aw_32 v 56 )
    ( __aw_32 v / * 1000000 . . o tick num . . o tick den )  // microseconds a picture
    ( __aw_32 v 0 ) ( __aw_32 v 0 )
    ( __aw_32 v 16 )  // it has an index
    ( __aw_32 v frames ) ( __aw_32 v 0 ) ( __aw_32 v 1 ) ( __aw_32 v biggest )
    ( __aw_32 v . o w ) ( __aw_32 v . o h )
    ( __aw_32 v 0 ) ( __aw_32 v 0 ) ( __aw_32 v 0 ) ( __aw_32 v 0 )
    ( __aw_tag v `LIST` ) ( __aw_32 v 116 ) ( __aw_tag v `strl` )
    ( __aw_tag v `strh` ) ( __aw_32 v 56 ) ( __aw_tag v `vids` ) ( __aw_tag v `MJPG` )
    ( __aw_32 v 0 ) ( __aw_32 v 0 ) ( __aw_32 v 0 )
    ( __aw_32 v . . o tick num ) ( __aw_32 v . . o tick den )
    ( __aw_32 v 0 ) ( __aw_32 v frames ) ( __aw_32 v biggest )
    ( __aw_32 v 4294967295 ) ( __aw_32 v 0 )
    ( __aw_16 v 0 ) ( __aw_16 v 0 ) ( __aw_16 v . o w ) ( __aw_16 v . o h )
    ( __aw_tag v `strf` ) ( __aw_32 v 40 ) ( __aw_32 v 40 )
    ( __aw_32 v . o w ) ( __aw_32 v . o h ) ( __aw_16 v 1 ) ( __aw_16 v 24 )
    ( __aw_tag v `MJPG` ) ( __aw_32 v * 3 * . o w . o h )
    ( __aw_32 v 0 ) ( __aw_32 v 0 ) ( __aw_32 v 0 ) ( __aw_32 v 0 )
    ( __aw_tag v `LIST` ) ( __aw_32 v + 4 pictures ) ( __aw_tag v `movi` )
    ^ v
}

@ _vd_avi_chunk_head i size → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] 8 )
    ( __aw_tag v `00dc` ) ( __aw_32 v size )
    ^ v
}

// The index: where each chunk is, from the word `movi` on.
@ _vd_avi_tail VidOut o → ( Vec u ) {
    : i frames ( vec_len [i32] . o sizes )
    : ( Vec u ) v ( vec_with_cap [u] + 8 * 16 frames )
    ( __aw_tag v `idx1` ) ( __aw_32 v * 16 frames )
    : ~ i at 4
    : ~ i k 0
    ~ < k frames {
        : i n # i ( vec_at [i32] . o sizes k )
        ( __aw_tag v `00dc` ) ( __aw_32 v 16 ) ( __aw_32 v at ) ( __aw_32 v n )
        = at + + at 8 + n & n 1
        = k + k 1
    }
    ^ v
}
