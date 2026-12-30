// An error in the body of a function whose header names a type by its import's alias:
// the `::` of the path is no `name: type` of another language, so the message is the
// body's own. (`@ f a: i, b: i` still gets it: diag_parameters_with_commas.)
$ `stdlib/core/vec.nu` lib

@ element i q ( lib::Vec s ) v → v { ( lib::vec_push [s] v 1 ) }

@ main → i { ^ 0 }
