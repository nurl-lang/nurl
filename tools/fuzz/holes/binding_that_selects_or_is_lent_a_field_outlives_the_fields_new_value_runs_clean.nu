// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// …and however the binding came by the field's value: through a `?`, a
// `??`, or a call that lends it. Only a binding read out of the field by
// name was handed the old value.
// map: §7.6 | A3 | runs-clean | - | the binding that holds the old value takes it, told by the value's own pointer
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { String f ( Vec i ) v i n }

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ mkv i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ pick String a String b b c → String { ? c { ^ a } {} ^ b }

@ f b c → i {
    : ~ H h @ H { ( mk ) ( mkv 4 ) 1 }
    : String y ( string_from `another` )
    : ( Vec i ) z ( mkv 9 )
    : String s ? c . h f y
    : ( Vec i ) v ? c . h v z
    = . h f ( string_from `new` )
    = . h v ( mkv 1 )
    : i a + ( string_len s ) ( vec_len [i] v )
    ^ + a ( string_len . h f )
}

@ g b c → i {
    : ~ H h @ H { ( mk ) ( mkv 4 ) 1 }
    : String y ( string_from `another` )
    : String s ( pick . h f y c )
    = . h f ( string_from `new` )
    ^ + ( string_len s ) ( string_len . h f )
}

@ main → i {
    ? != + ( f T ) ( f F ) 45 { ( nurl_eprintln `probe check failed: a joined binding lost the value it selected` ) } {}
    ? != + ( g T ) ( g F ) 43 { ( nurl_eprintln `probe check failed: a lent binding lost the value it was lent` ) } {}
    ^ 0
}
