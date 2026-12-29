// What stands as a type's argument is a type, and there are as many as the type
// has. Each was a module LLVM refuses.
: Wrap [A] { A v }

@ of_a_number ( Wrap 3 ) w → i { ^ 0 }

@ of_nothing ( Wrap ) w → i { ^ 0 }

@ of_an_arrow ( Wrap → ) w → i { ^ 0 }

@ of_a_text ( Wrap `a\r\nb` ) w → i { ^ 0 }

@ main → i { ^ 0 }
