### Security

- **What a closure does when it runs is known however deep it is held, and in however many places** (AGORA-2254). A program in safe code could read freed memory: a closure that grows a `Vec` or replaces an `Rc`'s payload, wrapped by other closures (three times in a function that hands it back, eight times in one expression, or in a loop, as a chain of middleware is), was run while a view of the same value was still in use, and the compiler no longer knew of the change. The same for closures of one maker in more than eight places of a value: ten handlers in a struct. Refused now, as the same closure without a wrapper always was. Take the view after the run, or a copy that owns its data.
- **A `% Drop` value that a closure captured is seen wherever the closure is released** (AGORA-2254): in a struct's field, a `Vec`, an option or an `Rc`, and any number of closures or structs deep. And what such a value views is no longer forgotten once the closure has run. Its destructor could read what was released before it. Refused now: end the closure, or what holds it, first.

### Fixed

- **A closure that may be one of several releases each capture once** (AGORA-2254). One after the other, the drop of a capture they share was refused for what its own first release had changed.
- **A closure parameter that a function keeps in a field, an element or a payload of its result may outlive what it captured** (AGORA-2254). Whoever stores a closure copies in what it captured, and what the closures in it captured, all the way down; the compiler knew it of the outermost one only and refused `@ Device { base \ → i { ^ ( send ) } }` handed back, once what `send` had captured was gone.
