### Fixed

- **The length of a slice is a number, also to a function that keeps it.** A
  slice's `len` handed to a function that stores its argument (a container's
  count, a String's length) was taken for a pointer into what the slice views,
  so the container was held to the text the slice was made of, and a program
  that let the text go first was refused.
