// field_with_many_readers_then_replaced_and_pushed_through_each_runs_clean: each of 48
// bindings reads one of two fields. The store hands the old value to the first that
// reads it, and each later one borrows from every one before it. A push through each:
// followed name by name along every way there, the check never came to an end.
// map: §7.6 | A3 | runs-clean | - | an effect reaches a place once, however many names lead there
$ `stdlib/core/string.nu`

: Box { String held String other i n }

@ want i got i is s what → v {
    ? != got is { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) } {}
}

@ f i p i old i oth → v {
    : ~ Box b @ Box { ( string_from `the text of the field` ) ( string_from `the other field` ) 1 }
    : ~ String k0 ? == p 0 . b held . b other
    : ~ String k1 ? == p 1 . b held . b other
    : ~ String k2 ? == p 2 . b held . b other
    : ~ String k3 ? == p 3 . b held . b other
    : ~ String k4 ? == p 4 . b held . b other
    : ~ String k5 ? == p 5 . b held . b other
    : ~ String k6 ? == p 6 . b held . b other
    : ~ String k7 ? == p 7 . b held . b other
    : ~ String k8 ? == p 8 . b held . b other
    : ~ String k9 ? == p 9 . b held . b other
    : ~ String k10 ? == p 10 . b held . b other
    : ~ String k11 ? == p 11 . b held . b other
    : ~ String k12 ? == p 12 . b held . b other
    : ~ String k13 ? == p 13 . b held . b other
    : ~ String k14 ? == p 14 . b held . b other
    : ~ String k15 ? == p 15 . b held . b other
    : ~ String k16 ? == p 16 . b held . b other
    : ~ String k17 ? == p 17 . b held . b other
    : ~ String k18 ? == p 18 . b held . b other
    : ~ String k19 ? == p 19 . b held . b other
    : ~ String k20 ? == p 20 . b held . b other
    : ~ String k21 ? == p 21 . b held . b other
    : ~ String k22 ? == p 22 . b held . b other
    : ~ String k23 ? == p 23 . b held . b other
    : ~ String k24 ? == p 24 . b held . b other
    : ~ String k25 ? == p 25 . b held . b other
    : ~ String k26 ? == p 26 . b held . b other
    : ~ String k27 ? == p 27 . b held . b other
    : ~ String k28 ? == p 28 . b held . b other
    : ~ String k29 ? == p 29 . b held . b other
    : ~ String k30 ? == p 30 . b held . b other
    : ~ String k31 ? == p 31 . b held . b other
    : ~ String k32 ? == p 32 . b held . b other
    : ~ String k33 ? == p 33 . b held . b other
    : ~ String k34 ? == p 34 . b held . b other
    : ~ String k35 ? == p 35 . b held . b other
    : ~ String k36 ? == p 36 . b held . b other
    : ~ String k37 ? == p 37 . b held . b other
    : ~ String k38 ? == p 38 . b held . b other
    : ~ String k39 ? == p 39 . b held . b other
    : ~ String k40 ? == p 40 . b held . b other
    : ~ String k41 ? == p 41 . b held . b other
    : ~ String k42 ? == p 42 . b held . b other
    : ~ String k43 ? == p 43 . b held . b other
    : ~ String k44 ? == p 44 . b held . b other
    : ~ String k45 ? == p 45 . b held . b other
    : ~ String k46 ? == p 46 . b held . b other
    : ~ String k47 ? == p 47 . b held . b other
    = . b held ( string_from `a new text` )
    ( string_push_str k0 `+` )
    ( string_push_str k1 `+` )
    ( string_push_str k2 `+` )
    ( string_push_str k3 `+` )
    ( string_push_str k4 `+` )
    ( string_push_str k5 `+` )
    ( string_push_str k6 `+` )
    ( string_push_str k7 `+` )
    ( string_push_str k8 `+` )
    ( string_push_str k9 `+` )
    ( string_push_str k10 `+` )
    ( string_push_str k11 `+` )
    ( string_push_str k12 `+` )
    ( string_push_str k13 `+` )
    ( string_push_str k14 `+` )
    ( string_push_str k15 `+` )
    ( string_push_str k16 `+` )
    ( string_push_str k17 `+` )
    ( string_push_str k18 `+` )
    ( string_push_str k19 `+` )
    ( string_push_str k20 `+` )
    ( string_push_str k21 `+` )
    ( string_push_str k22 `+` )
    ( string_push_str k23 `+` )
    ( string_push_str k24 `+` )
    ( string_push_str k25 `+` )
    ( string_push_str k26 `+` )
    ( string_push_str k27 `+` )
    ( string_push_str k28 `+` )
    ( string_push_str k29 `+` )
    ( string_push_str k30 `+` )
    ( string_push_str k31 `+` )
    ( string_push_str k32 `+` )
    ( string_push_str k33 `+` )
    ( string_push_str k34 `+` )
    ( string_push_str k35 `+` )
    ( string_push_str k36 `+` )
    ( string_push_str k37 `+` )
    ( string_push_str k38 `+` )
    ( string_push_str k39 `+` )
    ( string_push_str k40 `+` )
    ( string_push_str k41 `+` )
    ( string_push_str k42 `+` )
    ( string_push_str k43 `+` )
    ( string_push_str k44 `+` )
    ( string_push_str k45 `+` )
    ( string_push_str k46 `+` )
    ( string_push_str k47 `+` )
    ( want ( string_len k47 ) ? == p 47 old oth `the last reader` )
    ( want ( string_len k0 ) ? == p 0 old oth `the first reader` )
    ( want ( string_len . b held ) 10 `the new value` )
    ( want ( string_len . b other ) oth `the other field` )
}

@ main → i {
    ( f 48 0 63 )
    ^ 0
}
