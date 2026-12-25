// parked_value_whose_destructor_panics_leaves_no_node_runs_clean: the drain of a defer loop's list lost the node of the value whose destructor panicked.
// map: §7.2 | A2 | runs-clean | - | AGORA-1815
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: B { String t i n }

% Drop B { @ drop B b → v { ? == . b n 1 { ( panic `stop` ) } {} } }

@ f → v { : ~ i j 0 ~ < j 3 { : B b @ B { ( string_from `text of its own` ) j } ; {} = j + j 1 } }

@ main → i { ?? ( recover \ → v { ( f ) } ) { T _ → {} F e → {} } ^ 0 }
