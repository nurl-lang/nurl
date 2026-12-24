// part_taken_out_of_an_owner_read_through_a_second_name: 'q' is a second name of 'm',
// and 'eat' releases the text 'm.a' that 'q' shows.
// map: §2.1 | A3 | rejected | - | a field a 'sink' took out of its owner is not read through another name of that owner, a call's lend or a join's binding (AGORA-1504)
$ `stdlib/core/string.nu`

: W { String a i n }

@ id W x → W { ^ x }

@ eat sink String x → v {}

@ show W x → v { ( nurl_println ( string_data . x a ) ) }

@ main → i {
    : ~ W m @ W { ( string_from `a text of its own, long enough` ) 1 }
    : W q ( id m )
    ( eat . m a )
    ( show q )
    ^ 0
}
