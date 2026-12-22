// hash_slots_strides.nu — a key is found in a few steps whatever the keys
// have in common. For each family of keys, under `hash_int` and under a hash
// that is the key itself, a table is filled as a map fills it, and the
// groups of eight slots a lookup reads past the key's home are counted: per
// hundred keys, for the keys in the table and for as many that are not. A
// count, so it is the same on every machine. It must not grow with the
// table; with slots taken from the hash's low bits alone it is n/2 a key for
// keys that share them. The walk here follows what stdlib/std/slots.nu says
// of a probe, and the map must have its keys in the slots it finds.

$ `stdlib/core/vec.nu`
$ `stdlib/std/slots.nu`
$ `stdlib/std/hashmap.nu`

@ family_key i fam i k → i {
    ? == fam 0 { ^ k } {}
    ? == fam 1 { ^ << k 3 } {}
    ? == fam 2 { ^ << k 12 } {}
    ? == fam 3 { ^ << k 20 } {}
    ? == fam 4 { ^ << k 32 } {}
    ? == fam 5 { ^ << k 48 } {}
    ? == fam 6 { ^ * k 1000000 } {}
    ? == fam 7 { ^ * k 1597 } {}
    ? == fam 8 { ^ - 0 << k 16 } {}
    // A row and one of 32 columns, packed in one word.
    ? == fam 9 { ^ | << / k 32 32 % k 32 } {}
    // The bits of the doubles 1.0, 2.0, 3.0, …
    : i n + k 1
    : i e - 63 # i ( nurl_clz # u64 n )
    ^ | << + 1023 e 52 & << n - 52 e 4503599627370495
}

@ family_name i fam → s {
    ^ ? == fam 0 `k          ` ? == fam 1 `k << 3     ` ? == fam 2 `k << 12    ` ? == fam 3 `k << 20    ` ? == fam 4 `k << 32    ` ? == fam 5 `k << 48    ` ? == fam 6 `k * 1000000` ? == fam 7 `k * 1597   ` ? == fam 8 `-(k << 16) ` ? == fam 9 `row, column` `doubles    `
}

// What the probe of a hash finds: the slot, and the groups read to get there.
: Way { i slot i groups }

// Walk the probe of the hash `h` in a table whose slot k holds a key when
// `used` k is 1: the first empty slot. 0 groups when that is its home.
@ way_of ( Vec i ) used i cap i h → Way {
    : i home & h - cap 1
    ? == ( vec_at [i] used home ) 0 { ^ @ Way { home 0 } } {}
    : i last - >> cap 3 1
    : i step ( _slots_step h )
    : ~ i g & >> h 3 last
    : ~ i n 1
    ~ <= n + last 1 {
        : ~ i k 0
        ~ < k 8 {
            : i slot + << g 3 k
            ? == ( vec_at [i] used slot ) 0 { ^ @ Way { slot n } } {}
            = k + k 1
        }
        = g & + g step last
        = n + n 1
    }
    ^ @ Way { -1 n }
}

@ measure i fam i n ( @ i i ) hash_fn → v {
    : ~ i cap 8
    ~ >= * + n 1 4 * cap 3 { = cap * cap 2 }
    : ( Vec i ) used ( vec_zeroed [i] cap )
    : ( Vec i ) held ( vec_zeroed [i] cap )
    : ( HashMap i i ) m ( map_with_cap [i i] cap hash_fn )
    : ( @ b i i ) eq_fn \ i a i b → b { ^ == a b }
    : ~ i hit 0
    : ~ i miss 0
    : ~ i k 0
    ~ < k n {
        : i key ( family_key fam k )
        : Way w ( way_of used cap ( hash_fn key ) )
        ( vec_put [i] used . w slot 1 )
        ( vec_put [i] held . w slot key )
        = hit + hit . w groups
        : ?i _old ( map_set [i i] m key k hash_fn eq_fn )
        = k + k 1
    }
    = k n
    ~ < k * 2 n {
        : Way w ( way_of used cap ( hash_fn ( family_key fam k ) ) )
        = miss + miss . w groups
        = k + k 1
    }
    ( nurl_print `  ` ) ( nurl_print ( nurl_str_int / * hit 100 n ) )
    ( nurl_print `/` ) ( nurl_print ( nurl_str_int / * miss 100 n ) )
    // The map put its keys in the same slots: in slot order they are the same.
    : ( Vec i ) keys ( map_keys [i i] m )
    : ~ b same & == ( map_cap [i i] m ) cap == ( vec_len [i] keys ) n
    : ~ i at 0
    = k 0
    ~ & same < k cap {
        ? == ( vec_at [i] used k ) 1 {
            = same & < at ( vec_len [i] keys ) == ( vec_at [i] keys at ) ( vec_at [i] held k )
            = at + at 1
        } {}
        = k + k 1
    }
    ? ! same { ( nurl_print ` (the map's slots differ)` ) } {}
}

// A key added after removals goes to the first slot of its probe that holds
// no key, a removed one's included, so a table does not fill up with holes.
@ reuse i fam ( @ i i ) hash_fn → b {
    : i cap 1024
    : ( Vec i ) used ( vec_zeroed [i] cap )
    : ( Vec i ) held ( vec_zeroed [i] cap )
    : ( HashMap i i ) m ( map_with_cap [i i] cap hash_fn )
    : ( @ b i i ) eq_fn \ i a i b → b { ^ == a b }
    : ~ i k 0
    ~ < k 600 {
        ? == k 400 {
            // Room for the last 200: every other key goes.
            : ~ i slot 0
            ~ < slot cap {
                ? & == ( vec_at [i] used slot ) 1 == % slot 2 0 {
                    : ?i _gone ( map_remove [i i] m ( vec_at [i] held slot ) hash_fn eq_fn )
                    ( vec_put [i] used slot 0 )
                } {}
                = slot + slot 1
            }
        } {}
        : i key ( family_key fam k )
        : Way w ( way_of used cap ( hash_fn key ) )
        ( vec_put [i] used . w slot 1 )
        ( vec_put [i] held . w slot key )
        : ?i _old ( map_set [i i] m key k hash_fn eq_fn )
        = k + k 1
    }
    : ( Vec i ) keys ( map_keys [i i] m )
    : ~ b same == ( map_cap [i i] m ) cap
    : ~ i at 0
    = k 0
    ~ & same < k cap {
        ? == ( vec_at [i] used k ) 1 {
            = same & < at ( vec_len [i] keys ) == ( vec_at [i] keys at ) ( vec_at [i] held k )
            = at + at 1
        } {}
        = k + k 1
    }
    ^ & same == at ( vec_len [i] keys )
}

// The keys a lookup compares: about one for a key in the map and none for
// one that is not, as the state bytes carry seven bits of each hash.
@ compared i fam ( @ i i ) hash_fn → v {
    : i n 3000
    : ( Vec i ) count ( vec_zeroed [i] 1 )
    : ( @ b i i ) eq_fn \ i a i b → b {
        ( vec_put [i] count 0 + ( vec_at [i] count 0 ) 1 )
        ^ == a b
    }
    : ( HashMap i i ) m ( map_new [i i] )
    : ~ i k 0
    ~ < k n { : ?i _old ( map_set [i i] m ( family_key fam k ) k hash_fn eq_fn ) = k + k 1 }
    ( vec_put [i] count 0 0 )
    = k 0
    ~ < k n { : b _in ( map_contains [i i] m ( family_key fam k ) hash_fn eq_fn ) = k + k 1 }
    : i hits ( vec_at [i] count 0 )
    ~ < k * 2 n { : b _in ( map_contains [i i] m ( family_key fam k ) hash_fn eq_fn ) = k + k 1 }
    ( nurl_print `; keys compared ` ) ( nurl_print ( nurl_str_int / * hits 100 n ) )
    ( nurl_print `/` ) ( nurl_print ( nurl_str_int / * - ( vec_at [i] count 0 ) hits 100 n ) )
}

@ main → i {
    ( nurl_print `groups read per 100 keys, found/missing, at n = 750, 3000, 12000\n` )
    : ~ i which 0
    ~ < which 2 {
        ( nurl_print ? == which 0 `hash_int\n` `the key itself\n` )
        : ( @ i i ) hash_fn ? == which 0 \ i x → i { ^ ( hash_int x ) } \ i x → i { ^ x }
        : ~ i fam 0
        ~ < fam 11 {
            ( nurl_print `  ` ) ( nurl_print ( family_name fam ) )
            ( measure fam 750 hash_fn ) ( measure fam 3000 hash_fn ) ( measure fam 12000 hash_fn )
            ( compared fam hash_fn )
            ? ! ( reuse fam hash_fn ) { ( nurl_print ` (a removed key's slot is not taken)` ) } {}
            ( nurl_print `\n` )
            = fam + fam 1
        }
        = which + which 1
    }
    ^ 0
}
