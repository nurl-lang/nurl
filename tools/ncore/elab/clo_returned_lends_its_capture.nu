// clo_returned_lends_its_capture: AGORA-1054. A function hands back a
// closure over a String parameter it only borrows. nurlc's environment
// holds the parameter's handle and never copies or releases it
// (`__capture_lends`), so the closure is a view of the caller's String: the
// code reads its capture as a slice, the literal packs `.view` of the
// parameter, and the function's result holds that view (`retclo`, rholds).
// The caller's String outlives every call of the closure.
$ `stdlib/core/string.nu`

@ mk String tag → ( @ i i ) { ^ \ i x → i { ^ + x ( string_len tag ) } }

@ main → i {
    : String tag ( string_from `a captured tag long enough for a heap buffer` )
    : ( @ i i ) g ( mk tag )
    ^ + ( g 1 ) ( g 2 )
}
