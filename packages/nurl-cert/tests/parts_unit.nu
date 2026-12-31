// nurl-cert: a bundle's verdict and Cert.elab stated in parts, whatever its
// size (AGORA-1632).
//
// certify cuts the checks of a program of 48 KB and more, which take Lean a
// minute. This writes Claims.lean and Elab.lean of a small bundle as they
// would be for parts of as many bytes as it is told, has Lean check them, and
// prints how many parts each has and what Lean proved:
//
//   parts_unit <lean> <formal> <bundle> <bytes>
//   verdict 3 parts, M.safe proved, M.leak proved; Cert.elab 2 parts, proved
//
// Of a program that the checker refuses it prints a second line, what the
// kernel was asked about to prove that (AGORA-2106), one of
//
//   refused, proved of functions 4 to 5
//   refused, proved of the whole program
//   not proved to be refused
//
// and before it the functions that Lean's compiled code finds refused
// (AGORA-2135): `finds 4`, `finds none`, or `finds nothing out`.
//
// The bundle is changed in place: give it a copy. Run by nurl-cert_test.sh.

$ `../src/lean.nu`
$ `../src/certify.nu`

@ __pu_read s bundle s name → String {
    ^ ?? ( nc_read ( string_data ( nc_join bundle name ) ) ) { T x → x F → ( string_new ) }
}

// The lines of `text` that start `w`.
@ __pu_count String text s w → i {
    : ( Vec String ) ls ( nc_lines ( string_data text ) )
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [String] ls ) {
        ? ( string_starts_with ( vec_at [String] ls k ) w ) { = n + n 1 } {}
        = k + k 1
    }
    ^ n
}

@ __pu_status String log s name → String {
    ^ ?? ( cert_lean_axioms log name ) {
        T ax → ( string_from ( cert_status_of `kernel` ( cert_axiom_list ax ) ) )
        F → ( string_from `none` )
    }
}

@ main → i {
    ? < ( nurl_argc ) 5 { ( nurl_println `usage: parts_unit <lean> <formal> <bundle> <bytes>` ) ^ 2 } {}
    : s lean ( nurl_argv 1 )
    : s formal ( nurl_argv 2 )
    : s bundle ( nurl_argv 3 )
    : i part ( nurl_str_to_int ( nurl_argv 4 ) )
    : String text ( __pu_read bundle `Program.lean` )
    : Reached rc ( reach_cut ( __pu_read bundle `Program.core` ) )
    : String core . rc core
    : ShapeRes sh ( cert_shape text )
    : b cond > ( vec_len [i] . sh assumed ) 0
    : String claims ( cert_claims_lean `kernel` . sh nv . sh threads cond . sh globs text part )
    : ( Vec String ) libs ( cert_lib_names ( cert_translate core T ! cond ) )
    : String elab ?? ( cert_elab_lean core . sh threads cond . sh globs ( cert_marked ( string_data text ) ) ( cert_rec_depth_set text ) libs text part ) {
        T e → e
        F → ( string_new )
    }
    ? ! & ( nc_write ( string_data ( nc_join bundle `Claims.lean` ) ) ( string_data claims ) ) ( nc_write ( string_data ( nc_join bundle `Elab.lean` ) ) ( string_data elab ) ) {
        ( nurl_println `cannot write the bundle` )
        ^ 1
    } {}
    : String work ( nc_join bundle `.build` )
    ( nc_mkdirs ( string_data work ) )
    : LeanRun r ( cert_lean_check lean formal bundle ( string_data work ) T )
    ( nurl_print `verdict ` )
    ( nurl_print_int ( __pu_count claims `theorem fns` ) )
    ( nurl_print ` parts, M.safe ` )
    ( nurl_print ( string_data ( __pu_status . r log `Cert.m_safe` ) ) )
    ( nurl_print `, M.leak ` )
    ( nurl_print ( string_data ( __pu_status . r log `Cert.m_leak` ) ) )
    ( nurl_print `; Cert.elab ` )
    : i np ( __pu_count elab `theorem pieces` )
    ( nurl_print_int ? == np 0 0 + np 1 )
    ( nurl_print ` parts, ` )
    ( nurl_println ( string_data ( __pu_status . r elab_log `Cert.elab` ) ) )
    ? ! ( string_eq ( __pu_status . r log `Cert.m_safe` ) ( string_from `proved` ) ) {
        : RefusedFns fs ( cert_lean_refused_fns lean formal bundle ( string_data work ) cond . r log )
        ( nurl_print `finds` )
        ? ! . fs known { ( nurl_print ` nothing out` ) } {
            ? == 0 ( vec_len [i] . fs at ) { ( nurl_print ` none` ) } {}
            : ~ i k 0
            ~ < k ( vec_len [i] . fs at ) {
                ( nurl_print ` ` )
                ( nurl_print_int + ( vec_at [i] . fs at k ) 1 )
                = k + k 1
            }
        }
        ( nurl_println `` )
        : Refutation rf ( cert_lean_refutes lean formal bundle ( string_data work ) . sh threads cond . sh globs . r log fs )
        ? ! . rf proved { ( nurl_println `not proved to be refused` ) } {
            ? == 0 . rf count { ( nurl_println `refused, proved of the whole program` ) } {
                ( nurl_print `refused, proved of functions ` )
                ( nurl_print_int + . rf from 1 )
                ( nurl_print ` to ` )
                ( nurl_println ( nurl_str_int + . rf from . rf count ) )
            }
        }
    } {}
    ^ 0
}
