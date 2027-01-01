// AGORA-2250: the text under the slice belongs to the temporary of the same
// statement, whose end is a release; what reads the slice after it is assumed.
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

@ read → i {
    : ( Slice u ) x ( slice_of_str ( string_data ( string_from `ab` ) ) )
    ^ ( slice_len [u] x )
}

@ main → i { ^ - ( read ) 2 }
