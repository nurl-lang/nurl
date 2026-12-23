// AGORA-1569: a text's white space is the text's, at its start as at its
// end; white space alone between two elements is layout, and dropped.
$ `stdlib/ext/xml.nu`

@ show s text → v {
    ?? ( xml_parse text ) {
        T x → { ( nurl_print `[` ) ( nurl_print ( string_data ( xml_stringify x ) ) ) ( nurl_println `]` ) }
        F _ → { ( nurl_println `error` ) }
    }
}

@ main → i {
    ( show `<a> x </a>` )
    ( show `<p>one <b>two</b> three</p>` )
    ( show `<p>\n\tline\n</p>` )
    ( show `<a>\n  <b/>\n  <c/>\n</a>` )
    ( show `<a><!-- c --> x</a>` )
    ( show `<a> &lt; </a>` )
    ^ 0
}
