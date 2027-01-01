// uncopyable_in_param_held_twice_through_a_call_in_a_literal_refused: a parameter of a type with a destructor and no copy goes into a literal by its name and once more through a call, in a function that takes it over on another path
// Two fields held the one value, and its destructor ran for each (AGORA-2263)
// map: §7.6 | A2 | rejected | - | AGORA-2263: a value that holds one owner in two places is not handed over by a function that takes the owner over
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: B { H f }

: D { B b H g }

@ mk i n → H { ^ @ H { n } }

@ id [A] A x → A { ^ x }

@ f H a i k → D {
    ? > k 2 { ^ @ D { @ B { ( mk 9 ) } a } } {}
    ^ @ D { @ B { a } ( id [H] a ) }
}

@ use sink D x → i { ^ + . . . x b f n . . x g n }

@ main → i { ( nurl_println_int ( use ( f ( mk 5 ) 1 ) ) ) ^ 0 }
