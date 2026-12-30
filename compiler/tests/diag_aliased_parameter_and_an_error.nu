// diag_aliased_parameter_and_an_error.nu — the `::` behind an import's alias is no
// `name: type` of another language: an error in the body of a function whose
// header has one is told as itself, not as a header to be rewritten (AGORA-2116).
$ `stdlib/core/vec.nu` V

@ element * u p ( V::Vec s ) v → v { ( V::vec_push [s] v p ) }

@ main → i { ^ 0 }
