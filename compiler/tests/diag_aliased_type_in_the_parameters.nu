// diag_aliased_type_in_the_parameters.nu — the `::` behind an import's alias is no
// `name: type` of another language's: an error in the body is told as it is,
// with no advice on the parameters (tools/mistakes/ has the real ones).
$ `stdlib/core/vec.nu` zq

@ takes s t → i { ^ 0 }

@ element * u p ( zq::Vec s ) v → v { ( zq::vec_push [s] v p ) }

@ held ( zq::Vec s ) v * u p → i { ^ ( takes p ) }

@ main → i { ^ 0 }
