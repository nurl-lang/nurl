### Added

- **`stdlib/std/front.nu`: a buffer one thread fills from the front while others read the finished part** (AGORA-1590). A pipeline's next stage can start on the first rows of a picture, or the first kilobytes of a block, while the rest is still being made; `Locked` and `RwLocked` give a value to one side at a time, and an `Arc` is frozen from the start.
  - `front_new` takes a `Vec` and splits it into lanes that advance together. The one `FrontWriter` writes through `front_rest` and moves the mark on with `front_publish`. Any number of `Front` handles wait for units with `front_wait` and read them through a `FrontView`.
  - No element is ever written while a reader can see it, and the compiler holds a program to that: a view the writer took ends at the next `front_publish`, and a `FrontView` is `% Frozen`.
  - `front_new_in` gives the buffer back to a `FrontPool` with the last handle, so a loop that makes buffers of one size allocates only the first few.
