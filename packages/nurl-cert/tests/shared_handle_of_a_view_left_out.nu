// A `Shared` handle whose payload a cell may not hold is left out with its reason, never refused (AGORA-1187): one holding a view (an own struct's raw text field, `.slice`, no `Ty.ok`), one of raw text itself (whose lowering could not tell a view from owned text), and one met inside its own payload.
$ `stdlib/core/rcbox.nu`

: Note { s text }

: Node { i v ( Shared Node ) next }

unsafe @ note_new s t → ( Shared Note ) { ^ ( shared_new [Note] @ Note { t } ) }

unsafe @ raw_new s t → ( Shared s ) { ^ ( shared_new [s] t ) }

@ hold ( Shared Note ) h → i { ^ 1 }

@ hold_raw ( Shared s ) h → i { ^ 1 }

@ hold_node ( Shared Node ) h → i { ^ 1 }

@ main → i {
    : ( Shared Note ) h ( note_new `hi` )
    : ( Shared s ) r ( raw_new `ho` )
    // (made, never run: `hold_node` is one a run could enter)
    : ( @ i ( Shared Node ) ) f \ ( Shared Node ) n → i { ^ ( hold_node n ) }
    ^ - + ( hold h ) ( hold_raw r ) 2
}
