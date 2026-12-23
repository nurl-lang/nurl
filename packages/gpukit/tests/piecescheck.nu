// tests/piecescheck.nu — page-locked memory in pieces that kernels read as
// one row of bytes (gk_pieces, gk_call_pieces_in): every byte where the host
// put it, zeros where there is no piece or past the end of one, pieces that
// come, go and come back between launches of the same recorded kernel.
//   piecescheck  → "pieces|ok …" (or what failed), SKIP with no device
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pfile.nu`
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

// Word j of piece k: what the host puts there.
@ word_of i k i j → i { ^ + * + k 1 1000003 * 17 j }

@ piece GpuKit kit i k i words → GpuPinned {
    : GpuPinned h ( gk_pinned kit * 8 words )
    : ~ i j 0
    ~ & ( gpu_pinned_ok h ) < j words { ( gpu_pinned_put_i64 h * 8 j ( word_of k j ) ) = j + j 1 }
    ^ h
}

// `n` bytes, byte j holding j: read from a file, which can end anywhere.
@ counted GpuKit kit i n → GpuPinned {
    : GpuPinned h ( gk_pinned kit n )
    : ( Vec u ) raw ( vec_new [u] )
    : ~ i j 0
    ~ < j n { ( vec_push [u] raw # u j ) = j + j 1 }
    : String path ?? ( fs_tempfile `/tmp` `pieces` ) { T p → p F _ → ( string_from `pieces.tmp` ) }
    ?? ( write_file_bytes ( string_data path ) raw ) { T _ → {} F _ → { ( expect F `a file to read` ) } }
    ?? ( pfile_open ( string_data path ) PFILE_READ ) {
        T f → {
            : ( Vec GpuPinRead ) rs ( vec_new [GpuPinRead] )
            ( vec_push [GpuPinRead] rs @ GpuPinRead { 0 f 0 n } )
            ( expect == n ( vec_at [i] ( gpu_pinned_read h rs 1 ) 0 ) `its bytes` )
        }
        F _ → { ( expect F `open it` ) }
    }
    ?? ( file_delete ( string_data path ) ) { T _ → {} F _ → {} }
    ^ h
}

// All of it over pieces that end here; the launch recorded over them.
@ lived GpuKit kit GkBuf y GkBuf z i n → GkLaunch {
    // three pieces of up to 5000 bytes: 625 words, a last one shorter
    : i W 625
    : GkPieces t ( gk_pieces kit 3 * 8 W )
    ( expect ( gk_pieces_ok t ) `a table` )
    ( expect == ( gk_pieces_at t 1 16 ) 8208 `byte 16 of piece 1: a piece starts at a power of two` )
    ( expect ( gk_pieces_put t 0 ( piece kit 0 W ) ) `piece 0` )
    ( expect ( gk_pieces_put t 2 ( piece kit 2 100 ) ) `piece 2, a short one` )
    ( expect ! ( gk_pieces_put t 3 ( piece kit 3 W ) ) `no fourth piece` )
    ( expect ! ( gk_pieces_put t -1 ( piece kit 3 W ) ) `none before the first` )
    ( expect ! ( gk_pieces_put t 1 ( piece kit 1 + 1025 0 ) ) `none longer than a piece` )

    // every word of three pieces' room, and some on both sides of it
    ( expect == n + 64 / ( gk_pieces_at t 3 0 ) 8 `three pieces' room` )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_pieces_in c `P` t ) ( gk_call_dev c `y` y ) ( gk_call_dev c `z` z ) ( gk_call_i64 c `n` n )
    : GkLaunch l ( gk_record_dev kit c `pieces_read` `if (gid < n) {
    long long at = 8 * (gid - 32);
    unsigned long long lo = LD32(P, at);
    unsigned long long hi = LD32(P, at + 4);
    ST(y, gid, (long long)(lo | (hi << 32)));
    unsigned long long b = 0;
    for (int k = 0; k < 6; k++) { b |= (unsigned long long)LD(P, at + k) << (8 * k); }
    ST(z, gid, (long long)(b | ((unsigned long long)LD16(P, at + 6) << 48)));
}` ( gk_grid n 64 ) 64 )
    : ~ i turn 0
    ~ < turn 4 {
        // 0: pieces 0 and 2; 1: piece 1 as well; 2: piece 0 gone; 3: back, with other words
        ? == turn 1 { ( expect ( gk_pieces_put t 1 ( piece kit 1 W ) ) `piece 1 comes` ) } {}
        ? == turn 2 { ( expect ( gk_pieces_put t 0 ( gpu_pinned_none ) ) `piece 0 goes` ) } {}
        ? == turn 3 { ( expect ( gk_pieces_put t 0 ( piece kit 7 W ) ) `and another comes for it` ) } {}
        ( expect ( gk_replay l ) `launch` )
        : ( Vec i ) gy ( vec_zeroed [i] n )
        : ( Vec i ) gz ( vec_zeroed [i] n )
        ( expect & ( gk_dbuf_download_i kit y gy ) ( gk_dbuf_download_i kit z gz ) `read them back` )
        : ~ b same T
        : ~ i g 0
        ~ < g n {
            : i at - g 32
            : i k ? < at 0 -1 / at 1024
            : i j % ? < at 0 0 at 1024
            : ~ i want 0
            ? & | | & == k 0 != turn 2 & == k 1 >= turn 1 == k 2 < j ? == k 2 100 W { = want ( word_of ? & == k 0 == turn 3 7 k j ) } {}
            ? & == ( vec_at [i] gy g ) want == ( vec_at [i] gz g ) want {} { = same F }
            = g + g 1
        }
        ( expect same `every word where it was put, zeros elsewhere` )
        = turn + turn 1
    }

    // one whose end is no whole word: each load reads as far as its own width
    // goes, and an index that counts counts once
    : GpuPinned odd ( counted kit 14 )
    : GkPieces u ( gk_pieces kit 1 14 )
    ( expect ( gk_pieces_put u 0 odd ) `a piece of 14 bytes` )
    : ~ GkCall o ( gk_call_new )
    ( gk_call_pieces_in o `P` u ) ( gk_call_dev o `y` y )
    ( expect ( gk_run_checked_dev kit o `pieces_odd` `if (gid < 1) {
    long long j = 12;
    ST(y, 0, (long long)LD(P, j++));
    ST(y, 1, j);
    ST(y, 2, (long long)LD(P, 13));
    ST(y, 3, (long long)LD(P, 14));
    ST(y, 4, (long long)LD16(P, 12));
    ST(y, 5, (long long)LD16(P, 14));
    ST(y, 6, (long long)LD32(P, 8));
    ST(y, 7, (long long)LD32(P, 12));
}` 1 64 ) `read it at every width` )
    : ( Vec i ) go ( vec_zeroed [i] n )
    ( expect ( gk_dbuf_download_i kit y go ) `read them back` )
    ( expect & & == ( vec_at [i] go 0 ) 12 == ( vec_at [i] go 1 ) 13 & == ( vec_at [i] go 2 ) 13 == ( vec_at [i] go 3 ) 0 `its last bytes, one by one` )
    ( expect & == ( vec_at [i] go 4 ) 3340 == ( vec_at [i] go 5 ) 0 `its last two` )
    ( expect & == ( vec_at [i] go 6 ) 185207048 == ( vec_at [i] go 7 ) 0 `its last whole word, and none past it` )

    // none of their memory written by the kernel that reads them, nor any
    // other that is page-locked: which is theirs can change after the check
    : GpuPinned both ( piece kit 0 W )
    ( expect ( gk_pieces_put t 0 ( gpu_pinned_share both ) ) `a piece that is a buffer as well` )
    : GkBuf alias ( gk_pinned_buf kit both 0 W GK_I64 )
    ( expect ( gk_buf_ok alias ) `the buffer` )
    : ~ GkCall v ( gk_call_new )
    ( gk_call_pieces_in v `P` t ) ( gk_call_dev v `a` alias )
    ( expect ! ( gk_run_checked_dev kit v `pieces_alias` `if (gid < 1) { ST(a, 0, (long long)LD(P, 0) + 1); }` 1 64 ) `a write to it beside them is refused` )
    : ~ GkCall r ( gk_call_new )
    ( gk_call_pieces_in r `P` t ) ( gk_call_dev_in r `a` alias ) ( gk_call_dev r `y` y )
    ( expect ( gk_run_checked_dev kit r `pieces_beside` `if (gid < 1) { ST(y, 0, (long long)LD32(P, 0) - (LD(a, 0) & 4294967295LL)); }` 1 64 ) `a read of it is not` )
    ( expect & ( gk_dbuf_download_i kit y go ) == ( vec_at [i] go 0 ) 0 `and both read the same` )

    // no windows into them
    : ~ GkCall w ( gk_call_new )
    ( gk_call_pieces_in w `P` t ) ( gk_call_dev w `y` y )
    ( expect ! ( gk_run_checked_dev kit w `pieces_win` `WIN(v, P, 0, 8); if (gid < 1) { ST(y, 0, LEN(v)); }` 1 64 ) `a window into pieces is refused` )
    ^ l
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_println `pieces|SKIP no device` ) ^ 0 }
    : i n + 64 / * 3 8192 8
    : GkBuf y ( gk_dbuf_new kit n GK_I64 )
    : GkBuf z ( gk_dbuf_new kit n GK_I64 )
    : GkLaunch l ( lived kit y z n )
    // the pieces are gone, and their memory: nothing of it is read
    : ( Vec i ) got ( vec_zeroed [i] n )
    ( expect & ( gk_replay l ) ( gk_dbuf_download_i kit y got ) `the launch outlives them` )
    : ~ b none T
    : ~ i g 0
    ~ < g n { = none & none == ( vec_at [i] got g ) 0 = g + g 1 }
    ( expect none `and finds nothing` )
    ? == g_bad 0 {
        ( nurl_print `pieces|ok ` ) ( nurl_print ( gk_backend kit ) ) ( nurl_print ` ` ) ( nurl_print ( nurl_str_int g_n ) ) ( nurl_print ` checks\n` )
    } {}
    ^ ? == g_bad 0 0 1
}
