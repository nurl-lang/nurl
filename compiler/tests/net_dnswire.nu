// net_dnswire.nu — the DNS wire codec, stdlib/net/dnswire.nu, that the
// stub resolver (net/dnsclient.nu) and packages/dnsd share. The message
// may come from anybody: what matters is what it answers at the edges.
//
//   * a read past the end, or at a negative offset, is -1
//   * a name ends inside the message, in at most 255 bytes, or not at all
//   * a pointer is followed only backwards, so a loop is an error
//   * two names give one text only when they are one name (a dot inside a
//     label is escaped)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/net/dnswire.nu`

@ say s label i v → v { ( nurl_print label ) ( nurl_println_int v ) }

@ text s label ( Vec u ) v i off → v {
    : String t ( dns_name_text v off )
    ( nurl_print label )
    ( nurl_print `[` )
    ( nurl_print ( string_data t ) )
    ( nurl_print `]\n` )
}

@ label ( Vec u ) v s t → v {
    : ( Slice u ) bytes ( slice_of_str t )
    : i n ( slice_len [u] bytes )
    ( vec_push [u] v # u n )
    : ~ i k 0
    ~ < k n { ( vec_push [u] v # u ( slice_byte bytes k ) ) = k + k 1 }
}

// `n` labels of `len` bytes, no end.
@ labels ( Vec u ) v i n i len → v {
    : ~ i k 0
    ~ < k n {
        ( vec_push [u] v # u len )
        : ~ i j 0
        ~ < j len { ( vec_push [u] v 97 ) = j + j 1 }
        = k + k 1
    }
}

@ main → i {
    // ── numbers ─────────────────────────────────────────────────
    : ( Vec u ) h ( vec_new [u] )
    ( dns_put_header h 0xBEEF | DNS_QR DNS_AA 1 2 3 4 )
    ( say `header bytes:          ` ( vec_len [u] h ) )
    ( say `id:                    ` ( dns_u16 h 0 ) )
    ( say `flags:                 ` ( dns_u16 h 2 ) )
    ( say `counts as one number:  ` ( dns_u32 h 4 ) )
    ( say `last byte:             ` ( dns_byte h 11 ) )
    ( say `byte past the end:     ` ( dns_byte h 12 ) )
    ( say `u16 over the end:      ` ( dns_u16 h 11 ) )
    ( say `u32 over the end:      ` ( dns_u32 h 9 ) )
    ( say `negative offset:       ` ( dns_u16 h -1 ) )
    ( say `u32 across the start:  ` ( dns_u32 h -2 ) )
    ( dns_set_u16 h 2 513 )
    ( say `patched:               ` ( dns_u16 h 2 ) )
    ( dns_set_u16 h 11 65535 )
    ( say `patch keeps the length:` ( vec_len [u] h ) )
    ( vec_clear [u] h )
    ( dns_put_u32 h 0xFFFFFFFF )
    ( say `u32 round trip:        ` ( dns_u32 h 0 ) )

    // ── names ───────────────────────────────────────────────────
    : ( Vec u ) m ( vec_new [u] )
    ( label m `WWW` )
    ( label m `Example` )
    ( vec_push [u] m 0 )  // ends at 13
    ( label m `ftp` )  // at 13
    ( vec_push [u] m 192 )
    ( vec_push [u] m 4 )  // a pointer to `Example`
    ( say `past a plain name:     ` ( dns_name_skip m 0 ( vec_len [u] m ) ) )
    ( say `past a pointed name:   ` ( dns_name_skip m 13 ( vec_len [u] m ) ) )
    ( say `labels only, plain:    ` ( dns_label_name m 0 ( vec_len [u] m ) ) )
    ( say `labels only, pointer:  ` ( dns_label_name m 13 ( vec_len [u] m ) ) )
    ( say `name past the end:     ` ( dns_name_skip m 40 ( vec_len [u] m ) ) )
    ( say `name before the start: ` ( dns_name_skip m -1 ( vec_len [u] m ) ) )
    ( say `cut before the zero:   ` ( dns_label_name m 0 12 ) )
    ( say `cut inside a label:    ` ( dns_name_skip m 0 6 ) )
    ( say `cut inside a pointer:  ` ( dns_name_skip m 13 18 ) )
    ( text `text:                  ` m 0 )
    ( text `text through a pointer:` m 13 )
    ( text `the root:              ` m 12 )
    ( text `past the end:          ` m 40 )

    // A pointer to itself, and one forwards.
    : ( Vec u ) p ( vec_new [u] )
    ( vec_push [u] p 192 )
    ( vec_push [u] p 0 )
    ( text `a pointer to itself:   ` p 0 )
    ( vec_clear [u] p )
    ( vec_push [u] p 192 )
    ( vec_push [u] p 2 )
    ( label p `a` )
    ( vec_push [u] p 0 )
    ( text `a pointer forwards:    ` p 0 )
    // Two that point at each other: `a` → 3 → 0.
    ( vec_clear [u] p )
    ( label p `a` )
    ( vec_push [u] p 192 )
    ( vec_push [u] p 4 )
    ( vec_push [u] p 192 )
    ( vec_push [u] p 0 )
    ( text `a loop of two:         ` p 4 )
    // Half a pointer; length bytes no name has (64 to 191).
    ( vec_clear [u] p )
    ( vec_push [u] p 192 )
    ( say `half a pointer:        ` ( dns_name_skip p 0 ( vec_len [u] p ) ) )
    ( text `half a pointer:        ` p 0 )
    ( vec_clear [u] p )
    ( labels p 1 64 )
    ( vec_push [u] p 0 )
    ( say `a label of 64:         ` ( dns_name_skip p 0 ( vec_len [u] p ) ) )
    ( text `a label of 64:         ` p 0 )

    // 255 bytes with the end is a name, 256 is none.
    ( vec_clear [u] p )
    ( labels p 3 63 )
    ( labels p 1 61 )
    ( vec_push [u] p 0 )
    ( say `a name of 255 bytes:   ` ( dns_label_name p 0 ( vec_len [u] p ) ) )
    ( say `its text:              ` ( string_len ( dns_name_text p 0 ) ) )
    ( vec_clear [u] p )
    ( labels p 3 63 )
    ( labels p 1 62 )
    ( vec_push [u] p 0 )
    ( say `one of 256:            ` ( dns_label_name p 0 ( vec_len [u] p ) ) )
    ( text `one of 256:            ` p 0 )

    // A dot, a backslash, a NUL and a byte above 126 inside a label.
    ( vec_clear [u] p )
    ( label p `a.b\\` )
    ( vec_push [u] p 3 )
    ( vec_push [u] p 0 )
    ( vec_push [u] p 200 )
    ( vec_push [u] p 32 )
    ( vec_push [u] p 0 )
    ( text `odd bytes escaped:     ` p 0 )
    ( nurl_print `net_dnswire done\n` )
    ^ 0
}
