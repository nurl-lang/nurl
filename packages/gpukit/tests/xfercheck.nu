// tests/xfercheck.nu — copies between device buffers and page-locked
// memory (gk_pinned, gk_xfer): what goes out comes back, on both
// directions' streams at once; a copy that does not fit both its sides is
// refused with nothing moved; and a transfer keeps the buffers and the
// memory it uses when its starter lets go of them.
//   xfercheck  → "PASS n" (or what failed), SKIP with no device
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/env.nu`
$ `src/dev.nu`

: ~ i g_bad 0
: ~ i g_n 0

@ expect b ok s what → v {
    = g_n + g_n 1
    ? ok {} {
        = g_bad + g_bad 1
        ( nurl_print `FAIL ` ) ( nurl_print what ) ( nurl_print `\n` )
    }
}

@ seq i n i a i k → ( Vec i ) {
    : ( Vec i ) v ( vec_with_cap [i] n )
    : ~ i j 0
    ~ < j n { ( vec_push [i] v + a * k j ) = j + j 1 }
    ^ v
}

@ holds GpuKit kit GkBuf b ( Vec i ) want → b {
    : ( Vec i ) got ( vec_zeroed [i] ( vec_len [i] want ) )
    ? ( gk_dbuf_download_i kit b got ) {} { ^ F }
    : ~ i j 0
    ~ < j ( vec_len [i] want ) {
        ? != ( vec_at [i] got j ) ( vec_at [i] want j ) { ^ F } {}
        = j + j 1
    }
    ^ T
}

@ one GkBuf b GpuPinned h i off → ( Vec GkPinCopy ) {
    : ( Vec GkPinCopy ) v ( vec_new [GkPinCopy] )
    ( vec_push [GkPinCopy] v @ GkPinCopy { ( mem_dup b ) ( gpu_pinned_share h ) off } )
    ^ v
}

@ none → ( Vec GkPinCopy ) { ^ ( vec_new [GkPinCopy] ) }

// A transfer started over a buffer and memory that end with this call: the
// caller waits for it.
@ start_and_leave GpuKit kit GpuPinned keep i n → GkXfer {
    : GkBuf b ( gk_dbuf_new kit n GK_I64 )
    : b _u ( gk_dbuf_upload_i kit b ( seq n 5 3 ) )
    ^ ( gk_xfer kit ( none ) ( one b keep 0 ) )
}

// Reads of pages [p0, p0 + np) of the file into the memory's, one after
// another.
@ pages PFile f i p0 i np → ( Vec GpuPinRead ) {
    : i pg PFILE_DIRECT_ALIGN
    : ( Vec GpuPinRead ) rs ( vec_new [GpuPinRead] )
    : ~ i k 0
    ~ < k np {
        ( vec_push [GpuPinRead] rs @ GpuPinRead { * + p0 k pg ( PFile_share f ) * + p0 k pg pg } )
        = k + k 1
    }
    ^ rs
}

@ all_whole ( Vec i ) got i np → b {
    : ~ b ok == ( vec_len [i] got ) np
    : ~ i k 0
    ~ < k ( vec_len [i] got ) { = ok & ok == ( vec_at [i] got k ) PFILE_DIRECT_ALIGN = k + k 1 }
    ^ ok
}

// A reading whose starter lets go of the memory at once.
@ read_and_leave GpuKit kit PFile f i np → GpuReading {
    : GpuPinned t ( gk_pinned kit * np PFILE_DIRECT_ALIGN )
    ^ ( gpu_pinned_read_start t ( pages f 0 np ) 3 )
}

// Reads under way beside each other and beside a transfer.
@ readings GpuKit kit GpuPinned h PFile f → v {
    : i pg PFILE_DIRECT_ALIGN
    : i w / pg 8
    : GkBuf b ( gk_dbuf_new kit * 32 w GK_I64 )
    : ~ b same T
    : ~ i r 0
    ~ < r 20 {
        : GpuReading x ( gpu_pinned_read_start h ( pages f 0 32 ) 4 )
        : GpuReading y ( gpu_pinned_read_start h ( pages f 32 32 ) 4 )
        = same & same ( all_whole ( gpu_pinned_read_wait x ) 32 )
        = same & same ( gpu_pinned_read_over x )
        = same & same ( gk_xfer_wait ( gk_xfer kit ( one b h 0 ) ( none ) ) )
        = same & same ( holds kit b ( seq * 32 w 0 9 ) )
        = same & same ( all_whole ( gpu_pinned_read_wait y ) 32 )
        = same & same ( all_whole ( gpu_pinned_read_wait y ) 32 )
        = same & same ( gk_xfer_wait ( gk_xfer kit ( one b h * 32 pg ) ( none ) ) )
        = same & same ( holds kit b ( seq * 32 w * 9 * 32 w 9 ) )
        // (one nobody waits for, and one whose memory has no other owner)
        : GpuReading _z ( gpu_pinned_read_start h ( pages f 64 32 ) 2 )
        = same & same ( all_whole ( gpu_pinned_read_wait ( read_and_leave kit f 32 ) ) 32 )
        = r + r 1
    }
    ( expect same `readings side by side` )
    : GpuReading none ( gpu_pinned_read_start h ( vec_new [GpuPinRead] ) 4 )
    ( expect ( gpu_pinned_read_over none ) `no reads are over at once` )
}

// A file read into the memory at once by several threads, and up.
@ file_reads GpuKit kit GpuPinned h → v {
    : String path ?? ( env_get `XFER_TMP` ) { T d → d F → ( string_from `/tmp` ) }
    ( string_push_str path `/nurl-xfercheck-` )
    ( string_push_int path ( monotonic_ns ) )
    : i n 100000
    : ( Vec u ) raw ( vec_new [u] )
    : ~ i j 0
    ~ < j n { ( bytes_push_u64_le raw # u64 * j 9 ) = j + j 1 }
    ( expect ?? ( write_file_bytes ( string_data path ) raw ) { T _ → T F _ → F } `the file` )
    : ~ i mode 0
    ~ < mode 2 {
        ?? ( pfile_open ( string_data path ) ? == mode 0 PFILE_READ PFILE_READ_DIRECT ) {
            T f → {
                // whole pages, last to first in the file, a page apart in
                // the memory; the last one reaches past the file's end
                : i pg PFILE_DIRECT_ALIGN
                : i np / + * 8 n - pg 1 pg
                : ( Vec GpuPinRead ) rs ( vec_new [GpuPinRead] )
                : ~ i k 0
                ~ < k np {
                    ( vec_push [GpuPinRead] rs @ GpuPinRead { * k * 2 pg ( PFile_share f ) * - - np 1 k pg pg } )
                    = k + k 1
                }
                : ~ i nt 1
                ~ < nt 9 {
                    : ( Vec i ) got ( gpu_pinned_read h rs nt )
                    : ~ b counts == ( vec_len [i] got ) np
                    = k 0
                    ~ < k ( vec_len [i] got ) {
                        = counts & counts == ( vec_at [i] got k ) ? == k 0 - * 8 n * - np 1 pg pg
                        = k + k 1
                    }
                    ( expect counts `each read's length` )
                    = nt * nt 2
                }
                // file page p is at memory page 2 (np - 1 - p)
                : GkBuf b ( gk_dbuf_new kit / pg 8 GK_I64 )
                : ~ b same T
                : ~ i p 0
                ~ < p - np 1 {
                    = same & same ( gk_xfer_wait ( gk_xfer kit ( one b h * * 2 pg - - np 1 p ) ( none ) ) )
                    = same & same ( holds kit b ( seq / pg 8 * 9 * p / pg 8 9 ) )
                    = p + p 7
                }
                ( expect same `the file's bytes on the device` )
                ( readings kit h f )
                // refused whole: overlapping, out of order, past the end
                : ( Vec GpuPinRead ) bad ( vec_new [GpuPinRead] )
                ( vec_push [GpuPinRead] bad @ GpuPinRead { 0 ( PFile_share f ) 0 pg } )
                ( vec_push [GpuPinRead] bad @ GpuPinRead { - pg 8 ( PFile_share f ) 0 pg } )
                : ( Vec i ) g1 ( gpu_pinned_read h bad 2 )
                ( expect & == ( vec_at [i] g1 0 ) -1 == ( vec_at [i] g1 1 ) -1 `two reads into one place` )
                : ( Vec GpuPinRead ) past ( vec_new [GpuPinRead] )
                ( vec_push [GpuPinRead] past @ GpuPinRead { - ( gpu_pinned_bytes h ) pg ( PFile_share f ) 0 + pg 1 } )
                ( expect == ( vec_at [i] ( gpu_pinned_read h past 1 ) 0 ) -1 `a read past the memory's end` )
                : ( Vec GpuPinRead ) neg ( vec_new [GpuPinRead] )
                ( vec_push [GpuPinRead] neg @ GpuPinRead { 0 ( PFile_share f ) 0 -8 } )
                ( expect == ( vec_at [i] ( gpu_pinned_read h neg 1 ) 0 ) -1 `a read of less than nothing` )
                ( expect == ( vec_len [i] ( gpu_pinned_read h ( vec_new [GpuPinRead] ) 4 ) ) 0 `no reads` )
            }
            F _ → { ( expect F `the file opens` ) }
        }
        = mode + mode 1
    }
    : b _r ?? ( file_delete ( string_data path ) ) { T _ → T F _ → F }
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_println `xfer|SKIP no device` ) ^ 0 }
    : i n 300000
    : GpuPinned h ( gk_pinned kit * 8 * 4 n )
    ? ( gpu_pinned_ok h ) {} { ( nurl_println `xfer|SKIP no page-locked memory` ) ^ 0 }
    ( expect == ( gpu_pinned_bytes h ) * 32 n `size` )
    : GkBuf a ( gk_dbuf_new kit n GK_I64 )
    : GkBuf b ( gk_dbuf_new kit n GK_I64 )
    : ( Vec i ) va ( seq n 7 11 )
    : ( Vec i ) vb ( seq n -3 5 )
    : ( Vec i ) z ( vec_zeroed [i] n )
    ( expect & ( gk_dbuf_upload_i kit a va ) ( gk_dbuf_upload_i kit b vb ) `upload` )
    // out: a at 0, b past the middle
    : ( Vec GkPinCopy ) out ( one a h 0 )
    ( vec_append [GkPinCopy] out ( one b h * 16 n ) )
    ( expect ( gk_xfer_wait ( gk_xfer kit ( none ) out ) ) `out` )
    ( expect & ( gk_dbuf_upload_i kit a z ) ( gk_dbuf_upload_i kit b z ) `clear` )
    // back, crossed
    : ( Vec GkPinCopy ) back ( one b h 0 )
    ( vec_append [GkPinCopy] back ( one a h * 16 n ) )
    ( expect ( gk_xfer_wait ( gk_xfer kit back ( none ) ) ) `back` )
    ( expect ( holds kit b va ) `a's bytes in b` )
    ( expect ( holds kit a vb ) `b's bytes in a` )
    // both ways at once, many times over, each round what the last left
    : ~ b same T
    : ~ i r 0
    ~ < r 50 {
        : GkXfer x ( gk_xfer kit ( one a h * 8 * & r 1 * 2 n ) ( one b h * 8 * + & r 1 2 n ) )
        = same & same ( gk_xfer_wait x )
        = r + r 1
    }
    ( expect same `both ways` )
    ( expect ( holds kit b va ) `the source of a download is as it was` )
    // part of a buffer: a view, and an offset inside the memory
    : i m 1000
    ( expect ( gk_dbuf_upload_i kit a z ) `clear a` )
    ( expect ( gk_xfer_wait ( gk_xfer kit ( none ) ( one ( gk_buf_view b 500 m ) h 24 ) ) ) `a view out` )
    ( expect ( gk_xfer_wait ( gk_xfer kit ( one ( gk_buf_view a 100 m ) h 24 ) ( none ) ) ) `and into another` )
    ( expect ( holds kit ( gk_buf_view a 100 m ) ( seq m + 7 * 11 500 11 ) ) `the view's bytes` )
    ( expect & ( holds kit ( gk_buf_view a 0 100 ) ( vec_zeroed [i] 100 ) ) ( holds kit ( gk_buf_view a + 100 m 100 ) ( vec_zeroed [i] 100 ) ) `nothing beside them` )
    // refused, with nothing moved
    ( expect ! ( gk_xfer_wait ( gk_xfer kit ( one b h - * 32 n 8 ) ( none ) ) ) `past the memory's end` )
    ( expect ! ( gk_xfer_wait ( gk_xfer kit ( one b h -8 ) ( none ) ) ) `before its start` )
    ( expect ! ( gk_xfer_wait ( gk_xfer kit ( one b h 4611686018427387904 ) ( none ) ) ) `an offset that wraps` )
    ( expect ! ( gk_xfer_wait ( gk_xfer kit ( one b ( gpu_pinned_none ) 0 ) ( none ) ) ) `no memory` )
    ( expect ! ( gk_xfer_wait ( gk_xfer kit ( one ( gk_buf_none GK_I64 ) h 0 ) ( none ) ) ) `no buffer` )
    : ( Vec GkPinCopy ) half ( one a h 0 )
    ( vec_append [GkPinCopy] half ( one b h -8 ) )
    ( expect ( gk_dbuf_upload_i kit a z ) `clear a again` )
    ( expect ! ( gk_xfer_wait ( gk_xfer kit half ( none ) ) ) `one bad copy of two` )
    ( expect ( holds kit a z ) `the good one was not started` )
    // nothing orders an upload and a download: none may share a byte
    ( expect ! ( gk_xfer_wait ( gk_xfer kit ( one b h 0 ) ( one b h * 16 n ) ) ) `both ways on one buffer` )
    ( expect ! ( gk_xfer_wait ( gk_xfer kit ( one a h 0 ) ( one b h - * 8 n 8 ) ) ) `both ways in the same memory` )
    ( expect ! ( gk_xfer_wait ( gk_xfer kit ( one ( gk_buf_view b 500 m ) h 0 ) ( one ( gk_buf_view b + 499 m m ) h * 16 n ) ) ) `views that share one element` )
    ( expect ( holds kit b va ) `nothing of them moved` )
    ( expect ( gk_dbuf_upload_i kit a va ) `a as b` )
    ( expect ( gk_xfer_wait ( gk_xfer kit ( none ) ( one a h 0 ) ) ) `a's bytes out` )
    ( expect ( gk_xfer_wait ( gk_xfer kit ( one ( gk_buf_view b 0 m ) h 0 ) ( one ( gk_buf_view b m m ) h * 8 m ) ) ) `views side by side` )
    ( expect ( holds kit b va ) `and their bytes` )
    ( expect ! ( gpu_pinned_ok ( gk_pinned kit 9223372036854775807 ) ) `more than can be counted` )
    ( expect ! ( gpu_pinned_ok ( gk_pinned kit 0 ) ) `no bytes, no memory` )
    ( expect ! ( gpu_pinned_ok ( gk_pinned kit -5 ) ) `nor less than none` )
    ( expect ( gk_xfer_wait ( gk_xfer kit ( none ) ( none ) ) ) `nothing to do is done` )
    // the buffer's owner has gone; its bytes arrive all the same, whatever
    // the pool gives out meanwhile
    = r 0
    : ~ b kept T
    ~ < r 20 {
        : GkXfer x ( start_and_leave kit h n )
        : GkBuf other ( gk_dbuf_new kit n GK_I64 )
        : b _o ( gk_dbuf_upload_i kit other z )
        = kept & kept ( gk_xfer_wait x )
        : b _b ( gk_xfer_wait ( gk_xfer kit ( one other h 0 ) ( none ) ) )
        = kept & kept ( holds kit other ( seq n 5 3 ) )
        = r + r 1
    }
    ( expect kept `a transfer outlives its buffer's owner` )
    // … and one nobody waits for ends before what it uses is gone
    = r 0
    ~ < r 20 {
        : GpuPinned t ( gk_pinned kit * 8 n )
        : GkXfer _x ( gk_xfer kit ( none ) ( one b t 0 ) )
        = r + r 1
    }
    ( expect ( holds kit b va ) `dropped transfers` )
    ( file_reads kit h )
    ? == g_bad 0 {
        ( nurl_print `xfer|ok ` ) ( nurl_print ( gk_backend kit ) ) ( nurl_print ` ` ) ( nurl_print ( nurl_str_int g_n ) ) ( nurl_print ` checks\n` )
    } {}
    ^ ? == g_bad 0 0 1
}
