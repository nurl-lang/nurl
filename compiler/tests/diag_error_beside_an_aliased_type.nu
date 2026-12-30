// diag_error_beside_an_aliased_type.nu — a function whose header names a type
// of an import's alias is told of its own error, and not that `zq::Vec` is
// another language's `name: type`.
$ `stdlib/core/vec.nu` zq

@ of_an_alias ( zq::Vec i ) v → i { ^ nosuch }

@ behind_another i k ( zq::Vec i ) v → i { ^ `text` }

@ still_told a

: i ( zq::Vec i ) v → i { ^ a }

@ main → i { ^ 0 }
