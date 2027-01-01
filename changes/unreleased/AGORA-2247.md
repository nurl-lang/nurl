### Performance

- **Long functions compile in time closer to their length** (AGORA-2247). A function that may hand back one of 96 closures, given to itself three times: 16.9 → 0.05 s. Many `defer`s, handlers handed to one router, closures read out of a `Vec`, texts walked by index and numbers of nineteen digits cost the square or the cube of a function's length, and now much less: of the 3,758 functions of the corpus that can be repeated within themselves, 4 take more than a second over linear at 192 times their length. Everyday programs compile in 1 to 4 % less time. `tools/repeat_scaling.py` finds such cases.

### Fixed

- **A view held by a closure is not forgotten once the closure has run** (AGORA-2247). Of a capture that has a `% Drop` and no copy, what it views was taken from the closure at its first run, whether the body gives the capture away or only reads it. So what it views could be released first, and the drop read freed memory. Refused now: end the closure first, in a block that closes before, or give it a copy that owns its data.
- **A closure that may be one of several releases each capture once** (AGORA-2247): first capture of each, then the second, as a run does it. One after the other, the drop of a shared capture was refused for what its own first release had changed.
