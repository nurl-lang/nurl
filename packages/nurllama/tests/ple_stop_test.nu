// nurllama/tests/ple_stop_test.nu — a prompt stopped in its layer-major
// pass leaves nothing for the next one (qwen4exp). The PLE rows of such a
// pass are read ahead by a thread; the next prompt, from position 0 on and
// short enough to go a chunk at a time, must read its own.
//
// Run by tests/qwen4_test.sh, which makes the model:
//   NURLLAMA_EXPERT_SLOTS=24 ple_stop_test <model.gguf>

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `src/model.nu`

// `n` token ids of the text's, `salt` making two runs of them different.
@ ids_of i n i salt → ( Vec i ) {
    : ~ ( Vec i ) v ( vec_with_cap [i] n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v + 100 % * + k salt 7919 5000 ) = k + k 1 }
    ^ v
}

@ logits_of Llm m ( Vec i ) ids → ( Vec f ) {
    ( llm_prefill m ids )
    ^ ( llm_logits m )
}

@ main → i {
    ?? ( llm_open ( string_data ( env_arg 1 ) ) 2048 ) {
        F e → {
            ( nurl_print `FAIL the model does not open: ` )
            ( nurl_println ( string_data e ) )
            ^ 1
        }
        T m → {
            : ( Vec i ) long ( ids_of 1100 3 )
            : ( Vec i ) short ( ids_of 300 77 )
            : ( Vec f ) want ( logits_of m short )
            // (stopped before its first layer: the rows are asked for, none
            // is taken)
            ( llm_abort_set T )
            ( llm_prefill m long )
            ( llm_abort_set F )
            : ( Vec f ) got ( logits_of m short )
            // (whole, for the caller to see that it goes layer-major)
            ( llm_prefill m long )
            : ~ i diff 0
            : ~ i k 0
            ~ < k ( vec_len [f] want ) {
                ? == ( vec_at [f] want k ) ( vec_at [f] got k ) {} { = diff + diff 1 }
                = k + k 1
            }
            ? & == diff 0 > k 0 { ( nurl_println `PASS` ) ^ 0 } {}
            ( nurl_print `FAIL ` )
            ( nurl_print_int diff )
            ( nurl_print ` logits of ` )
            ( nurl_print_int k )
            ( nurl_println ` differ after a stopped prompt` )
            ^ 1
        }
    }
}
