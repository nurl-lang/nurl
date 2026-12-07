// nurllama/tests/st_supplies_test.nu — the split planner's question "does
// the safetensors source supply this GGUF tensor?" (__lm_st_supplies)
// answered as the load answers it (__lm_st_experts): a routed experts'
// stack is the source's when every expert's tensor is there, or, with no
// expert 0, the fused one. An expert 0 with a later expert missing is not:
// the load falls back to the GGUF's stack, and the planner must count it.
//
// Run by tests/st_supplies_test.sh, which writes the four files: every
// expert / expert 2 missing / fused only / none.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/ext/env.nu`
$ `src/model.nu`
$ `deps/gguf/src/gguf.nu`
$ `deps/safetensor/src/safetensor.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`

: ~ i g_fail 0

@ check s dir s file s tensor b want → v {
    : String path ( string_from dir )
    ( string_push_char path 47 )
    ( string_push_str path file )
    ?? ( stset_open ( string_data path ) ) {
        T ss → {
            : ( Locked LlmImpl ) lk ( __lm_blank )
            : ~ LlmImpl m ( locked_take [LlmImpl] lk )
            = . m n_expert 4
            : b got ( __lm_st_supplies m ss tensor )
            ( locked_restore [LlmImpl] lk m )
            ( nurl_print ? == got want `  ok    ` `  FAIL  ` )
            ( nurl_print file )
            ( nurl_print ` ` )
            ( nurl_print tensor )
            ( nurl_println ? got ` supplied` ` not supplied` )
            ? == got want {} { = g_fail + g_fail 1 }
        }
        F e → { ( nurl_print `  FAIL  open ` ) ( nurl_println ( string_data e ) ) = g_fail + g_fail 1 }
    }
}

@ main → i {
    : ?String dv ( env_get `ST_DIR` )
    : String dir ?? dv { T d → d F → { ( nurl_println `ST_DIR not set` ) ^ 2 } }
    : s d ( string_data dir )
    ( check d `all.safetensors` `blk.0.ffn_gate_exps.weight` T )
    ( check d `all.safetensors` `blk.0.ffn_down_exps.weight` T )
    ( check d `gap.safetensors` `blk.0.ffn_gate_exps.weight` F )
    ( check d `gap.safetensors` `blk.0.ffn_up_exps.weight` F )
    ( check d `fused.safetensors` `blk.0.ffn_gate_exps.weight` T )
    ( check d `fused.safetensors` `blk.0.ffn_up_exps.weight` T )
    ( check d `fused.safetensors` `blk.0.ffn_down_exps.weight` T )
    ( check d `none.safetensors` `blk.0.ffn_gate_exps.weight` F )
    ? == g_fail 0 { ( nurl_println `st_supplies: all cases hold` ) ^ 0 } {}
    ^ 1
}
