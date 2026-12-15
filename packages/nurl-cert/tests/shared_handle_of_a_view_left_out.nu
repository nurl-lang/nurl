// A `Shared` handle whose payload holds a view (an own struct's raw text field, `.slice`) is no cell A3.5 admits (`Ty.ok`): the functions naming it are left out, a reason given, not refused (AGORA-1187).
$ `stdlib/core/rcbox.nu`

: Note { s text }

unsafe @ note_new s t → ( Shared Note ) { ^ ( shared_new [Note] @ Note { t } ) }

@ hold ( Shared Note ) h → i { ^ 1 }

@ main → i {
    : ( Shared Note ) h ( note_new `hi` )
    ^ - ( hold h ) 1
}
