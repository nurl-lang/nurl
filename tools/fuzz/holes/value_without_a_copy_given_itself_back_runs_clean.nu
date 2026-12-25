// value_without_a_copy_given_itself_back_runs_clean: `= c ( id c )`, `= c ( idmk c k )`, the same through a bound name, a block and a loop, and through an `inout` parameter of an enum; c a struct that holds a value with a destructor and no clone, an enum of one, a struct over a Vec of them
// Closed (AGORA-1487): such a value is told by its first owned buffer, which nothing else can hold; the binding keeps it on the runs it comes back, and releases it on the others.
// main b9286bdd8: AddressSanitizer: heap-use-after-free; with an enum LeakSanitizer.
// map: §7.6 | A2 | runs-clean | - | AGORA-1487: a value with no copy given back to itself
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_open 0

: H { String s }

% Drop H { @ drop sink H h → v { = g_open - g_open 1 } }

: N { i fd }

% Drop N { @ drop sink N n → v { = g_open - g_open . n fd } }

@ txt → String { ^ ( string_from `a string on the heap` ) }

@ mkh → H { = g_open + g_open 1 ^ @ H { ( txt ) } }

@ mkn → N { = g_open + g_open 7 ^ @ N { 7 } }

@ one → ( Vec H ) { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mkh ) ) ^ v }

: A { i n H h }

@ mk_a → A { ^ @ A { 1 ( mkh ) } }

@ len_a A x → i { ^ ( string_len . . x h s ) }

@ id_a A x → A { ^ x }

@ idmk_a A x i k → A { ? > k 0 { ^ x } {} ^ ( mk_a ) }

@ go_a i k → i {
    : ~ A c ( mk_a )
    = c ( id_a c )
    = c ( idmk_a c k )
    : A q ( id_a c )
    = c q
    = c { : i z 1 ( id_a c ) }
    : ~ i j 0
    ~ < j 3 { = c ( idmk_a c - j 1 ) = j + j 1 }
    : ( @ v ) f \ → v { = c ( idmk_a c k ) }
    ( f )
    ^ ( len_a c )
}

: B { N h String s }

@ mk_b → B { ^ @ B { ( mkn ) ( txt ) } }

@ len_b B x → i { ^ + . . x h fd ( string_len . x s ) }

@ id_b B x → B { ^ x }

@ idmk_b B x i k → B { ? > k 0 { ^ x } {} ^ ( mk_b ) }

@ go_b i k → i {
    : ~ B c ( mk_b )
    = c ( id_b c )
    = c ( idmk_b c k )
    : B q ( id_b c )
    = c q
    = c { : i z 1 ( id_b c ) }
    : ~ i j 0
    ~ < j 3 { = c ( idmk_b c - j 1 ) = j + j 1 }
    : ( @ v ) f \ → v { = c ( idmk_b c k ) }
    ( f )
    ^ ( len_b c )
}

: | D { Leaf i Node H }

@ mk_d → D { ^ @ D { Node ( mkh ) } }

@ len_d D x → i { ^ ?? x { Leaf n → n Node t → ( string_len . t s ) } }

@ id_d D x → D { ^ x }

@ idmk_d D x i k → D { ? > k 0 { ^ x } {} ^ ( mk_d ) }

@ go_d i k → i {
    : ~ D c ( mk_d )
    = c ( id_d c )
    = c ( idmk_d c k )
    : D q ( id_d c )
    = c q
    = c { : i z 1 ( id_d c ) }
    : ~ i j 0
    ~ < j 3 { = c ( idmk_d c - j 1 ) = j + j 1 }
    : ( @ v ) f \ → v { = c ( idmk_d c k ) }
    ( f )
    ^ ( len_d c )
}

: E { ( Vec H ) v }

@ mk_e → E { ^ @ E { ( one ) } }

@ len_e E x → i { ^ ( vec_len [H] . x v ) }

@ id_e E x → E { ^ x }

@ idmk_e E x i k → E { ? > k 0 { ^ x } {} ^ ( mk_e ) }

@ go_e i k → i {
    : ~ E c ( mk_e )
    = c ( id_e c )
    = c ( idmk_e c k )
    : E q ( id_e c )
    = c q
    = c { : i z 1 ( id_e c ) }
    : ~ i j 0
    ~ < j 3 { = c ( idmk_e c - j 1 ) = j + j 1 }
    : ( @ v ) f \ → v { = c ( idmk_e c k ) }
    ( f )
    ^ ( len_e c )
}

@ again_d inout D c i k → v {
    = c ( id_d c )
    = c ( idmk_d c k )
    = c ( id_d ( id_d c ) )
    : D q ( id_d c )
    = c q
}

@ inout_d i k → i { : ~ D c ( mk_d ) ( again_d c k ) ^ ( len_d c ) }

@ want i got i is s what → v {
    ? != got is { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) } {}
}

@ main → i {
    : ~ i k 0
    ~ < k 2 {
        ( nurl_println_int ( go_a k ) )
        ( nurl_println_int ( go_b k ) )
        ( nurl_println_int ( go_d k ) )
        ( nurl_println_int ( go_e k ) )
        ( nurl_println_int ( inout_d k ) )
        = k + k 1
    }
    ( want g_open 0 `values left open` )
    ^ 0
}
