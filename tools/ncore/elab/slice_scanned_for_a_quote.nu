// (AGORA-1312) `slice_index_unquoted`, a proved row: the first index of a
// view at or past a number holding a quote, a backslash or a control byte,
// or -1 — the view's read, checked live, then a number the model does not
// track; its two numbers read first (a field's projection among them,
// checked live). C.Elab's intrSliceP.
$ `stdlib/core/slice.nu`

: Probe { i from i quote }

@ main → i {
    : ( Slice u ) t ( slice_of_str `say "hi" \n` )
    : i a ( slice_index_unquoted t 0 34 )
    : Probe p @ Probe { 5 34 }
    : i b ( slice_index_unquoted t . p from . p quote )
    : i c ( slice_index_unquoted t 40 34 )
    ( nurl_println_int a )
    ( nurl_println_int b )
    ^ + + a b c
}
