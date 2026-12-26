// fixture: module; import_second_alias_signatures.nu

$ `compiler/tests/alias_rewrite_types_mod.nu` m

: i m_width 40

@ moved m::Point p → m::Point { ^ ( m::make_point + . p x 100 . p y ) }

@ second [A] A a m::Point p → i { ^ . p y }

@ sized i n i by = m_width → i { ^ + n by }

% Placed [T] {
    @ reach T d m::Point p → i
    @ home T d → i { : m::Point p ( m::make_point 20 30 ) ^ . p x }
}

: Dot { i at }

% Placed Dot { @ reach Dot d m::Point p → i { ^ + . d at . p x } }
