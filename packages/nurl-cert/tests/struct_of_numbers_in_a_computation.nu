// (AGORA-1187) A struct of numbers in a computation nurlc evaluates for its
// checks (`eval scalar 1 v0`: the struct handed to a division's operands):
// a value that holds no memory, its numbers any numbers. Every function
// proved.

: Vec3 { f x f y f z }

@ v3_scale Vec3 a f s → Vec3 { ^ @ Vec3 { * . a x s * . a y s * . a z s } }

@ v3_dot Vec3 a Vec3 b → f { ^ + + * . a x . b x * . a y . b y * . a z . b z }

@ v3_norm Vec3 a → Vec3 { : f l ( v3_dot a a ) ^ ( v3_scale a / 1.0 l ) }

@ main → i {
    : Vec3 v @ Vec3 { 3.0 0.0 4.0 }
    : Vec3 n ( v3_norm v )
    ^ ? < ( v3_dot n n ) 1.0 0 1
}
