// slice_literal_as_an_argument_and_nested_slice_types_runs_clean: `( len2 1 [String | …] )`: a slice literal handed to a call that only reads it
// main ec5b67431: the literal leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1512: a slice literal as an argument
$ `stdlib/core/string.nu`

: H { i a }
: HP { i a String s }
: Wr { [HP x i n }
@ len2 i q [String h → i { ^ . h length }
@ main → i {
    : String s ( string_from `a text long enough for the heap` )
    : Wr t @ Wr { [HP | @ HP { 1 ( string_from `another text long enough for it` ) }] 1 }
    : [[HP r [[HP | [HP | @ HP { 2 ( string_from `a third text long enough for it` ) }]]
    ( nurl_println_int + + . . t x length . r length ( len2 1 [String | s ( mem_dup s )] ) )
    ^ 0
}
