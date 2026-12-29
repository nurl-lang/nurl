// diag_soa_no_field.nu — a record of no field has no column that would say how
// many there are.
$ `stdlib/std/soa.nu`

: Unit {}

@ main → i { ^ ( soa_len [Unit] ( soa_new [Unit] ) ) }
