// view_followed_into_a_vec_each_loop_round_read_after_the_vec_is_cleared: a String is pushed into a Vec each round of a loop, a view of it kept in a binding that outlives the round goes with it, and the next round clears the Vec, pushes a new String and reads the kept view.
// The move made the view's loan of the Vec's element live again under the number it had the round before, and the binding that held it ended with it: the read of the freed String was accepted. A loan made again for a moved value leaves what still holds the ended one its ended stand-in, as every loan made again does.
// main b95ef7793: accepted (ASan: heap-use-after-free).
// map: §2.10 | A1 | rejected | - | AGORA-1568: a view re-homed by the move of what it views, round after round, read after the round that ended it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    : ( Vec String ) went ( vec_new [String] )
    : ~ ( Slice u ) kept ( slice_empty [u] )
    : ~ i k 0
    ~ < k 4 {
        ( vec_clear [String] went )
        : String b ( string_from `a text long enough to be on the heap, surely so` )
        : ( Slice u ) view ( string_bytes b )
        ( vec_push [String] went b )
        ? > ( slice_len [u] kept ) 3 { ( nurl_println ( nurl_str_int # i ( slice_at [u] kept 2 ) ) ) } {}
        = kept view
        = k + k 1
    }
    ^ 0
}
