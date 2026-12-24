### Security

- **What a second name stands for goes with it, once** (AGORA-1488,
  AGORA-1580, AGORA-1460). Safe code could release a value twice, or read it
  after it was freed, where a value had two names and one of them was handed
  on:
  - `: String e ? c m ( mk )  ( eat e )` and then a use of `m`, and the same
    for `e` stored, pushed, put into a literal, taken by a closure or
    returned;
  - `= z k`, `k` a cursor over `y` and `z` a binding of an outer block, then a
    use of `y`; also through `{ k }`, an arm of a `?`, or a field store;
  - `: String e ? c ( pick x y ) ( mk )  = x ( mk )` and then a read of `e`;
  - `: ~ ( Vec T ) e ? c m ( mk )  = z e`, `z` of an outer block, then the end
    of the block of `m`;
  - a copy of a struct given a field of its own (`: ~ W c m  = . c a v`), read
    after `m` was given another value;
  - `: ~ T e ? c q ( mk )  ( eat e )`, `q` a `sink` parameter or a payload of
    one, and then a use of `q`;
  - `^ { e }` and `^ ? d e ( mk )`, `e` a binding of a join that borrows a
    parameter: the caller was told that it owns the value.

### Changed

- **An owner whose value went along with another name is moved** (AGORA-1488,
  AGORA-1580). After `: String e ? c m ( mk )  ( eat e )`, after
  `= z ? c m ( mk )` with `z` of an outer block, and after `= z k` with `k` a
  cursor over `m`, a use of `m` is refused until it is given another value; so
  is a use of `e` or `k`. Migration: read `m` before, or hand on a copy,
  `( eat ( mem_dup e ) )`. No program in this repository needed it.
- A binding of a join that borrows, on some runs, a value with no copy (a type
  with a `% Drop`) is not handed on: `: ~ H e ? c m ( mk )  ( eat e )`, or
  `: H e ? c ( id m ) ( mk )  ( eat e )`, or `: H e ? c . s a . s b  = . s a
  new  ( eat e )`. Migration: bind it with `:` where the arm names the owner,
  or let both arms make a value. Nor is `: H e ? c p ( mk )`, `p` a parameter
  the function only reads, stored or kept: declare `p` a `sink`.
