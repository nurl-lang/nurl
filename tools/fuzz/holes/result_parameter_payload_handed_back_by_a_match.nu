// result_parameter_payload_handed_back_by_a_match: as h408, a result (`!String s`) parameter's `T` payload.
// Closed: as h408 (agora #146).
// v0.80.0: accepted; AddressSanitizer reported heap-use-after-free.
// Since AGORA-995 (D4c) the payload is lent back, per call, as `^ x` inside the arm is: the caller keeps its option. Releasing the result was refused as a borrow released; since AGORA-869 the result's lent bit copies it for the `sink` on the runs it lent (formal/rules/t457.md), so the release frees the copy, the option keeps its payload, and the program runs clean under ASan.
// map: §7.6 | A2 | runs-clean | h412 | as h408, a result parameter
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a string long enough to own a heap buffer here` ) }

: Q { String name String tag }

@ take_any [T] sink T x → v {}

@ f ! String s r → String { ^ ?? r { T v → v F e → ( mk ) } }

@ main → i {
    : !String s r @ !String s { T ( mk ) }
    : String x ( f r )
    ( string_free x )
    ?? r { T y → { ( nurl_println ( string_data y ) ) } F e → {} }
    ^ 0
}
