// A struct with a v256 field that also holds itself by value has no finite
// size. The alignment walk (__ty_align_walk) asks for its fields while the
// struct's own field is being noted; it stops at a struct already being
// asked instead of recursing until the stack runs out (AGORA-1066,
// CodeRabbit on #2489), so the by-value cycle is reported.
: Bad { v256 x Bad y }

@ main → i {
    ^ 0
}
