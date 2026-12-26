// An error inside an arm of a `?` that a binding waits for: the function behind
// it, whose join selects an `inout` parameter, is compiled as if there were none.
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v {} }

@ bad b c → i { : i x ? c ? ! c 1 { 2 } { 3 } ^ x }

@ good b c inout ? H p → ?H { : ?H x p ^ ? c x p }

@ main → i { ^ 0 }
