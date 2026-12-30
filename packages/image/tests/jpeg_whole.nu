// tests/jpeg_whole.nu — whether a JPEG decodes whole.
//
//   jpeg_whole <file.jpg>...
//
// Prints what jpeg_decode_into answers for each: 1 whole, 2 something is
// missing, 0 not decodable; -2 where a buffer that held something else before
// gets other samples than an empty one; -3 where jpeg_decode, which makes the
// picture while its rows come in, makes another than the whole planes give, of
// the file, of its first part at any of 24 lengths, or of it with a byte changed
// at any of 24 places.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bytes.nu`
$ `src/jpeg.nu`

@ whole ( Slice u ) data → i {
    ?? ( jpeg_info data ) {
        F → { ^ 0 }
        T f → {
            : ( Vec u ) planes ( vec_zeroed [u] . f size )
            : i got ( jpeg_decode_into data f ( slice_from_vec [u] planes ) )
            : ( Vec u ) used ( vec_with_cap [u] . f size )
            : ~ i k 0
            ~ < k . f size { ( vec_push [u] used # u | k 165 ) = k + k 1 }
            : i again ( jpeg_decode_into data f ( slice_from_vec [u] used ) )
            ? | != again got & != got 0 ! ( slice_bytes_eq ( slice_from_vec [u] planes ) ( slice_from_vec [u] used ) ) { ^ -2 } {}
            ^ got
        }
    }
}

// Whether both ways give the same picture, or none.
@ alike ( Vec u ) file → b {
    : ( Slice u ) data ( slice_from_vec [u] file )
    : ?Image one ( jpeg_decode file )
    ?? ( jpeg_info data ) {
        F → { ^ ?? one { T _ → F F → T } }
        T f → {
            : ( Vec u ) planes ( vec_zeroed [u] . f size )
            ? == 0 ( jpeg_decode_into data f ( slice_from_vec [u] planes ) ) { ^ ?? one { T _ → F F → T } } {}
            : Image two ( jpeg_planes_image ( slice_from_vec [u] planes ) f )
            ^ ?? one {
                T im → & & == . im width . two width == . im height . two height ( slice_bytes_eq ( slice_from_vec [u] . im data ) ( slice_from_vec [u] . two data ) )
                F → F
            }
        }
    }
}

@ all_alike ( Vec u ) file → b {
    ? ! ( alike file ) { ^ F } {}
    : i n ( vec_len [u] file )
    : ~ i k 1
    ~ < k 25 {
        : i at / * n k 25
        : ( Vec u ) part ( vec_new [u] )
        ( bytes_extend_slice part ( slice_window [u] ( slice_from_vec [u] file ) 0 at ) )
        ? ! ( alike part ) { ^ F } {}
        : ( Vec u ) other ( vec_clone [u] file )
        ( vec_put [u] other at # u ^^ # i ( vec_at [u] other at ) << 1 % k 8 )
        ? ! ( alike other ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ main → i {
    : ~ i a 1
    ~ < a ( nurl_argc ) {
        : i got ?? ( read_file_bytes ( nurl_argv a ) ) { T b → ? ( all_alike b ) ( whole ( slice_from_vec [u] b ) ) -3 F _ → -1 }
        ( nurl_print ( nurl_str_int got ) ) ( nurl_print `\n` )
        = a + a 1
    }
    ^ 0
}
