// crc_base64_widths.nu — CRC-32, CRC-32C and base64 at every length where
// they change over from bytes to words, to registers of 16 bytes and to
// registers of 32.
//
// Each line folds the answers for the first 0, 1, … n bytes of a pattern;
// the values were computed independently (Python's zlib and base64, and
// CRC-32C from its definition). A second round starts one byte into a buffer
// and goes on from a running value. simd_baseline_agree.sh runs this program
// on every clone.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/deflate.nu`
$ `stdlib/std/crc32c.nu`
$ `stdlib/std/encode.nu`

@ fold i h i x → i { ^ & + * h 1000003 x 4611686018427387903 }

@ fold_text i h0 String t → i {
    : ( Slice u ) b ( string_bytes t )
    : ~ i h ( fold h0 ( slice_len [u] b ) )
    : ~ i k 0
    ~ < k ( slice_len [u] b ) { = h ( fold h ( slice_byte b k ) ) = k + k 1 }
    ^ h
}

@ show s name i x → v { ( nurl_print name ) ( nurl_print ` ` ) ( nurl_println_int x ) }

@ main → i {
    : ( Vec u ) data ( vec_new [u] )
    : ~ i c32 0
    : ~ i c32c 0
    : ~ i b64 0
    : ~ i url 0
    : ~ i chained 0
    : ~ i chained_c 0
    : ~ i k 0
    ~ <= k 700 {
        = c32 ( fold c32 ( crc32 data ) )
        = c32c ( fold c32c ( crc32c ( slice_from_vec [u] data ) ) )
        = b64 ( fold_text b64 ( b64_encode_vec data ) )
        = url ( fold_text url ( b64_url_encode_vec data ) )
        ? > k 0 {
            : ( Slice u ) rest ( slice_window [u] ( slice_from_vec [u] data ) 1 - k 1 )
            = chained ( fold chained ( crc32_update_slice 305419896 rest ) )
            = chained_c ( fold chained_c ( crc32c_raw 305419896 rest ) )
        } {}
        ( vec_push [u] data # u + >> k 8 * k 37 )
        = k + k 1
    }
    ( show `crc32` c32 )
    ( show `crc32c` c32c )
    ( show `crc32 from a value` chained )
    ( show `crc32c from a value` chained_c )
    ( show `base64` b64 )
    ( show `base64url` url )
    // The text decodes to the bytes.
    ?? ( b64_decode_vec ( string_data ( b64_encode_vec data ) ) ) {
        T back → {
            : b same ( slice_bytes_eq ( slice_from_vec [u] back ) ( slice_from_vec [u] data ) )
            ( nurl_println ? same `decodes` `decodes to other bytes` )
        }
        F _ → ( nurl_println `does not decode` )
    }
    ^ 0
}
