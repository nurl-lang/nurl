// nurl-cert: what a claim's status is read off, unit by unit (AGORA-1070).
//
// A claim is `proved` or `validated` by the axioms Lean lists for it
// (`#print axioms`). Lean breaks a list too long for 120 columns after
// every comma; the reader once took the message by its first line, so
// `[propext,` and three more lines read as `propext` alone, and a claim
// resting on anything at all read `proved`. The texts below are Lean
// 4.35's own (`lean --json`, the `data` field).
//
// Run by nurl-cert_test.sh; exit 0 when every case holds.

$ `../src/lean.nu`

@ __au_check b ok s what → i {
    ( nurl_print ? ok `  ok    ` `  FAIL  ` )
    ( nurl_print what )
    ( nurl_print `\n` )
    ^ ? ok 0 1
}

// One of Lean's messages of the combined file, as certify's log holds it.
@ __au_info s data → String { ^ ( cert_lean_msg_text `All.lean` 8 0 `information` data ) }

// The status of `name` from the log under `prof`: "none" when the log
// holds no report of it the reader takes.
@ __au_status String log s name s prof → String {
    ^ ?? ( cert_lean_axioms log name ) {
        T ax → ( string_from ( cert_status_of prof ( cert_axiom_list ax ) ) )
        F → ( string_from `none` )
    }
}

// How many axioms the log lists for `name` (-1: no report).
@ __au_count String log s name → i {
    ^ ?? ( cert_lean_axioms log name ) {
        T ax → ( vec_len [String] ( cert_axiom_list ax ) )
        F → - 0 1
    }
}

@ __au_is String log s name s prof s want → b {
    ^ ( nc_is ( __au_status log name prof ) want )
}

@ main → i {
    : ~ i bad 0

    // a list on one line
    : String one ( __au_info `'Cert.m_safe' depends on axioms: [propext, Classical.choice, Quot.sound]` )
    = bad + bad ( __au_check & ( __au_is one `Cert.m_safe` `kernel` `proved` ) == 3 ( __au_count one `Cert.m_safe` ) `the three standard axioms on one line: proved, three listed` )
    = bad + bad ( __au_check ( __au_is one `Cert.m_safe` `fast` `open` ) `fast, and the list names no compiled-code axiom: open, not validated` )
    = bad + bad ( __au_check ( __au_is one `Cert.m_leak` `kernel` `none` ) `a name the log does not report: no list` )

    // a list Lean broke over four lines, an axiom of the proof's own in it
    : String long ( __au_info `'Cert.m_safe' depends on axioms: [propext,\n Cert.an_assumption_whose_name_is_long_enough_that_lean_breaks_the_list_it_is_printed_in_over_several_lines,\n Classical.choice,\n Quot.sound]` )
    = bad + bad ( __au_check ( __au_is long `Cert.m_safe` `kernel` `open` ) `a list over several lines with another axiom in it: open, not proved` )
    = bad + bad ( __au_check == 4 ( __au_count long `Cert.m_safe` ) `a list over several lines: every axiom is listed, not the first line's` )
    = bad + bad ( __au_check ( __au_is long `Cert.m_safe` `fast` `open` ) `the same under fast: open` )

    // the fast profile's own list, as the combined file names the claim
    : String fast ( __au_info `'_private.All.0.Cert.m_safe' depends on axioms: [propext,\n Classical.choice,\n Quot.sound,\n Cert.verdict._native.native_decide.ax_1_1]` )
    = bad + bad ( __au_check & ( __au_is fast `Cert.m_safe` `fast` `validated` ) == 4 ( __au_count fast `Cert.m_safe` ) `fast: validated, the compiled-code axiom listed` )
    = bad + bad ( __au_check ( __au_is fast `Cert.m_safe` `kernel` `open` ) `a compiled-code axiom under kernel: open` )

    // no axioms at all
    : String none ( __au_info `'Cert.m_leak' does not depend on any axioms` )
    = bad + bad ( __au_check & ( __au_is none `Cert.m_leak` `kernel` `proved` ) == 0 ( __au_count none `Cert.m_leak` ) `no axioms: proved, none listed` )

    // reports the reader does not take
    : String cut ( __au_info `'Cert.m_safe' depends on axioms: [propext,` )
    = bad + bad ( __au_check ( __au_is cut `Cert.m_safe` `kernel` `none` ) `a list that is not closed: no list` )
    : String odd ( __au_info `'Cert.m_safe' depends on axioms: [propext, «a]», Quot.sound]` )
    = bad + bad ( __au_check ( __au_is odd `Cert.m_safe` `kernel` `none` ) `a bracket inside the list: no list` )
    : String more ( __au_info `'Cert.m_safe' does not depend on any axioms, as far as anyone knows` )
    = bad + bad ( __au_check ( __au_is more `Cert.m_safe` `kernel` `none` ) `a report in neither of Lean's forms: no list` )
    : String two ( __au_info `'Cert.m_safe' does not depend on any axioms` )
    ( string_push_str two ( string_data long ) )
    = bad + bad ( __au_check ( __au_is two `Cert.m_safe` `kernel` `none` ) `two reports of a name that differ: no list` )
    : String same ( __au_info `'Cert.m_safe' depends on axioms: [propext]` )
    ( string_push_str same ( string_data ( __au_info `'Cert.m_safe' depends on axioms: [propext]` ) ) )
    = bad + bad ( __au_check ( __au_is same `Cert.m_safe` `kernel` `proved` ) `two reports that agree: the list` )

    // an error keeps its lines, and its log is an error's
    : String err ( cert_lean_msg_text `All.lean` 3 0 `error` `unknown constant\n'Cert.m_safe' does not depend on any axioms` )
    = bad + bad ( __au_check ( cert_lean_has_error err ) `an error's text is an error in the log, whatever its lines say` )

    ^ ? == bad 0 0 1
}
