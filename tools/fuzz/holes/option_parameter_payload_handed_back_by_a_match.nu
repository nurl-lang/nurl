// option_parameter_payload_handed_back_by_a_match: a function handed back its option parameter's payload as the value
// of a `??` (`^ ?? o { T s → s F → ( mk ) }`): it took the payload over
// (kept the parameter), but its caller's option was not moved, and the
// caller read the payload it had freed.
// Closed: a parameter whose value a function moves on through a cursor over
// it — handed back, put in a literal, given to a `sink` — is an inferred
// `sink` (agora #146).
// v0.80.0: accepted; AddressSanitizer reported heap-use-after-free.
// Since AGORA-995 (D4c) the payload is lent back, per call, as `^ x` inside the arm is: the caller keeps its option. Releasing the result was refused as a borrow released; since AGORA-869 the result's lent bit copies it for the `sink` on the runs it lent (formal/rules/t457.md), so the release frees the copy, the option keeps its payload, and the program runs clean under ASan.
// map: §7.6 | A2 | runs-clean | h408 | an option parameter's payload handed back as a ?? value: the parameter was only kept, the caller read its option after freeing the result (UAF); a parameter whose value moves on is an inferred sink
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a string long enough to own a heap buffer here` ) }

@ f ? String o → String { ^ ?? o { T s → s F → ( mk ) } }

@ main → i {
    : ?String o @ ?String { T ( mk ) }
    : String s ( f o )
    ( string_free s )
    ?? o { T x → { ( nurl_println ( string_data x ) ) } F → {} }
    ^ 0
}
