// local_of_a_block_on_an_arm_that_ends_in_a_field_given_to_a_call_runs_clean: an arm whose value is a call given a block that has a local of its own and ends in a field of a parameter
// Which binding the block's value comes from was not known where the arm ended, and its local was released by no one
// map: §7.6 | A2 | runs-clean | - | AGORA-2268: what an arm made ends with it where its value comes from outside
$ `stdlib/core/io.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

: B { H f }

@ mk i n → H { = g_made + g_made n ^ @ H { n } }

@ id [A] A x → A { ^ x }

@ field i c B a → H { ^ ? > c 1 . a f ( id [H] { : H z ( mk 2 ) . a f } ) }

@ name i c H a → H { ^ ? > c 1 a ( id [H] { : H z ( mk 2 ) a } ) }

@ call i c H a → H { ^ ? > c 1 a ( id [H] { : H z ( mk 2 ) ( id [H] a ) } ) }

@ main → i {
    : ~ i sum 0
    {
        : B l @ B { ( mk 1 ) }
        : H h ( mk 3 )
        : ~ i c 0
        ~ < c 3 {
            = sum + sum . ( field c l ) n
            = sum + sum . ( name c h ) n
            = sum + sum . ( call c h ) n
            = c + c 1
        }
    }
    ( nurl_println_int sum )
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
