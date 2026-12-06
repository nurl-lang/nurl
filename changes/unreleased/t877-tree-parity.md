### Fixed

- **The ownership engine no longer refuses programs the default build accepts on the seven shapes below.** This is the tree-wide check for AGORA-877, which makes the engine decide alone (`nurlc --engine-answers --walk-raw-only`, mode B). Every first-party `.nu` file was compiled in both modes. Of the 148 files mode B refused, most are now accepted, among them all of `packages/onnx`'s `runtime.nu` family and `packages/nurllama`. All seven shapes are memory-safe, and the default build and its output are unchanged.
  - A view stored into a part of a value that no other thread can take out, beside a handle two threads share elsewhere in the value (`. c fs`, a Vec of slices next to a Vec of shared buffers). This is no longer treated as handing the view to another thread.
  - A number written into a field of a Vec's element, through a copy of the element. This is no longer read as a new value for the whole Vec field, which ended the caller's copy.
  - A binding that owns its value on some paths and borrows a parameter on others, named in a struct literal that is stored or pushed (`( vec_push … @ RT { b n } )`). The literal is given a copy where the binding borrowed, and the engine now knows it holds no borrow.
  - `( mv m . m xd )`, with `m` passed `inout` and a field of it beside, where `mv` changes nothing in or above `. m xd` (it writes only numbers into other fields). Also a field handed to a parameter the callee keeps, which is given a copy. A callee that may replace `. m xd`, or all of `m`, is refused that call, as before. docs/MEMORY.md §2.4 now says so.
  - `^ @ KK { @ K { p 0 } 1 }`: a literal nested in a returned one that names an `in` parameter with no copy, and holds no value of its own beside it, lends the parameter on, as the reference checker already said. One that holds a fresh value beside it is still refused.
  - A copy of an element handed to a safe function that writes it back into its slot on every way out (through `vec_put_back`), beside the Vec it came from. In mode B the engine also answers codegen as the default build does for such a parameter: written back, not taken over.
  - A closure's capture given, by `=`, a second name of a join over a local option holding a nested `None` and another that owns its value (`= cap e2`). Codegen gives the capture a value of its own; the engine now knows this for a type with no copy too.

### Performance

- **nurlc compiles 0.4% faster by default, and 1.9% faster with the engine deciding alone (mode B).** Measured in instructions compiling the compiler itself. A loop over a summary's set finds the field once rather than once a member. A raw function's list of pending borrow rows is read with a cursor; the copy-per-word walk was quadratic in it. Output is unchanged.
