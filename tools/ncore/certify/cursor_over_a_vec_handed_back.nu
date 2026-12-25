// (AGORA-1758) A struct that holds a slice of the function's argument, handed
// back: of a Vec, of a Vec in a field, and of a slice. It views the
// argument's buffer, and is read while that lives.
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

: Cur { ( Slice i ) data i pos i len }

: Own { ( Vec i ) xs i n }

@ over ( Vec i ) xs → Cur {
    : i n ( vec_len [i] xs )
    ^ @ Cur { ( slice_from_vec [i] xs ) 0 n }
}

@ within Own o i p → Cur { ^ @ Cur { ( slice_from_vec [i] . o xs ) p . o n } }

@ at_ ( Slice i ) xs i p → Cur { ^ @ Cur { xs p ( slice_len [i] xs ) } }

@ left Cur c → i { ^ - . c len . c pos }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    ( vec_push [i] v 8 )
    : Cur a ( over v )
    : ( Slice i ) sl ( slice_from_vec [i] v )
    : Cur b ( at_ sl 1 )
    : ( Vec i ) w ( vec_new [i] )
    ( vec_push [i] w 9 )
    : Own o @ Own { w 1 }
    : Cur c ( within o 0 )
    ^ - + + ( left a ) ( left b ) + ( left c ) ( slice_len [i] . b data ) 6
}
