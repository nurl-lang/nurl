// map: §2.5 | A2 | rejected | - | AGORA-1073: an inner loop drains the outer loop's element, and a later loop reads the rows
// AGORA-1073 (closed): refused - the inner loop moves parts of `rows` out, so the outer loop takes `rows` over and it is moved after it (main c495f20: accepted, SEGV in rc_get)
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

@ eat sink ( Rc i ) r → v {}

@ main → i {
    : ( Vec ( Vec ( Rc i ) ) ) rows ( vec_new [( Vec ( Rc i ) )] )
    : ( Vec ( Rc i ) ) r ( vec_new [( Rc i )] )
    ( vec_push [( Rc i )] r ( rc_new [i] 5 ) )
    ( vec_push [( Vec ( Rc i ) )] rows r )
    ~ row rows { ~ x row { ( eat x ) } }
    : ~ i n 0
    ~ r2 rows { ~ y r2 { = n + n ( rc_get [i] y ) } }
    ^ n
}
