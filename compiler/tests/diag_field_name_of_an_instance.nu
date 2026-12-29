// diag_field_name_of_an_instance.nu — a field whose name is the template's
// parameter: shown as the program writes the argument (AGORA-2054).
: Pair2 [A B] { A a B b }

: Two [A B] { A first second B }

@ main → i {
    : ( Two i ( Pair2 i i ) ) t @ ( Two i ( Pair2 i i ) ) { 1 2 }
    ^ 0
}
