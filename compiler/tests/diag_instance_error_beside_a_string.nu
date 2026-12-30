// diag_instance_error_beside_a_string.nu — an error in an instance of a generic
// struct stands at the word of the template that is wrong, also on a line that
// begins inside a string and holds other declarations (AGORA-2184).
: s greeting `first
second` : Pair { i a i b } : Box [T] { ( Nowhere T ) v i k }

@ main → i {
    : ?( Box Pair ) b @ ?( Box Pair ) { F }
    ^ 0
}
