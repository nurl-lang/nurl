// A closure literal is a value like any other: made and called by nobody, it
// has no effect, even with a try in its body.
: | ClosureErr { ClosureFailed }

@ step → !i ClosureErr { ^ @ !i ClosureErr { T 1 } }

@ main → i {
    \ → !i ClosureErr { : i x \ ( step ) ^ @ !i ClosureErr { T x } }
    ( nurl_print `closure discarded\n` )
    ^ 0
}
