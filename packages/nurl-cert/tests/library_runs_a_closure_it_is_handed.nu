// (AGORA-1303) A library function that only runs the closure it is handed
// (its summary's `invoke_only`: `vec_each`, `vec_fold`) is assumed by a stub
// that names the closure's interface as a call: a real body runs it, and
// the closure's own code is checked against that interface. main and the
// closures translate, the program accepted (conditional). Before, the stub
// was left out and main with it ("a library function handed a closure").
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec i ) xs ( vec_new [i] )
    ( vec_push [i] xs 3 )
    ( vec_push [i] xs 4 )
    ( vec_each [i] xs \ i x → v { ( nurl_print_int x ) } )
    : i sum ( vec_fold [i i] xs 0 \ i acc i x → i { ^ + acc x } )
    ^ - sum 7
}
