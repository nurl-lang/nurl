// diag_mem_field_unknown.nu — `mem_field` names a field the struct has.
$ `stdlib/std/soa.nu`

: Point { f x f y }

@ main → i { ^ ( mem_field [Point] z ) }
