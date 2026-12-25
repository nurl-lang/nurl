// returned_variant_took_over_a_parameter_with_no_copy_read_after: `: U e ( q a )` with `@ q K h → U { ^ @ U { One h } }`, then a read of `a`: the call said it had lent `a`, and leaked the variant's box. The result owns what it holds, so `a` went into it.
// map: §2.3, §7.6 | A2 | rejected | - | AGORA-1805
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

: Bk { K k i z }

: | U { One K Two K K Bx Bk None }

@ q K h → U { ^ @ U { One h } }

@ main → i {
    : K a ( mk 1 )
    : U e ( q a )
    ( nurl_println_int . a n )
    ^ 0
}
