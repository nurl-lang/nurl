// What a stream sends of a reply as it grows (src/api.nu: _api_take,
// _api_ready_cap). `check CASES SEED`: read as it grew (one CutScan for all of
// it), a reply is cut where it is cut read anew after every token — over
// random tokens made of the dialects' tags, stop sequences, white space, calls
// and characters in two halves. `flow KIND N`: a reply of N tokens, for
// tests/reply_cut_test.sh to count.

$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/rng.nu`
$ `src/chat.nu`
$ `src/api.nu`

@ said String f Ready r → String {
    : String o ( string_new )
    ? > . r rupto . r rfrom { ( string_push_str o `R` ) ( string_push_int o . r rfrom ) ( string_push_str o `-` ) ( string_push_int o . r rupto ) } {}
    ? > . r cupto . r cfrom { ( string_push_str o ` C` ) ( string_push_int o . r cfrom ) ( string_push_str o `-` ) ( string_push_int o . r cupto ) } {}
    ^ o
}

@ pick Rng rng ( Vec String ) v → String { ^ ( string_clone ( vec_at [String] v ( rng_below rng ( vec_len [String] v ) ) ) ) }

@ words i style → ( Vec String ) {
    : ( Vec String ) v ( vec_new [String] )
    : ( Vec String ) tags ( vec_new [String] )
    ( vec_push [String] tags ( string_from ( chat_think_open style ) ) )
    ( vec_push [String] tags ( string_from ( chat_think_close style ) ) )
    ( vec_push [String] tags ( string_from ( chat_call_open style ) ) )
    ( vec_push [String] tags ( string_from `STOP` ) )
    ( vec_push [String] tags ( string_from `\n\nEND` ) )
    ~ t tags {
        ( vec_push [String] v ( string_clone t ) )
        ( vec_push [String] v ( string_clone t ) )
        : ~ i k 1
        ~ < k ( string_len t ) {
            ( vec_push [String] v ( string_substr t 0 k ) )
            ( vec_push [String] v ( string_substr t k - ( string_len t ) k ) )
            = k + k 1
        }
    }
    : ~ i j 0
    ~ < j 14 {
        ( vec_push [String] v ( string_from ` ` ) )
        ( vec_push [String] v ( string_from `\n\n` ) )
        ( vec_push [String] v ( string_from `word` ) )
        ( vec_push [String] v ( string_from ` an answer` ) )
        = j + j 1
    }
    : ( Vec u ) e ( bytes_from_str `é€😀` )
    ( vec_push [String] v ( bytes_to_str ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] e ) 0 1 ) ) ) )
    ( vec_push [String] v ( bytes_to_str ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] e ) 1 3 ) ) ) )
    ( vec_push [String] v ( bytes_to_str ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] e ) 4 1 ) ) ) )
    ( vec_push [String] v ( bytes_to_str ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] e ) 5 2 ) ) ) )
    ( vec_push [String] v ( bytes_to_str ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] e ) 7 2 ) ) ) )
    ^ v
}

// A reply of random tokens; T when both ways cut it the same.
@ same Rng rng i style ( Vec String ) ws → b {
    : b split != 0 ( rng_below rng 8 )
    : b open == 0 ( rng_below rng 3 )
    : b cap == 0 ( rng_below rng 2 )
    : ( Vec String ) stops ( vec_new [String] )
    ? == 0 ( rng_below rng 2 ) { ( vec_push [String] stops ( string_from `STOP` ) ) } {}
    ? == 0 ( rng_below rng 3 ) { ( vec_push [String] stops ( string_from `\n\nEND` ) ) } {}
    ? == 0 ( rng_below rng 9 ) { ( vec_push [String] stops ( string_new ) ) } {}
    ? == 0 ( rng_below rng 9 ) { ( vec_push [String] stops ( string_from `>` ) ) } {}
    : ~ String grown ? == 0 ( rng_below rng 5 ) ( pick rng ws ) ( string_new )
    : ~ String anew ( string_clone grown )
    : ~ i r1 -1
    : ~ i c1 -1
    : ~ i r2 -1
    : ~ i c2 -1
    : ~ CutScan sc ( _cut_scan_new )
    : ~ b ended F
    : ~ b last F
    : i n + 1 ( rng_below rng 24 )
    : ~ i k 0
    ~ ! last {
        = last | ended == k n
        ? last {} {
            : String w ? & == k 0 == 0 ( rng_below rng 2 ) ( string_from ( chat_think_open style ) ) ( pick rng ws )
            : ~ CutScan f1 ( _cut_scan_new )
            : b e1 ( _api_take grown ( string_data w ) split open style stops sc )
            = ended ( _api_take anew ( string_data w ) split open style stops f1 )
            ? | != e1 ended ! ( string_eq grown anew ) { ^ F } {}
        }
        : ~ CutScan f2 ( _cut_scan_new )
        : String a ( said grown ( _api_ready_cap grown split open style stops | ended last cap r1 c1 sc ) )
        : String b2 ( said anew ( _api_ready_cap anew split open style stops | ended last cap r2 c2 f2 ) )
        ? | | ! ( string_eq a b2 ) != r1 r2 != c1 c2 { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ check i cases i seed → i {
    : Rng rng ( rng_seed seed )
    : [ i styles [ i | CHAT_CHATML CHAT_GEMMA4 CHAT_MISTRAL CHAT_MUSE ]
    : ~ i bad 0
    ~ style styles {
        : ( Vec String ) ws ( words style )
        : ~ i c 0
        ~ < c / cases 4 {
            ? ( same rng style ws ) {} { = bad + bad 1 }
            = c + c 1
        }
    }
    ( nurl_print `different: ` )
    ( nurl_println_int bad )
    ^ ? == bad 0 0 1
}

// n tokens of an answer, of reasoning, of white space, or of an answer behind
// a call: the bytes sent.
@ flow s kind i n → i {
    : ( Vec String ) stops ( vec_new [String] )
    ( vec_push [String] stops ( string_from `STOP` ) )
    : b blank != 0 ( nurl_str_eq kind `blank` )
    : b call != 0 ( nurl_str_eq kind `call` )
    : b think != 0 ( nurl_str_eq kind `reasoning` )
    : ~ String full ( string_new )
    : ~ CutScan sc ( _cut_scan_new )
    : ~ i rsent -1
    : ~ i csent -1
    : ~ i out 0
    : ~ i k 0
    ~ < k n {
        : s w ? & blank > k 3 `\n` ? & call == k 3 `<tool_call>` ` word`
        ? ( _api_take full w T think CHAT_CHATML stops sc ) { ^ -1 } {}
        : Ready r ( _api_ready_cap full T think CHAT_CHATML stops F T rsent csent sc )
        = out + out + - . r cupto . r cfrom - . r rupto . r rfrom
        = k + k 1
    }
    ^ out
}

@ main → i {
    ? ( nurl_str_eq ( nurl_argv 1 ) `flow` ) {
        ( nurl_println_int ( flow ( nurl_argv 2 ) ( nurl_str_to_int ( nurl_argv 3 ) ) ) )
        ^ 0
    } {}
    ^ ( check ( nurl_str_to_int ( nurl_argv 2 ) ) ( nurl_str_to_int ( nurl_argv 3 ) ) )
}
