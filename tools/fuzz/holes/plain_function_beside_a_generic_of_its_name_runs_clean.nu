// plain_function_beside_a_generic_of_its_name_runs_clean: a plain function and a generic of one name were read by each other's signature.
// Closed (AGORA-1612): one of the two has an identity of its own in every table and in the module (__fn_ident, g_fn_twins).
// main 5868ee52f: `( told [String] ( mk ) )` was taken for a call of the plain `told`, which takes nothing over, and `( told t )` for one of the generic, which does: the String each of them left to the other leaked.
// map: §2.1 | A2 | runs-clean | - | a call is checked and released by the summary of the function it calls
$ `stdlib/core/string.nu`

@ told s x → v { ( nurl_println x ) }

@ told [A] sink A x → v {}

@ mk → String { ^ ( string_from ( nurl_str_cat `a text that is ` `long enough for the heap` ) ) }

@ main → i {
    ( told [String] ( mk ) )
    ( told ( nurl_str_cat `made in ` `the call` ) )
    ^ 0
}
