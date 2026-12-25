// A number becomes no struct outside `unsafe`, whatever the struct holds: of
// a `Foo { s ptr }` it would be the address (AGORA-1796). The program's own
// `String` is a struct like that (AGORA-1753).
: Foo { s ptr }

: String { s ptr }

@ bound → v { : Foo x 12345 ( nurl_println . x ptr ) }

@ assigned → v { : ~ Foo x @ Foo { `a` } = x 77 ( nurl_println . x ptr ) }

@ own → v { : String x 5 ( nurl_println . x ptr ) }

@ main → i { ( bound ) ( assigned ) ( own ) ^ 0 }
