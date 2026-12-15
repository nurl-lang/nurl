// A generic struct applied only inside a function body, to a concrete
// struct whose name is shaped like a type parameter (`P`, one capital
// letter): the pre-scan no longer reads bodies, so the instance
// `Box__P` is made where the body's code first names it
// (__inst_on_demand, AGORA-1282). The argument is bound — a declared
// struct — so the instance is concrete, not deferred as a template's
// `A` is. `shadowed` binds a value named `Q` before naming `( Box Q )`:
// the newest entry for `Q` is that value, and the struct is still the
// type the application means.

: P { i x }
: Q { i y }

: Box [A] {
    A value
    i n
}

@ shadowed → i {
    : i Q 1
    : ( Box Q ) b @ ( Box Q ) { @ Q { 10 } Q }
    ^ + . . b value y . b n
}

@ main → i {
    : ( Box P ) b @ ( Box P ) { @ P { 40 } 2 }
    : i r + . . b value x . b n
    ( nurl_println ( nurl_str_int r ) )
    ( nurl_println ( nurl_str_int ( shadowed ) ) )
    ^ 0
}
