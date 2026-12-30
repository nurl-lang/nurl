// closure_hands_capture_to_private_fn.nu — a closure that hands a captured
// binding to an `inout` parameter changes the binding, whatever the function is
// called: a `__` one, private to its file, was looked up by the name it is
// spelled with and not found, so the closure changed a copy (AGORA-2114).
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

@ __set inout i r i by → b { = r + r by ^ T }

@ __two i x inout i r → b { = r + x r ^ T }

@ __gen [A] inout A r A x → b { = r x ^ T }

@ gen2 [A] inout A r A x → b { = r x ^ T }

: C { i n i m }

% Bump { @ bump inout Self a i k → v }

% Bump C { @ bump inout C a i k → v { = . a n + . a n k } }

@ __fld inout i r → v { = r + r 100 }

@ __str inout String r → v { = r ( string_from `new` ) }

@ run ( @ v ) f → v { ( f ) }

@ say i x → v { ( nurl_println ( nurl_str_int x ) ) }

@ main → i {
    : ~ i a 1 ( run \ → v { : b _b ( __set a 2 ) } ) ( say a )
    : ~ i b 1 ( run \ → v { : b _b ( __set b by : 3 ) } ) ( say b )
    : ~ i c 1 ( run \ → v { : b _b ( __two x : 4 r : c ) } ) ( say c )
    : ~ i d 1 ( run \ → v { : b _b ( __two + 1 2 d ) } ) ( say d )
    : ~ i e 1 ( run \ → v { : b _b ( __gen [i] e 9 ) } ) ( say e )
    : ~ i f 1 ( run \ → v { : b _b ( gen2 [i] f 9 ) } ) ( say f )
    : ~ C g @ C { 1 2 } ( run \ → v { ( bump g 5 ) } ) ( say . g n )
    : ~ C h @ C { 1 2 } ( run \ → v { ( __fld . h m ) } ) ( say . h m )
    : ~ String s ( string_from `old` ) ( run \ → v { ( __str s ) } ) ( nurl_println ( string_data s ) )
    : ~ i k 1 ( run \ → v { ( run \ → v { : b _b ( __set k 2 ) } ) } ) ( say k )
    ^ 0
}
