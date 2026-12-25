// The head of a slice literal, `[ ?Point |`, is no operator between two values.
: Point { i x i y }

@ main → i {
    : r [? Point | 7]
    ^ 0
}
