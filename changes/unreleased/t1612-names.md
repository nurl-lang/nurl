### Fixed

- **A call through a local closure asks nothing of a function that has its
  name** (AGORA-1612). A binding, a parameter or a payload that holds a closure
  hid a function of its name for the call itself, while the checks of the
  arguments, and what the call is taken to keep, change, take over or lend,
  were read from the function: a program's own `@ told s x → v` made a library
  that binds a closure as `told` refuse to compile, and a function that never
  returns, `@ stop i x → i { ( nurl_panic … ) }`, ended the code behind a call
  of a closure parameter `stop`. A private function `__f` was called in place
  of a closure parameter of that name.
- **A plain function and a generic one that share a name are two functions**
  (AGORA-1612). `@ size String x → i` beside `@ size [A] A x → i`, or beside a
  library's, was checked and compiled partly by the other's signature: right
  programs were refused, and an argument the other one takes over leaked.
- **A function named `vec_get_…` is not `vec_get`** (AGORA-1612). What
  `@ vec_get_name i k → String` hands back was taken for a lent element, and
  never released.
- **A parameter named as its function is the parameter** (AGORA-1549). It was
  read with the function's result type: `@ c u32 c → i32 { ^ ? > c 5 … }`
  compared signed, and a `??` over an option or a result parameter of that name
  was refused.
- **A generic function with a trait bound, or with more than three type
  parameters, is one wherever it is called** (AGORA-1662). `( twice c )` of
  `@ twice [C : Run] C c → i` without its type arguments compiled to a call of
  a function that does not exist, and is an error now that says how to write
  it; a call above the declaration was refused; and it may have a plain
  function of its name beside it, as other generics may.
- **`v` holds no value** (AGORA-1766). A binding, a parameter, a field, an
  option or a slice of type `v`, written out or made by a type argument
  (`( locked_apply [T v] … )`), is refused where it stands, with the call that
  made the instance; before, clang stopped on the module. A generic function
  that only hands on what a `v` call gives back compiles as before.
- **`mem_take` empties the field a value was taken out of, whatever its type**
  (AGORA-1391, `unsafe` only). An option or a result whose value has a
  destructor and no pointer, `?E` of `: E { i n }`, stayed in its struct and was
  destroyed again, and a closure's environment was released twice.
