# A2: an owner's old value handed to the binding that reads it

nurlc may hand an owner's old value over to a binding that reads it. The
calculus has no rule for that. It has an encoding in its own rules: an
**owner cell** and a **borrow**, as in [`DYN_DESIGN.md`](DYN_DESIGN.md), and
a **take** of the old value into the cell ([`TAKE_DESIGN.md`](TAKE_DESIGN.md)).

`A2/HandOver.lean` types the encoding of two programs and applies the main
theorems to them:

- `main_safe`, `main_no_leak`: the straight-line program below;
- `mainJ_safe c`, `mainJ_no_leak c`: the same with the hand-over decided at
  run time, for every value `c` of the condition.

The theorems are about these two programs. There is no translation of a
program's hand-overs into the encoding, and no theorem that nurlc's lowering
(its drop flags and buffer test) behaves as the encoded program does.

## What nurlc does

    : ~ String other ( mk )
    : ~ String o ( mk )
    = o other          // o's own value is freed; o reads other's value
    = other ( mk )     // other's old value goes to o, which owns it now
    ( read o )

At `= o other` nurlc releases `o`'s old value by its drop flag, sets the flag
down, and records `o` among `other`'s borrowers (`mem_udrop_link_alias`).

At `= other …`, `mem_udrop_hand_over` asks each live borrower, at run time,
whether its buffer is the old value's and `other` owns it. Where both hold,
the borrower's flag goes up and `other`'s goes down: the borrower owns the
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

## What stays out

- **A field's reader** when the field is replaced: `RhsT.take` takes a whole
  binding.
- **`= o ( f … o … )`**, where a call may give the owner its own value back:
  an identity test on the owner itself, not a hand-over to a borrower.
- **A `Vec` whose elements hold views, options and results**: `RhsT.take` is
  of a `Vec` whose elements hold no view.
- **Several readers.** The first takes the old value and the rest borrow from
  it. In the encoding that is one more borrow of the cell's payload; no
  witness types it.
