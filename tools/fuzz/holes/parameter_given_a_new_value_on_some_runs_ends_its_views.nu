// parameter_given_a_new_value_on_some_runs_ends_its_views: `advance` gives its `inout` parameter a fresh value on some runs and its own on the others. Its callers were not told that it may replace the value, so a view of theirs stayed good past the call.
// map: §2.10 | A2 | rejected | - | AGORA-1481: a view read past a call that gives its `inout` argument a fresh value on one arm only
$ `stdlib/core/string.nu`

: C { String s i n }

@ fresh → C { ^ @ C { ( string_from `a text long enough for a block of its own` ) 1 } }

@ advance inout C c i k → v { = c ? > k 0 ( fresh ) c }

@ use i k → i {
    : ~ C c ( fresh )
    : s v ( string_data . c s )
    ( advance c k )
    ^ ( nurl_str_len v )
}

@ main → i { ( nurl_println_int ( use 1 ) ) ^ 0 }
