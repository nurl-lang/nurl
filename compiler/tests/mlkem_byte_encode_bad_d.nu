// mlkem_byte_encode_bad_d.nu — _mlkem_byte_encode with a `d` FIPS 203 has
// no parameter set for panics, and a caller that recovers finds `out`
// as it was: the 32·d bytes the length took first are given back, so no
// element that was never written becomes readable (formal B24,
// B.MLK.encPoly_cover). Then a good `d` still appends exactly 32·d bytes.

$ `stdlib/std/mlkem.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

// The library's raw entry, as its callers in mlkem.nu use it.
// why raw: _mlkem_byte_encode takes a raw pointer to the coefficients, which only vec_data gives;
// the test drives that entry with a d no public function can pass, to check the panic path.
unsafe @ enc ( Vec i16 ) a i d ( Vec u ) out → v { ( _mlkem_byte_encode ( vec_data [i16] a ) 0 d out ) }

@ main → i {
    : ~ i fails 0
    : ( Vec i16 ) a ( vec_zeroed [i16] 256 )
    : ( Vec u ) out ( vec_new [u] )
    ( vec_push [u] out # u 7 )
    : !v PanicInfo pr ( recover \ → v { ( enc a 3 out ) } )
    ?? pr {
        T _ → { ( nurl_print `FAIL d = 3 did not panic\n` ) = fails + fails 1 }
        F p → {
            ( nurl_print `ok   d = 3 panics: ` )
            ( nurl_print ( string_data . p msg ) )
            ( nurl_print `\n` )
            ( panic_info_free p )
        }
    }
    ? == ( vec_len [u] out ) 1 { ( nurl_print `ok   out keeps its 1 byte\n` ) } {
        ( nurl_print `FAIL out took unwritten bytes\n` ) = fails + fails 1
    }
    ( enc a 12 out )
    ? == ( vec_len [u] out ) 385 { ( nurl_print `ok   d = 12 appends 384 bytes\n` ) } {
        ( nurl_print `FAIL d = 12 length\n` ) = fails + fails 1
    }
    ^ fails
}
