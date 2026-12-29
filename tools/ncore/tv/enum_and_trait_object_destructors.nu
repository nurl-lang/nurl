// (AGORA-1952) The destructors nurlc writes for an enum, whose payloads are a handle's
// memory (`Text`), a handle under a test (`Kept`), a boxed struct (`Both`) and, in
// stages, a value whose destructor may panic with another after it (`Trio`); one of a
// boxed value of one pointer that has a destructor of its own (`Mine`); two handles, each
// under a test (`Duo`); a box of plain words after one that may panic (`Plain`);
// a boxed vector (`Wide`); and for a trait
// object. selftest.sh takes a variant's test out, a payload's release, a box's,
// writes one twice, and takes a payload or a box out of the journal.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/rc.nu`

: Pair { String a String b }

: Bomb { i n String t }

% Drop Bomb { @ drop Bomb b → v { ? == . b n 7 { ( nurl_panic `a destructor that panics` ) } {} } }

: | Ev { Quiet i Text String Kept ( Rc i ) Both Pair Trio Bomb String Names ( Vec String ) Words [String }

: Own { String t }

% Drop Own { @ drop Own o → v { ( nurl_println ( string_data . o t ) ) } }

: | Seal { Open i Mine Own }

: | Twin { Lone i Duo ( Rc i ) ( Rc i ) }

: W { i a i b }

: | Mix { None i Plain Bomb W }

: | Lane { Nil i Wide v256 String }

% Show [T] { @ show T x → i }

: Card { String name }

% Show Card { @ show Card c → i { ^ ( string_len . c name ) } }

@ ev i k → Ev {
    ? == k 1 { ^ @ Ev { Text ( string_from `a text` ) } } {}
    ? == k 2 { ^ @ Ev { Kept ( rc_new [i] 5 ) } } {}
    ? == k 3 { ^ @ Ev { Both @ Pair { ( string_from `one` ) ( string_from `two` ) } } } {}
    ? == k 4 { ^ @ Ev { Trio @ Bomb { 7 ( string_from `boom` ) } ( string_from `after it` ) } } {}
    ? == k 5 { ^ @ Ev { Names ( vec_new [String] ) } } {}
    ? == k 6 { ^ @ Ev { Words [String | ( string_from `one` ) ( string_from `two` )] } } {}
    ^ @ Ev { Quiet k }
}

@ main → i {
    : ~ i k 0
    ~ < k 7 {
        ?? ( recover \ → v { : Ev e ( ev k ) ( nurl_println `made` ) } ) { T _ → {} F _ → { ( nurl_println `caught` ) } }
        = k + k 1
    }
    { : Lane w @ Lane { Nil 3 } }
    { : Mix m @ Mix { Plain @ Bomb { 1 ( string_from `a` ) } @ W { 1 2 } } }
    { : Twin t @ Twin { Duo ( rc_new [i] 1 ) ( rc_new [i] 2 ) } }
    { : Seal l @ Seal { Mine @ Own { ( string_from `sealed` ) } } }
    : %Show s ( dyn Show @ Card { ( string_from `a card` ) } )
    ^ - ( show s ) 6
}
