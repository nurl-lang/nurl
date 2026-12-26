### Changed

- **BREAKING: a private constant is private in a constant's value and in a `??` pattern too.** `: i A + HID 1`, `: i A HID` and `?? n { HID → … }` read the constant `HID` of another file that marks its public names with `pub`, though a function's body could not. All three are the same error now. Migration: mark the constant `pub` where it is declared.
