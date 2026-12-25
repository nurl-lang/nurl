# A2: values owned or lent per call

A function that hands back a borrowed parameter on one path and a fresh value
on another answers **per call** whether its result is owned
([`docs/MEMORY.md`](../../docs/MEMORY.md) §7.6, *Call results*):

    @ pick String p b c → String { ^ ? c p ( mk ) }

nurlc's callee stores an ownership bit beside the result, and every consumer
goes by the bit: a fresh value is dropped or moved in, a lent one is copied
or left to its owner. A value that cannot be copied is refused where it
would have to be.

The calculus has no such bit. It says the same with an **owner cell** and a
**borrow**. `A2/DynCell.lean` types the encoding with A2's rules and applies
the main theorems to it:

- `pick_ok`: the per-call function meets its summary (`FnOK`);
- `main_safe`, `main_no_leak`: a caller of it never gets stuck, and the fresh
  value, if there was one, is freed.

No theorem says that nurlc's lowering behaves as the encoded program does.

## The encoding

The callee gets one more parameter, the cell: an `inout` option the caller
owns, `none` until the callee fills it. The result is a borrow:

    @ pick ( inout ?String ) cell  String p  b c → String {   // lends p, cell
        ? c { ^ p }                        // lent: the cell stays none
            { : String y ( mk )
              = cell @ ?String { T y }     // fresh: it moves into the cell
              ^ ( payload cell ) }         // and the result borrows it
    }

`lends` names both `p` and the cell.

| nurlc | the encoding |
|---|---|
| the result's ownership bit | "is the caller's cell `some`?" |
| the caller drops a fresh result at its scope's end | the cell drops its payload at its scope's end (`DropSlot`) |
| a lent result is the caller's argument's | the result borrows `p` (`lends`) |
| a fresh result read by the caller | the result borrows the cell's payload (`projE`) |
| a consumer moves a fresh result | `taker` on the cell; the borrow, which depends on the cell, ends |
| a consumer copies a lent result | a call of the type's clone |
| the result may lend the argument, so a change to it ends the result | the result depends on `p` *and* the cell, on every path |

On every path the result may lend its argument, so nurlc ends it when the
argument changes, whichever path the call took. The encoding's join does the
same.

## The mode `.dyn`

The syntax also has `Fn.resDyn` and a binding mode `.dyn`, for a result whose
slot's own flag says whether it owns its value. No typing rule reads
`Fn.resDyn`, and the memory invariant says no binding has the mode
(`MInv.noDyn`).
