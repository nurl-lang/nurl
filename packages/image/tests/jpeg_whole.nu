// tests/jpeg_whole.nu — whether a JPEG decodes whole.
//
//   jpeg_whole <file.jpg>...
//
// Prints what jpeg_decode_into answers for each: 1 whole, 2 something is
// missing, 0 not decodable; -2 where a buffer that held something else before
// gets other samples than an empty one.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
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

@ main → i {
    : ~ i a 1
    ~ < a ( nurl_argc ) {
        : i got ?? ( read_file_bytes ( nurl_argv a ) ) { T b → ( whole ( slice_from_vec [u] b ) ) F _ → -1 }
        ( nurl_print ( nurl_str_int got ) ) ( nurl_print `\n` )
        = a + a 1
    }
    ^ 0
}
