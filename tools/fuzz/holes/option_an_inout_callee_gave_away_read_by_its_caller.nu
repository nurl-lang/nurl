// option_an_inout_callee_gave_away_read_by_its_caller: `@ giv inout ?String z { ^ ( eat z ) }`, then the caller reads its option
// Closed (AGORA-1525): the callee leaves the place empty, and reading it before a new value is refused.
// main 949df9abd: refused as moved into the callee; the probe holds the fix to the refusal.
// map: §7.6 | A3 | rejected | - | AGORA-1525: an option an `inout` callee handed over is read by its caller
$ `stdlib/core/string.nu`

@ eat sink ? String a → i { ^ ?? a { T s → ( string_len s ) F → 0 } }

@ giv inout ? String z → i { ^ ( eat z ) }

@ main → i {
    : ~ ? String v @ ?String { T ( string_from `a string that is long enough` ) }
    ( nurl_println_int ( giv v ) )
    ( nurl_println_int ?? v { T s → ( string_len s ) F → 0 } )
    ^ 0
}
