// value_arm_enum_of_maps.nu — an arm whose value is an enum that may hold a
// map, a set, a deque or a Dict of itself drops its locals: what such a value
// holds is its elements, as a Vec's is, and none of these can point into the
// arm. Taken for a handle that might, it kept every local of the arm past its
// end, and they leaked.

$ `stdlib/core/string.nu`
$ `stdlib/std/deque.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`

& `libc` @ nurl_alloc_count → i

& `libc` @ nurl_free_count → i

: | Bad { No }

: | Mapped { MText String MOf ( HashMap String Mapped ) }

: | Queued { QText String QOf ( Deque Queued ) }

: | Named { NText String NOf ( Dict Named ) }

: | Sets { SText String SOf ( Set i ) SKids ( Vec Sets ) }

unsafe @ live → i { ^ - ( nurl_alloc_count ) ( nurl_free_count ) }

@ text → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ mapped i k → !Mapped Bad {
    ^ ? < k -5 { @ !Mapped Bad { F No } } {
        : ?Mapped got ? < k 0 @ ?Mapped { F } @ ?Mapped { T @ Mapped { MText ( text ) } }
        : !Mapped Bad out ?? got { T m → @ !Mapped Bad { T ( mem_dup m ) } F → @ !Mapped Bad { F No } }
        out
    }
}

@ queued i k → !Queued Bad {
    ^ ? < k -5 { @ !Queued Bad { F No } } {
        : ?Queued got ? < k 0 @ ?Queued { F } @ ?Queued { T @ Queued { QText ( text ) } }
        : !Queued Bad out ?? got { T m → @ !Queued Bad { T ( mem_dup m ) } F → @ !Queued Bad { F No } }
        out
    }
}

@ named i k → !Named Bad {
    ^ ? < k -5 { @ !Named Bad { F No } } {
        : ?Named got ? < k 0 @ ?Named { F } @ ?Named { T @ Named { NText ( text ) } }
        : !Named Bad out ?? got { T m → @ !Named Bad { T ( mem_dup m ) } F → @ !Named Bad { F No } }
        out
    }
}

@ sets i k → !Sets Bad {
    ^ ? < k -5 { @ !Sets Bad { F No } } {
        : ?Sets got ? < k 0 @ ?Sets { F } @ ?Sets { T @ Sets { SText ( text ) } }
        : !Sets Bad out ?? got { T m → @ !Sets Bad { T ( mem_dup m ) } F → @ !Sets Bad { F No } }
        out
    }
}

@ main → i {
    : i before ( live )
    : ~ i good 0
    : ~ i k -10
    ~ < k 10 {
        = good + good + + + ?? ( mapped k ) { T _ → 1 F _ → 0 } ?? ( queued k ) { T _ → 1 F _ → 0 } ?? ( named k ) { T _ → 1 F _ → 0 } ?? ( sets k ) { T _ → 1 F _ → 0 }
        = k + k 1
    }
    ( nurl_print `made: ` )
    ( nurl_println_int good )
    ( nurl_print `left: ` )
    ( nurl_println_int - ( live ) before )
    ^ 0
}
