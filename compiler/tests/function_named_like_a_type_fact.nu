// A program's own function is called under the name it has, whatever the
// compiler notes of a type under that name (AGORA-1437). `drop##<T>` is the
// drop glue it makes, `sealed##<T>`, `ownty##<T>`, `cccst##<T>`, … are answers
// it keeps: the call of a function so named, over a value of the type, was
// taken for a method call and came out with no result type.
$ `stdlib/core/string.nu`

: Tag { i n }

// (a type with a `% Drop` of its own: `drop` is a method's name as well)
% Drop Tag { @ drop sink Tag t → v { ( nurl_print `tag released\n` ) } }

: Named { String s i k }

@ drop String a → i { ^ ( string_len a ) }

@ sealed Named a → i { ^ + . a k 1 }

@ ownty String a → s { ^ ( string_data a ) }

@ cccst Named a → s { ^ ( string_data . a s ) }

@ structdrop inout Named a → i { = . a k + . a k 10 ^ . a k }

@ dropqueued Named a String b → i { ^ + ( string_len . a s ) ( string_len b ) }

@ tnd Named a → Named { ^ @ Named { ( string_from `made` ) . a k } }

@ main → i {
    : Tag t @ Tag { 1 }
    : String p ( string_from `abc` )
    : ~ Named n @ Named { ( string_from `named` ) 4 }
    : i a ( drop p )
    : i b ( sealed n )
    : i c ( structdrop n )
    : i d ( dropqueued n p )
    : Named m ( tnd n )
    : ~ i i 0
    ~ < i 2 {
        ( nurl_print ( ownty p ) ) ( nurl_print ` ` )
        ( nurl_print ( cccst n ) ) ( nurl_print ` ` )
        ( nurl_print ( cccst m ) ) ( nurl_print `\n` )
        = i + i 1
    }
    ( nurl_print ( nurl_str_cat3 ( nurl_str_int a ) ` ` ( nurl_str_int b ) ) )
    ( nurl_print ( nurl_str_cat3 ` ` ( nurl_str_int c ) ` ` ) )
    ( nurl_print ( nurl_str_cat3 ( nurl_str_int d ) ` ` ( nurl_str_int . m k ) ) )
    ( nurl_print `\n` )
    ^ 0
}
