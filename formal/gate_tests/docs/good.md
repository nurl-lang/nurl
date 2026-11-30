# A document the gate passes

`GPos.two` and `GPos.em` are theorems; `GPos` is a namespace and a module.
A name of a pattern (`GPos.tw*`, `GPos.e…`) or a path (`GPos/Clean.lean`,
`GPos.lean`) is none to resolve, and neither is `two` without its library.

```lean
theorem two : 1 + 1 = 2 := rfl

theorem em (p : Prop) :
    p ∨ ¬ p := Classical.em p
```

```text
theorem three : 1 + 2 = 3 := rfl
```
