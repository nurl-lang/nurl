// diag_soa_field_type.nu — a Soa keeps each field as a column of numbers of
// eight bytes: a record with any other field is refused where it is asked for.
$ `stdlib/core/string.nu`
$ `stdlib/std/soa.nu`

: Named { i id String name }

@ main → i {
    : ( Soa Named ) t ( soa_new [Named] )
    ^ ( soa_len [Named] t )
}
