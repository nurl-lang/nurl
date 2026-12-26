// A constant is known by name before anything is compiled, as a function is:
// a body above its declaration, one in a module that this file imports and
// that imports it back, and another constant's expression read it.
$ `compiler/tests/constant_used_above_its_declaration_mod.nu`

@ early → i { ^ + K DAY }

@ name → s { ^ TITLE }

@ half → f { ^ HALF }

@ on → b { ^ ON }

@ shadowed i K → i { ^ K }

@ local → i { : i DAY 3 ^ DAY }

@ captured → i { : ( @ i ) c \ → i { ^ DAY } ^ ( c ) }

@ arm i x → s { ^ ?? x { 7 → `seven` _ → TITLE } }

: i DAY * HOUR 24
// (…through one that is another's name alone)
: i NEXT + SAME 1
: i SAME DAY
: i HOUR * MIN 60
: i MIN 60
: i K 7
: s TITLE `title`
: f HALF 0.5
: b ON T
: u BYTE 200
: f32 QUARTER 0.25

@ main → i {
    ( nurl_println_int ( early ) )
    ( nurl_println ( name ) )
    ( nurl_println ? == ( half ) 0.5 `half` `no` )
    ( nurl_println ? ( on ) `on` `off` )
    ( nurl_println_int ( shadowed 5 ) )
    ( nurl_println_int ( local ) )
    ( nurl_println_int ( captured ) )
    ( nurl_println ( arm 1 ) )
    ( nurl_println_int ( mod_reads ) )
    ( nurl_println_int NEXT )
    ^ 0
}
