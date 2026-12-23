// packages/ply/src/ply.nu — a streaming PLY point-cloud writer.
//
// The property layout is the one every viewer reads and the bundled
// viewer parses: x, y, z as float32 and red, green, blue as uchar —
// 15 bytes a vertex in binary_little_endian, one line a vertex in ascii.
//
// The vertex count is usually not known until the last point is pushed,
// so the header is written with a fixed-width zero-padded placeholder
// and patched in place at the end, rather than holding the whole cloud
// in memory:
//
//   ( ply_create path ascii comment )   → !PlyW String
//   ( ply_vertex w x y z r g b )        → v   buffered; flushes itself
//   ( ply_count w )                     → i   vertices pushed so far
//   ( ply_finish w )                    → b   flush, patch the count, close
//
// A PlyW is a handle: every copy is the same writer, and nothing is
// released by hand. `ply_finish` closes the file either way; its F means
// the file could not be finished and should not be trusted. A writer
// whose last owner lets go of it unfinished is finished then, as
// ply_finish would (a buffered writer flushes when dropped).
//
// Writes are buffered ~4 KB at a time — a vertex is 15 bytes, and a
// write per vertex would make the file the slowest part of a pipeline
// that computes millions of them.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/thread.nu`

// The count field is fixed-width so the header keeps its byte length
// when the real number is patched in. 12 digits holds any cloud a
// filesystem holds.
: i PLY_COUNT_WIDTH 12
: i PLY_FLUSH_AT 4096

: PlyWImpl {
    File f  // closed once finished (file_is_open says so)
    i n
    i ascii
    i cnt_off  // where the count field starts, for the patch at the end
    b lost  // a write failed, on the way or at the end: the file is not to be trusted
    String abuf
    ( Vec u ) bbuf
}

// Finish a writer nobody finished: flush, patch the count, close.
% Drop PlyWImpl { @ drop PlyWImpl w → v { : b _ok ( __ply_close . w f . w ascii . w abuf . w bbuf . w cnt_off . w n . w lost ) } }

: PlyW { ( Locked PlyWImpl ) st }

@ PlyW_share PlyW h → PlyW { ^ @ PlyW { ( Locked_share [PlyWImpl] . h st ) } }

@ PlyW_drop sink PlyW h → v {}

@ __ply_wr File f String s → b {
    : ( Vec u ) b ( bytes_from_str ( string_data s ) )
    ?? ( file_write_chunk f b ) {
        T _x → { ^ T }
        F _e → { ^ F }
    }
}

@ __ply_count_field i n → String {
    : String d ( string_from `` )
    ( string_push_int d n )
    : String s ( string_from `` )
    : ~ i k ( string_len d )
    ~ < k PLY_COUNT_WIDTH { ( string_push_char s 48 ) = k + k 1 }
    ( string_push_str s ( string_data d ) )
    ^ s
}

// The header, up to (but excluding) the vertex-count field; its length
// is where the patch seeks back to.
@ __ply_head i ascii s comment → String {
    : String h ( string_from `ply\nformat ` )
    ( string_push_str h ? != ascii 0 `ascii` `binary_little_endian` )
    ( string_push_str h ` 1.0\n` )
    ? > ( nurl_str_len comment ) 0 {
        ( string_push_str h `comment ` )
        ( string_push_str h comment )
        ( string_push_char h 10 )
    } {}
    ( string_push_str h `element vertex ` )
    ^ h
}

// Open `path` and write the header. `comment` goes in as one comment
// line ("" for none) — a place for provenance, not for structure.
@ ply_create s path i ascii s comment → !PlyW String {
    ?? ( file_create path ) {
        F _e → {
            : String m ( string_from `ply: cannot write ` )
            ( string_push_str m path )
            ^ @ !PlyW String { F m }
        }
        T f → {
            : String h ( __ply_head ascii comment )
            : i off ( string_len h )
            : String c ( __ply_count_field 0 )
            ( string_push_str h ( string_data c ) )
            ( string_push_str h `\nproperty float x\nproperty float y\nproperty float z\nproperty uchar red\nproperty uchar green\nproperty uchar blue\nend_header\n` )
            : b ok ( __ply_wr f h )
            ? ok {} {
                ( file_close f )
                ^ @ !PlyW String { F ( string_from `ply: cannot write the header` ) }
            }
            : PlyWImpl w @ PlyWImpl { f 0 ascii off F ( string_new ) ( vec_new [u] ) }
            ^ @ !PlyW String { T @ PlyW { ( locked_new [PlyWImpl] w ) } }
        }
    }
}

@ ply_count PlyW w__h → i {
    : PlyWImpl w ( locked_take [PlyWImpl] . w__h st )
    : i n . w n
    ( locked_restore [PlyWImpl] . w__h st w )
    ^ n
}

// One little-endian float32, appended to the binary buffer.
@ __ply_put_f32 ( Vec u ) b f v → v {
    : i x ( f32_to_bits # f32 v )
    ( vec_push [u] b # u & x 255 )
    ( vec_push [u] b # u & >> x 8 255 )
    ( vec_push [u] b # u & >> x 16 255 )
    ( vec_push [u] b # u & >> x 24 255 )
}

@ __ply_clamp_u8 i v → i {
    ? < v 0 { ^ 0 } {}
    ? > v 255 { ^ 255 } {}
    ^ v
}

// Write out whatever is buffered. Idempotent; ply_vertex calls it on
// its own past PLY_FLUSH_AT bytes.
@ ply_flush PlyW w__h → b {
    : ~ PlyWImpl w ( locked_take [PlyWImpl] . w__h st )
    : b ok ( __ply_flush w )
    ( locked_restore [PlyWImpl] . w__h st w )
    ^ ok
}

@ __ply_flush inout PlyWImpl w → b {
    // (A writer finished already takes nothing more, and what it said of its
    // file stands.)
    : b open ( file_is_open . w f )
    : b ok & open ( __ply_flush_bufs . w f . w ascii . w abuf . w bbuf )
    ? & open ! ok { = . w lost T } {}
    // the buffer keeps its capacity for the next PLY_FLUSH_AT bytes
    ? != . w ascii 0 { ( string_clear . w abuf ) } { ( vec_clear [u] . w bbuf ) }
    ^ ok
}

@ __ply_flush_bufs File f i ascii String abuf ( Vec u ) bbuf → b {
    : ~ b ok T
    ? != ascii 0 {
        ? > ( string_len abuf ) 0 { = ok ( __ply_wr f abuf ) } {}
    } {
        ? > ( vec_len [u] bbuf ) 0 {
            ?? ( file_write_chunk f bbuf ) {
                T _x → {}
                F _e → { = ok F }
            }
        } {}
    }
    ^ ok
}

// Flush what is buffered, rewind to the count field, overwrite it in
// place, close. A writer finished already is as it was finished.
@ __ply_close File f i ascii String abuf ( Vec u ) bbuf i cnt_off i n b lost → b {
    ? ( file_is_open f ) {} { ^ ! lost }
    : ~ b ok & ! lost ( __ply_flush_bufs f ascii abuf bbuf )
    ? ok {
        ?? ( file_seek f cnt_off 0 ) {
            T _o → {
                : String c ( __ply_count_field n )
                = ok ( __ply_wr f c )
            }
            F _e → { = ok F }
        }
    } {}
    // (the last bytes may still be in the file's buffer: a full disk shows
    // when they go, and on some file systems not before the close)
    ?? ( file_close f ) { T _ → {} F _ → { = ok F } }
    ^ ok
}

// Push one vertex. Colour components are clamped to 0..255.
@ ply_vertex PlyW w__h f x f y f z i r i g i b → v {
    : ~ PlyWImpl w ( locked_take [PlyWImpl] . w__h st )
    ( __ply_vertex w x y z r g b )
    ( locked_restore [PlyWImpl] . w__h st w )
}

@ __ply_vertex inout PlyWImpl w f x f y f z i r i g i b → v {
    // (A writer finished already takes nothing more: its count is its file's.)
    ? ! ( file_is_open . w f ) { ^ v } {}
    : i rr ( __ply_clamp_u8 r )
    : i gg ( __ply_clamp_u8 g )
    : i bb ( __ply_clamp_u8 b )
    ? != . w ascii 0 {
        : String buf . w abuf
        ( string_push_str buf ( nurl_str_float x ) )
        ( string_push_char buf 32 )
        ( string_push_str buf ( nurl_str_float y ) )
        ( string_push_char buf 32 )
        ( string_push_str buf ( nurl_str_float z ) )
        ( string_push_char buf 32 )
        ( string_push_int buf rr )
        ( string_push_char buf 32 )
        ( string_push_int buf gg )
        ( string_push_char buf 32 )
        ( string_push_int buf bb )
        ( string_push_char buf 10 )
        ? > ( string_len buf ) PLY_FLUSH_AT { : b _f ( __ply_flush w ) } {}
    } {
        : ( Vec u ) bin . w bbuf
        ( __ply_put_f32 bin x )
        ( __ply_put_f32 bin y )
        ( __ply_put_f32 bin z )
        ( vec_push [u] bin # u rr )
        ( vec_push [u] bin # u gg )
        ( vec_push [u] bin # u bb )
        ? > ( vec_len [u] bin ) PLY_FLUSH_AT { : b _f ( __ply_flush w ) } {}
    }
    = . w n + . w n 1
}

// Flush, rewind to the count field, overwrite it in place, close. The
// buffers go with the handle's last owner.
@ ply_finish PlyW w__h → b {
    : ~ PlyWImpl w ( locked_take [PlyWImpl] . w__h st )
    // Closes the file: the writer's drop then finds nothing left to do.
    : b ok ( __ply_close . w f . w ascii . w abuf . w bbuf . w cnt_off . w n . w lost )
    = . w lost ! ok  // (asked again, by whoever shares it: the same answer)
    ( locked_restore [PlyWImpl] . w__h st w )
    ^ ok
}
