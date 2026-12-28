// A closure of unknown body may have left a view of any part of what it was handed. Of more
// than 64 parts one loan is kept, on the whole: a change of any ends it (AGORA-1936).
// map: §2.4 | A2 | rejected | - | one loan stands for many parts, and a change of any of them ends it

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: A { String f0 String f1 String f2 String f3 String f4 String f5 String f6 String f7 String f8 }

: B { i n A a0 A a1 A a2 A a3 A a4 A a5 A a6 A a7 A a8 }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ mka → A { ^ @ A { ( mk 1 ) ( mk 1 ) ( mk 1 ) ( mk 1 ) ( mk 1 ) ( mk 1 ) ( mk 1 ) ( mk 1 ) ( mk 1 ) } }

@ go ( @ v B ( Vec s ) ) f → v {
    : ~ B x @ B { 0 ( mka ) ( mka ) ( mka ) ( mka ) ( mka ) ( mka ) ( mka ) ( mka ) ( mka ) }
    : ( Vec s ) o ( vec_new [s] )
    ( f x o )
    = . . x a3 f4 ( mk 2 )
    ?? ( vec_get [s] o 0 ) { T a → { ( nurl_println a ) } F → {} }
}

@ main → i {
    ( go \ B x ( Vec s ) o → v { ( vec_push [s] o ( string_data . . x a3 f4 ) ) } )
    ^ 0
}
