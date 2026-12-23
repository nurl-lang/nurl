// field_of_a_call_s_result_released_once: AGORA-1475: a field with no copy read straight out of a call's result (`. ( mk ) f`)
// It leaves the result, whose other fields are dropped there; every value made is dropped once, whatever takes the field. Prints each route's answer, how many values it made and how many are left.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_mk 0
: ~ i g_dr 0

: N { i n }

% Drop N { @ drop N h → v { = g_dr + g_dr 1 } }

@ mkn i n → N { = g_mk + g_mk 1 ^ @ N { n } }

: H { i n String t }

% Drop H { @ drop H h → v { = g_dr + g_dr ? > ( string_len . h t ) 0 1 100 } }

@ mkh i n → H { = g_mk + g_mk 1 ^ @ H { n ( string_from `some text on the heap` ) } }

@ say s what i r → v {
    ( nurl_print what ) ( nurl_print ` ` ) ( nurl_print ( nurl_str_int r ) ) ( nurl_print ` made ` ) ( nurl_print ( nurl_str_int g_mk ) )
    ( nurl_print ` left ` ) ( nurl_println_int - g_mk g_dr )
    = g_mk 0 = g_dr 0
}

// N
: Bnum { H a N f ? N b String s }

@ mknum → Bnum { ^ @ Bnum { ( mkh 5 ) ( mkn 1 ) @ ?N { T ( mkn 6 ) } ( string_from `last` ) } }

@ eatnum sink N h → i { ^ . h n }

@ rdnum N h → i { ^ . h n }

@ retnum → N { : N y . ( mknum ) f ^ y }

@ num_read → i { ^ ( rdnum . ( mknum ) f ) }

@ num_sink → i { ^ ( eatnum . ( mknum ) f ) }

@ num_bound → i { : N z . ( mknum ) f ^ ( eatnum z ) }

@ num_bound_mut → i { : ~ N z . ( mknum ) f ^ ( eatnum z ) }

@ num_only_bound → i { : N z . ( mknum ) f ^ 1 }

@ num_literal → i { : Bnum z @ Bnum { ( mkh 5 ) . ( mknum ) f @ ?N { F } ( string_from `x` ) } ^ . . z f n }

@ num_field → i { : ~ Bnum z ( mknum ) = . z f . ( mknum ) f ^ . . z f n }

@ num_loop → i { : ~ i r 0 : ~ i k 0 ~ < k 3 { : N z . ( mknum ) f = r + r ? == k 1 0 ( eatnum z ) = k + k 1 } ^ r }

@ num_pushed → i { : ( Vec N ) d ( vec_new [N] ) ( vec_push [N] d . ( mknum ) f ) ^ ( vec_len [N] d ) }

@ num_closure → i { : N z . ( mknum ) f : ( @ i ) g \ → i { ^ ( eatnum z ) } ^ ( g ) }

@ num_returned → i { : N z ( retnum ) ^ . z n }

// H
: Bstr { H a H f ? N b String s }

@ mkstr → Bstr { ^ @ Bstr { ( mkh 5 ) ( mkh 1 ) @ ?N { T ( mkn 6 ) } ( string_from `last` ) } }

@ eatstr sink H h → i { ^ . h n }

@ rdstr H h → i { ^ . h n }

@ retstr → H { : H y . ( mkstr ) f ^ y }

@ str_read → i { ^ ( rdstr . ( mkstr ) f ) }

@ str_sink → i { ^ ( eatstr . ( mkstr ) f ) }

@ str_bound → i { : H z . ( mkstr ) f ^ ( eatstr z ) }

@ str_bound_mut → i { : ~ H z . ( mkstr ) f ^ ( eatstr z ) }

@ str_only_bound → i { : H z . ( mkstr ) f ^ 1 }

@ str_literal → i { : Bstr z @ Bstr { ( mkh 5 ) . ( mkstr ) f @ ?N { F } ( string_from `x` ) } ^ . . z f n }

@ str_field → i { : ~ Bstr z ( mkstr ) = . z f . ( mkstr ) f ^ . . z f n }

@ str_loop → i { : ~ i r 0 : ~ i k 0 ~ < k 3 { : H z . ( mkstr ) f = r + r ? == k 1 0 ( eatstr z ) = k + k 1 } ^ r }

@ str_pushed → i { : ( Vec H ) d ( vec_new [H] ) ( vec_push [H] d . ( mkstr ) f ) ^ ( vec_len [H] d ) }

@ str_closure → i { : H z . ( mkstr ) f : ( @ i ) g \ → i { ^ ( eatstr z ) } ^ ( g ) }

@ str_returned → i { : H z ( retstr ) ^ . z n }

// ?N
: Bonum { H a ? N f ? N b String s }

@ mkonum → Bonum { ^ @ Bonum { ( mkh 5 ) @ ?N { T ( mkn 1 ) } @ ?N { T ( mkn 6 ) } ( string_from `last` ) } }

@ eatonum sink ? N h → i { ^ ?? h { T q → . q n F → 0 } }

@ rdonum ? N h → i { ^ ?? h { T q → . q n F → 0 } }

@ retonum → ?N { : ?N y . ( mkonum ) f ^ y }

@ onum_read → i { ^ ( rdonum . ( mkonum ) f ) }

@ onum_sink → i { ^ ( eatonum . ( mkonum ) f ) }

@ onum_bound → i { : ?N z . ( mkonum ) f ^ ( eatonum z ) }

@ onum_bound_mut → i { : ~ ? N z . ( mkonum ) f ^ ( eatonum z ) }

@ onum_only_bound → i { : ?N z . ( mkonum ) f ^ 1 }

@ onum_literal → i { : Bonum z @ Bonum { ( mkh 5 ) . ( mkonum ) f @ ?N { F } ( string_from `x` ) } ^ ?? . z f { T q → . q n F → 0 } }

@ onum_field → i { : ~ Bonum z ( mkonum ) = . z f . ( mkonum ) f ^ ?? . z f { T q → . q n F → 0 } }

@ onum_loop → i { : ~ i r 0 : ~ i k 0 ~ < k 3 { : ?N z . ( mkonum ) f = r + r ? == k 1 0 ( eatonum z ) = k + k 1 } ^ r }

@ onum_pushed → i { : ( Vec ? N ) d ( vec_new [? N] ) ( vec_push [? N] d . ( mkonum ) f ) ^ ( vec_len [? N] d ) }

@ onum_matched → i { ^ ?? . ( mkonum ) f { T q → . q n F → 0 } }

@ onum_returned → i { : ?N z ( retonum ) ^ ?? z { T q → . q n F → 0 } }

// ?H
: Bostr { H a ? H f ? N b String s }

@ mkostr → Bostr { ^ @ Bostr { ( mkh 5 ) @ ?H { T ( mkh 1 ) } @ ?N { T ( mkn 6 ) } ( string_from `last` ) } }

@ eatostr sink ? H h → i { ^ ?? h { T q → . q n F → 0 } }

@ rdostr ? H h → i { ^ ?? h { T q → . q n F → 0 } }

@ retostr → ?H { : ?H y . ( mkostr ) f ^ y }

@ ostr_read → i { ^ ( rdostr . ( mkostr ) f ) }

@ ostr_sink → i { ^ ( eatostr . ( mkostr ) f ) }

@ ostr_bound → i { : ?H z . ( mkostr ) f ^ ( eatostr z ) }

@ ostr_bound_mut → i { : ~ ? H z . ( mkostr ) f ^ ( eatostr z ) }

@ ostr_only_bound → i { : ?H z . ( mkostr ) f ^ 1 }

@ ostr_literal → i { : Bostr z @ Bostr { ( mkh 5 ) . ( mkostr ) f @ ?N { F } ( string_from `x` ) } ^ ?? . z f { T q → . q n F → 0 } }

@ ostr_field → i { : ~ Bostr z ( mkostr ) = . z f . ( mkostr ) f ^ ?? . z f { T q → . q n F → 0 } }

@ ostr_loop → i { : ~ i r 0 : ~ i k 0 ~ < k 3 { : ?H z . ( mkostr ) f = r + r ? == k 1 0 ( eatostr z ) = k + k 1 } ^ r }

@ ostr_pushed → i { : ( Vec ? H ) d ( vec_new [? H] ) ( vec_push [? H] d . ( mkostr ) f ) ^ ( vec_len [? H] d ) }

@ ostr_matched → i { ^ ?? . ( mkostr ) f { T q → . q n F → 0 } }

@ ostr_returned → i { : ?H z ( retostr ) ^ ?? z { T q → . q n F → 0 } }

// !H N
: Bres { H a ! H N f ? N b String s }

@ mkres → Bres { ^ @ Bres { ( mkh 5 ) @ !H N { T ( mkh 1 ) } @ ?N { T ( mkn 6 ) } ( string_from `last` ) } }

@ eatres sink ! H N h → i { ^ ?? h { T q → . q n F e → . e n } }

@ rdres ! H N h → i { ^ ?? h { T q → . q n F e → . e n } }

@ retres → !H N { : !H N y . ( mkres ) f ^ y }

@ res_read → i { ^ ( rdres . ( mkres ) f ) }

@ res_sink → i { ^ ( eatres . ( mkres ) f ) }

@ res_bound → i { : !H N z . ( mkres ) f ^ ( eatres z ) }

@ res_bound_mut → i { : ~ ! H N z . ( mkres ) f ^ ( eatres z ) }

@ res_only_bound → i { : !H N z . ( mkres ) f ^ 1 }

@ res_literal → i { : Bres z @ Bres { ( mkh 5 ) . ( mkres ) f @ ?N { F } ( string_from `x` ) } ^ ?? . z f { T q → . q n F e → . e n } }

@ res_field → i { : ~ Bres z ( mkres ) = . z f . ( mkres ) f ^ ?? . z f { T q → . q n F e → . e n } }

@ res_loop → i { : ~ i r 0 : ~ i k 0 ~ < k 3 { : !H N z . ( mkres ) f = r + r ? == k 1 0 ( eatres z ) = k + k 1 } ^ r }

@ res_matched → i { ^ ?? . ( mkres ) f { T q → . q n F e → . e n } }

@ res_returned → i { : !H N z ( retres ) ^ ?? z { T q → . q n F e → . e n } }

// !i N
: Berr { H a ! i N f ? N b String s }

@ mkerr → Berr { ^ @ Berr { ( mkh 5 ) @ !i N { F ( mkn 1 ) } @ ?N { T ( mkn 6 ) } ( string_from `last` ) } }

@ eaterr sink ! i N h → i { ^ ?? h { T q → q F e → . e n } }

@ rderr ! i N h → i { ^ ?? h { T q → q F e → . e n } }

@ reterr → !i N { : !i N y . ( mkerr ) f ^ y }

@ err_read → i { ^ ( rderr . ( mkerr ) f ) }

@ err_sink → i { ^ ( eaterr . ( mkerr ) f ) }

@ err_bound → i { : !i N z . ( mkerr ) f ^ ( eaterr z ) }

@ err_bound_mut → i { : ~ ! i N z . ( mkerr ) f ^ ( eaterr z ) }

@ err_only_bound → i { : !i N z . ( mkerr ) f ^ 1 }

@ err_literal → i { : Berr z @ Berr { ( mkh 5 ) . ( mkerr ) f @ ?N { F } ( string_from `x` ) } ^ ?? . z f { T q → q F e → . e n } }

@ err_field → i { : ~ Berr z ( mkerr ) = . z f . ( mkerr ) f ^ ?? . z f { T q → q F e → . e n } }

@ err_loop → i { : ~ i r 0 : ~ i k 0 ~ < k 3 { : !i N z . ( mkerr ) f = r + r ? == k 1 0 ( eaterr z ) = k + k 1 } ^ r }

@ err_matched → i { ^ ?? . ( mkerr ) f { T q → q F e → . e n } }

@ err_returned → i { : !i N z ( reterr ) ^ ?? z { T q → q F e → . e n } }

// A struct with a destructor of its own keeps the field: it is lent, and read
// to the end of the scope.
: D { H f i k }

% Drop D { @ drop D d → v { = g_dr + g_dr * 0 ( string_len . . d f t ) } }

@ mkd → D { ^ @ D { ( mkh 1 ) 1 } }

@ kept → i { : ~ i r 0 : ~ i k 0 ~ < k 3 { : H z . ( mkd ) f = r + r . z n = k + k 1 } : H y . ( mkd ) f ^ + r . y n }

@ main → i {
    ( say `N: read` ( num_read ) )
    ( say `N: sink` ( num_sink ) )
    ( say `N: bound` ( num_bound ) )
    ( say `N: bound_mut` ( num_bound_mut ) )
    ( say `N: only_bound` ( num_only_bound ) )
    ( say `N: literal` ( num_literal ) )
    ( say `N: field` ( num_field ) )
    ( say `N: loop` ( num_loop ) )
    ( say `N: pushed` ( num_pushed ) )
    ( say `N: closure` ( num_closure ) )
    ( say `N: returned` ( num_returned ) )
    ( say `H: read` ( str_read ) )
    ( say `H: sink` ( str_sink ) )
    ( say `H: bound` ( str_bound ) )
    ( say `H: bound_mut` ( str_bound_mut ) )
    ( say `H: only_bound` ( str_only_bound ) )
    ( say `H: literal` ( str_literal ) )
    ( say `H: field` ( str_field ) )
    ( say `H: loop` ( str_loop ) )
    ( say `H: pushed` ( str_pushed ) )
    ( say `H: closure` ( str_closure ) )
    ( say `H: returned` ( str_returned ) )
    ( say `?N: read` ( onum_read ) )
    ( say `?N: sink` ( onum_sink ) )
    ( say `?N: bound` ( onum_bound ) )
    ( say `?N: bound_mut` ( onum_bound_mut ) )
    ( say `?N: only_bound` ( onum_only_bound ) )
    ( say `?N: literal` ( onum_literal ) )
    ( say `?N: field` ( onum_field ) )
    ( say `?N: loop` ( onum_loop ) )
    ( say `?N: pushed` ( onum_pushed ) )
    ( say `?N: matched` ( onum_matched ) )
    ( say `?N: returned` ( onum_returned ) )
    ( say `?H: read` ( ostr_read ) )
    ( say `?H: sink` ( ostr_sink ) )
    ( say `?H: bound` ( ostr_bound ) )
    ( say `?H: bound_mut` ( ostr_bound_mut ) )
    ( say `?H: only_bound` ( ostr_only_bound ) )
    ( say `?H: literal` ( ostr_literal ) )
    ( say `?H: field` ( ostr_field ) )
    ( say `?H: loop` ( ostr_loop ) )
    ( say `?H: pushed` ( ostr_pushed ) )
    ( say `?H: matched` ( ostr_matched ) )
    ( say `?H: returned` ( ostr_returned ) )
    ( say `!H N: read` ( res_read ) )
    ( say `!H N: sink` ( res_sink ) )
    ( say `!H N: bound` ( res_bound ) )
    ( say `!H N: bound_mut` ( res_bound_mut ) )
    ( say `!H N: only_bound` ( res_only_bound ) )
    ( say `!H N: literal` ( res_literal ) )
    ( say `!H N: field` ( res_field ) )
    ( say `!H N: loop` ( res_loop ) )
    ( say `!H N: matched` ( res_matched ) )
    ( say `!H N: returned` ( res_returned ) )
    ( say `!i N: read` ( err_read ) )
    ( say `!i N: sink` ( err_sink ) )
    ( say `!i N: bound` ( err_bound ) )
    ( say `!i N: bound_mut` ( err_bound_mut ) )
    ( say `!i N: only_bound` ( err_only_bound ) )
    ( say `!i N: literal` ( err_literal ) )
    ( say `!i N: field` ( err_field ) )
    ( say `!i N: loop` ( err_loop ) )
    ( say `!i N: matched` ( err_matched ) )
    ( say `!i N: returned` ( err_returned ) )
    ( say `kept by its destructor` ( kept ) )
    ^ 0
}
