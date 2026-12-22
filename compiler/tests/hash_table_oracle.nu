// hash_table_oracle.nu — HashMap and Set against a table of one flag and one
// value per possible key, over random inserts, removals, lookups and growth,
// under hashes that spread the keys, that keep their low bits equal, and
// that are the same for every key. After each step the answer is the
// model's; now and then the whole table is. A copy of the map, given the
// same operations, stays what the map is: its capacity and the order of its
// slots.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`

: Rng { i x }

@ next inout Rng g i below → i {
    : ~ i x . g x
    = x ^^ x & << x 13 9223372036854775807
    = x ^^ x >> x 7
    = x ^^ x & << x 17 9223372036854775807
    = . g x x
    ^ % x below
}

// The capacity and the slots in order.
@ layout ( HashMap i i ) m → i {
    : ( Vec i ) ks ( map_keys [i i] m )
    : ~ i sum ( map_cap [i i] m )
    : ~ i k 0
    ~ < k ( vec_len [i] ks ) { = sum + * sum 31 ( vec_at [i] ks k ) = k + k 1 }
    ^ sum
}

@ run s what i keys i steps i seed ( @ i i ) hash_fn → v {
    : ( @ b i i ) eq_fn \ i a i b → b { ^ == a b }
    : ~ Rng g @ Rng { seed }
    : ( HashMap i i ) m ( map_new [i i] )
    : ~ ( HashMap i i ) copy ( map_new [i i] )
    : ( HashMap String i ) named ( map_new [String i] )
    : ( Set i ) st ( set_new [i] )
    : ( Vec i ) has ( vec_zeroed [i] keys )
    : ( Vec i ) val ( vec_zeroed [i] keys )
    : ( @ i String ) hash_name \ String x → i { ^ ( hash_fn ( string_len x ) ) }
    : ( @ b String String ) eq_name \ String a String b → b { ^ ( string_eq a b ) }
    : ~ i live 0
    : ~ i bad 0
    : ~ i step 0
    ~ < step steps {
        = step + step 1
        : i k ( next g keys )
        // Stretches that mostly fill the table and stretches that mostly
        // empty it, so that it grows and is swept.
        : i lean ? == % / step 400 2 0 7 2
        : b was == ( vec_at [i] has k ) 1
        ? < ( next g 10 ) lean {
            ?? ( map_set [i i] m k step hash_fn eq_fn ) {
                T old → { ? ! & was == old ( vec_at [i] val k ) { = bad + bad 1 } {} }
                F _ → { ? was { = bad + bad 1 } {} }
            }
            : ?i _c ( map_set [i i] copy k step hash_fn eq_fn )
            ? == ( set_add [i] st k hash_fn eq_fn ) was { = bad + bad 1 } {}
            ? ! was { = live + live 1 } {}
            ( vec_put [i] has k 1 )
            ( vec_put [i] val k step )
        } {
            ?? ( map_remove [i i] m k hash_fn eq_fn ) {
                T old → { ? ! & was == old ( vec_at [i] val k ) { = bad + bad 1 } {} }
                F _ → { ? was { = bad + bad 1 } {} }
            }
            : ?i _c ( map_remove [i i] copy k hash_fn eq_fn )
            ? != ( set_remove [i] st k hash_fn eq_fn ) was { = bad + bad 1 } {}
            ? was { = live - live 1 } {}
            ( vec_put [i] has k 0 )
        }
        ? | != ( map_len [i i] m ) live != ( set_len [i] st ) live { = bad + bad 1 } {}
        // A lookup of another key, by the key and by a query of another type.
        : i q ( next g keys )
        : b there == ( vec_at [i] has q ) 1
        ?? ( map_get [i i] m q hash_fn eq_fn ) {
            T v → { ? ! & there == v ( vec_at [i] val q ) { = bad + bad 1 } {} }
            F _ → { ? there { = bad + bad 1 } {} }
        }
        ?? ( map_get_with [i i b] m T \ b _q → i { ^ ( hash_fn q ) } \ i a b _q → b { ^ == a q } ) {
            T v → { ? ! & there == v ( vec_at [i] val q ) { = bad + bad 1 } {} }
            F _ → { ? there { = bad + bad 1 } {} }
        }
        ? != ( set_contains [i] st q hash_fn eq_fn ) there { = bad + bad 1 } {}
        ? == % step 500 0 {
            : ~ i k2 0
            : ~ i sum 0
            ~ < k2 keys { ? == ( vec_at [i] has k2 ) 1 { = sum + sum + k2 ( vec_at [i] val k2 ) } {} = k2 + k2 1 }
            ? != ( layout copy ) ( layout m ) { = bad + bad 1 } {}
            = copy ( map_clone [i i] m )
            : i got ( map_fold [i i i] copy 0 \ i acc i key i v → i { ^ + acc + key v } )
            ? != got sum { = bad + bad 1 } {}
        } {}
        // Keys that own memory: the entry's key and value leave with it.
        ? == % step 8 0 {
            : ~ String name ( string_new )
            : ~ i c 0
            ~ < c % k 40 { ( string_push_char name 97 ) = c + c 1 }
            ? < ( next g 3 ) 2 { : ?i _o ( map_set [String i] named name step hash_name eq_name ) } { : ?i _o ( map_remove [String i] named name hash_name eq_name ) }
        } {}
    }
    ( nurl_print what ) ( nurl_print `: live ` ) ( nurl_print ( nurl_str_int live ) )
    ( nurl_print `, wrong answers ` ) ( nurl_print ( nurl_str_int bad ) ) ( nurl_print `\n` )
}

@ main → i {
    ( run `spread by hash_int   ` 900 40000 88172645463325252 \ i x → i { ^ ( hash_int x ) } )
    ( run `the key itself       ` 900 40000 1234567890123 \ i x → i { ^ x } )
    ( run `equal low bits       ` 900 40000 987654321987 \ i x → i { ^ << x 40 } )
    ( run `sixteen hashes       ` 300 20000 5555555555555 \ i x → i { ^ & x 15 } )
    ( run `one hash for all     ` 90 20000 777777777777 \ i x → i { ^ 7 } )
    ( run `negative hashes      ` 900 40000 424242424242 \ i x → i { ^ - -1 * x 8191 } )
    ^ 0
}
