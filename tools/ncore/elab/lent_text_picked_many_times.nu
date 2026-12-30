// AGORA-2030: a name for what a call lends of the name before it, handed to it
// twice, twenty-four times over: whether the last one is lent is asked once a
// name, not once a path (2^24), in a function that answers per call.
$ `stdlib/core/string.nu`

@ pick String a String b b c → String { ? c { ^ a } {} ^ b }

@ go String a b c → String {
    : String x1 ( pick a a c )
    : String x2 ( pick x1 x1 c )
    : String x3 ( pick x2 x2 c )
    : String x4 ( pick x3 x3 c )
    : String x5 ( pick x4 x4 c )
    : String x6 ( pick x5 x5 c )
    : String x7 ( pick x6 x6 c )
    : String x8 ( pick x7 x7 c )
    : String x9 ( pick x8 x8 c )
    : String x10 ( pick x9 x9 c )
    : String x11 ( pick x10 x10 c )
    : String x12 ( pick x11 x11 c )
    : String x13 ( pick x12 x12 c )
    : String x14 ( pick x13 x13 c )
    : String x15 ( pick x14 x14 c )
    : String x16 ( pick x15 x15 c )
    : String x17 ( pick x16 x16 c )
    : String x18 ( pick x17 x17 c )
    : String x19 ( pick x18 x18 c )
    : String x20 ( pick x19 x19 c )
    : String x21 ( pick x20 x20 c )
    : String x22 ( pick x21 x21 c )
    : String x23 ( pick x22 x22 c )
    : String x24 ( pick x23 x23 c )
    ? c { ^ x24 } {}
    ^ ( string_from `own` )
}

@ main → i {
    : String s ( string_from `abc` )
    : String r ( go s T )
    ( nurl_println_int ( string_len r ) )
    : String q ( go s F )
    ( nurl_println_int ( string_len q ) )
    ^ 0
}
