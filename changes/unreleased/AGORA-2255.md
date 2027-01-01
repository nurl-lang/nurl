### Fixed

- **A panic that `recover` catches could lose a closure's environment** (AGORA-2255), in three places: where a closure captures what an earlier run of the enclosing one gave away (the check panics), where a closure is stored into a struct field, a slice or a container, or handed back by a closure, and the `_clone` of something it captures panics, and where one of several captures is copied in and a later copy panics. The block, and the copies made before, belonged to nobody; each is let go now. No change to a program's source.
