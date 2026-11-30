// `( mem_offset_of [S] f )` is the byte offset of a field S declares, by
// S's layout (AGORA-1066: how a handle reaches its payload). A field S
// does not list is an error that names the struct and the field.
: Pair { i a i b }

@ main → i {
    : i o ( mem_offset_of [Pair] c )
    ^ o
}
