// (AGORA-2044) `res_map_err` puts what a closure hands back into a payload, where nothing
// owns it: right for a view, as here. selftest.sh has nurlc's code ask whose the text is and
// drop the answer, and the closure hand over a text of its own.
$ `stdlib/core/string.nu`
$ `stdlib/core/result.nu`

@ main → i {
    : !i s q @ !i s { F `ab` }
    : i a ?? ( res_map_err [i s s] q \ s x → s { ^ x } ) {
        T g → g
        F e → ( nurl_str_len e )
    }
    : !i s r @ !i s { F `cd` }
    : i b ?? ( res_map_err [i s s] r \ s x → s { ^ x } ) {
        T g → g
        F e → ( nurl_str_len e )
    }
    ^ - + a b 4
}
