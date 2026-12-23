$ `stdlib/core/string.nu`

: B { String f }

@ g b c b d → v {
    : B b @ B { ( string_from `a long string on the heap` ) }
    : String x ( string_from `x long string on the heap` )
    : String y ( string_from `y long string on the heap` )
    : String keep ? c ? d . b f x y
}

@ main → i { ( g T T ) ( g T F ) ( g F T ) ( g F F ) ^ 0 }
