// containers_before_their_first_element.nu — a HashMap, a Set and a Deque
// that never held anything have no storage at all. Every operation works on
// one: it answers "nothing there", walks nothing, copies to another empty
// one, and the first element after a copy, a clear or a removal goes in as
// it would anywhere. Under the sanitizers a read through the storage that is
// not there shows.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`
$ `stdlib/std/deque.nu`

: ~ i checks 0

@ check b ok s what → v {
    = checks + checks 1
    ? ok {} { ( nurl_print `FAIL ` ) ( nurl_println what ) }
}

@ text i k → String { ^ ( string_from ( nurl_str_int k ) ) }

@ nothing [A] ? A o → b { ^ ?? o { T _x → F F → T } }

@ main → i {
    : ( @ i String ) h \ String s → i { ^ ( hash_string ( string_data s ) ) }
    : ( @ b String String ) e \ String a String b → b { ^ != 0 ( nurl_str_eq ( string_data a ) ( string_data b ) ) }
    : ( HashMap String String ) m ( map_new [String String] )
    ( check & == ( map_len [String String] m ) 0 == ( map_cap [String String] m ) 0 `map: length and capacity` )
    ( check ( map_is_empty [String String] m ) `map: is empty` )
    ( check ( nothing [String] ( map_get [String String] m ( text 1 ) h e ) ) `map: get` )
    ( check ! ( map_contains [String String] m ( text 1 ) h e ) `map: contains` )
    ( check ( nothing [String] ( map_remove [String String] m ( text 1 ) h e ) ) `map: remove` )
    : ~ i walked 0
    ( map_each [String String] m \ String _k String _v → v { = walked + walked 1 } )
    ( check == walked 0 `map: each` )
    ( check == ( map_fold [String String i] m 0 \ i a String _k String _v → i { ^ + a 1 } ) 0 `map: fold` )
    ( check == ( vec_len [String] ( map_keys [String String] m ) ) 0 `map: keys` )
    ( check == ( vec_len [String] ( map_values [String String] m ) ) 0 `map: values` )
    : ( HashMap String String ) mc ( map_clone [String String] m )
    ( check == ( map_cap [String String] mc ) 0 `map: a copy is as empty` )
    : ?String _m1 ( map_set [String String] mc ( text 1 ) ( text 2 ) h e )
    ( check & == ( map_len [String String] mc ) 1 == ( map_len [String String] m ) 0 `map: the copy's first entry` )

    : ( Set String ) st ( set_new [String] )
    ( check & & == ( set_len [String] st ) 0 == ( set_cap [String] st ) 0 ( set_is_empty [String] st ) `set: length and capacity` )
    ( check ! ( set_contains [String] st ( text 1 ) h e ) `set: contains` )
    ( check ! ( set_remove [String] st ( text 1 ) h e ) `set: remove` )
    ( set_each [String] st \ String _e → v { = walked + walked 1 } )
    ( check == walked 0 `set: each` )
    ( check == ( set_fold [String i] st 0 \ i a String _e → i { ^ + a 1 } ) 0 `set: fold` )
    : ( Set String ) sc ( Set_clone [String] st )
    ( check ( set_add [String] sc ( text 1 ) h e ) `set: the copy's first element` )
    ( check & == ( set_len [String] sc ) 1 == ( set_len [String] st ) 0 `set: the copy alone has it` )
    ( check == ( set_len [String] ( set_union [String] st sc h e ) ) 1 `set: union` )
    ( check == ( set_len [String] ( set_intersect [String] st sc h e ) ) 0 `set: intersection` )
    ( check == ( set_len [String] ( set_diff [String] st sc h e ) ) 0 `set: difference` )

    : ( Deque String ) d ( deque_new [String] )
    ( check & == ( deque_len [String] d ) 0 ( deque_is_empty [String] d ) `deque: length` )
    ( check ( nothing [String] ( deque_pop_front [String] d ) ) `deque: pop at the front` )
    ( check ( nothing [String] ( deque_pop_back [String] d ) ) `deque: pop at the back` )
    ( check & ( nothing [String] ( deque_front [String] d ) ) ( nothing [String] ( deque_back [String] d ) ) `deque: the ends` )
    ( check ( nothing [String] ( deque_get [String] d 0 ) ) `deque: get` )
    ( deque_clear [String] d )
    : ( Deque String ) dc ( Deque_clone [String] d )
    ( deque_push_front [String] dc ( text 1 ) )
    ( check & == ( deque_len [String] dc ) 1 == ( deque_len [String] d ) 0 `deque: the copy's first element` )
    ( check ! ( nothing [String] ( deque_pop_back [String] dc ) ) `deque: and out again` )
    : ( Deque String ) dd ( Deque_clone [String] dc )
    ( deque_push_back [String] dd ( text 3 ) )
    ( check == ( deque_len [String] dd ) 1 `deque: a copy of one emptied again` )

    ( nurl_print ( nurl_str_int checks ) ) ( nurl_println ` checks` )
    ^ 0
}
