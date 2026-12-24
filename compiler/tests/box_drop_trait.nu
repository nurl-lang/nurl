// box_drop_trait.nu — a `% Drop` over a Box[T].
//
// NURL's auto-drop machinery looks up `drop##<LLVM-type>` in the
// impl-name symbol table and emits a call at every scope exit where
// a binding of that LLVM type is owned. A type the standard library
// declares is released by the library, so a program that wants to see
// the release holds the Box in a struct of its own: `% Drop Held`
// registers `drop##%Held`, its `drop` runs first, and the library's
// release of the Box after it.
//
// Run under ASan (./build.sh --san) to catch a leak if the dispatch
// ever silently breaks; here we verify that the drop's side effect (print)
// fires, once.

$ `stdlib/core/box.nu`

: Held { ( Box i ) b }

% Drop Held {
    @ drop Held h → v {
        ( nurl_print `[drop ` )
        ( nurl_print ( nurl_str_int ( box_get [i] . h b ) ) )
        ( nurl_print `]\n` )
    }
}

@ make → Held { ^ @ Held { ( box_new [i] 42 ) } }

@ main → i {
    ( nurl_print `enter scope\n` )
    : Held a @ Held { ( box_new [i] 100 ) }
    ( nurl_print `value=` ) ( nurl_print ( nurl_str_int ( box_get [i] . a b ) ) )
    ( nurl_print `\n` )
    ( nurl_print `leaving main scope...\n` )
    ^ 0
}
