# A2: an owner's old value handed to the binding that reads it

nurlc may hand an owner's old value over to a binding that reads it. The
calculus has no rule for that. It has an encoding in its own rules: an
**owner cell** and a **borrow**, as in [`DYN_DESIGN.md`](DYN_DESIGN.md), and
a **take** of the old value into the cell ([`TAKE_DESIGN.md`](TAKE_DESIGN.md)).

`A2/HandOverAny.lean` types the hand-over itself, in any program, for a value
of any type that owns something and holds no view, read by any number of names
`bs`, the first of which has the cell `c`:

- `hands_typed`: `hands x c bs a` moves `x`'s value into `c` and points each of
  `bs` at it. It is typed in every context that satisfies `HandOK`: `x` is a
  live owner, `c` an owned option of that type, each of `bs` a borrow of it, and
  no borrowed parameter and no destructor binding views them;
- `handOverGive_typed`: … and `x` is given the value of `n`, an owner: `= x n`;
- `fieldOver_typed`: the same of a struct's first field, `= . o f n`: `o` is
  taken apart (`unpair`), the field's binding hands its value over, and `o` is
  put together with the new value.

What the context says then: the owner, or the struct, owns its new value
(`give_owner`, `field_owner`); each reader is live and reads the cell, so the
new value ended none of them (`give_reader`, `field_reader`); a binding that
depends on none of them is as it was (`give_other`, `field_other`). `two_readers`
and `field_read_on` meet the premises in a concrete context each.

So `A2.memory_safe` and `A2.no_leak_end` hold of every program the rules type
with such hand-overs in it, wherever they stand.

`A2/HandOver.lean` types the encoding of two whole programs and applies the
main theorems to them:

- `main_safe`, `main_no_leak`: the straight-line program below;
- `mainJ_safe c`, `mainJ_no_leak c`: the same with the hand-over decided at
  run time, for every value `c` of the condition.

There is no translation of a program's hand-overs into the encoding, and no
theorem that nurlc's lowering (its drop flags and buffer test) behaves as the
encoded program does.

## What nurlc does

    : ~ String other ( mk )
    : ~ String o ( mk )
    = o other          // o's own value is freed; o reads other's value
    = other ( mk )     // other's old value goes to o, which owns it now
    ( read o )

At `= o other` nurlc releases `o`'s old value by its drop flag, sets the flag
down, and records `o` among `other`'s borrowers (`mem_udrop_link_alias`).

At `= other …`, `mem_udrop_hand_over` asks each live borrower, at run time,
whether its buffer is the old value's and `other` owns it. (A borrower that is
not read again is not asked, `eng_held_answer`: its address may be a later
value's.) Where both hold, the borrower's flag goes up and `other`'s goes down: the borrower owns the
old value and drops it at its own end. Elsewhere the old value is freed as
usual. The ownership engine says the same statically (`eng_handover`): the
first reader becomes the owner, later readers borrow from it.

## The encoding

| nurlc | the encoding |
|---|---|
| `o`'s drop flag | "is `o`'s cell `some`?" (`oc : ?String`, an owner) |
| what `o` reads | the borrow `ob`, through which every read of `o` goes |
| `= o other` | `= oc none` (the cell drops what it held), `= ob ( borrow other )` |
| `= other …` where `o` holds the old buffer | `: q ( take other )  = oc ( some q )  = ob ( payload oc )`, then `= other …` |
| … where it does not | `= ob ( payload oc )`, then `= other …` |
| the buffer test at run time | a flag `a`, set where `o` is given `other` |
| `o` dropped at its end | the cell drops its payload (`DropSlot`) |

`take` moves the `Vec` out of an owner, leaves a fresh empty one, and ends
every borrow of the owner, `ob` among them. `ob` is then pointed at the
cell's payload. The `=` that follows drops only the empty `Vec`, so the old
value is freed once, by the cell.

With the decision at run time (`mainJ`), `ob` may read `other` or the cell
after the join, and its entry depends on both. The second `ite`, on `a`, ends
with `ob` reading the cell on both paths, so a later `= other …` ends nothing
that `o` reads.

The table's hand-over takes the value out and leaves an empty one, so it may
stand before the new value is made. Where the new value is made first, as nurlc
does it, the value is moved out (`HandOverAny`): `assign` gives a dead owner a
value again.

## What stays out

- **`= o ( f … o … )`**, where a call may give the owner its own value back:
  an identity test on the owner itself, not a hand-over to a borrower.
- **A value that holds views**: what it holds would have to be followed into the
  cell.
- **A field other than a struct's first**: the calculus has pairs, and a later
  field is the first of a nested one, taken apart in turn. No theorem composes
  the steps.
- **A value whose type has a destructor**: it is bound by `letd`, whose binding
  the calculus gives no new value.
