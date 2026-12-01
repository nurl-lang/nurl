### Fixed

- **A field store into a struct copy is no longer lost without a word** (AGORA-850). AGORA-798 warned a store into a struct bound from a call's lend (`: App e ( vec_at [App] ps 0 )`). The same copy is made by other spellings, and a store into it was lost silently:

  ```
  : App e . w app                            = . e n 7   // lost: warned
  : App e { ( vec_at [App] ps 0 ) }          = . e n 7   // may be lost: warned
  : App e ? c ( vec_at [App] ps 0 ) @ App { … }  = . e n 7   // may be lost: warned
  ?? ( vec_get [App] ps 0 ) { T e → { = . e n 7 } F _ → {} }   // lost: warned
  ```

  The warning names the fix: store into the value where it lives (a field store through its owner, `vec_put` / `vec_set` for an element), or bind an owned copy with `mem_dup`. It is not given where the copy is read again after the store (put back, printed), or where `=` gave the binding a value of its own first. A copyable all-scalar struct read out of a field is a plain copy, and is not warned.

- **A value that owns memory stored into a field of an option's lent `??` payload is refused** instead of leaking (AGORA-850). `?? ( vec_get [App] ps 0 ) { T e → { = . e name ( string_from … ) … } … }` leaked the new String under LeakSanitizer, also when the copy was put back with `vec_put`. It is now refused as a program enum's payload has been since AGORA-883, with the fix named. A payload of an option a call hands over (its own result) or of a literal is the arm's own and is not affected.

### Changed

- **Breaking: storing an owning value into a field of a `??` payload of an option the arm is only lent is a compile error.** The store was lost and its value leaked. Change the value where it lives instead (`vec_put` / `vec_set` with a changed copy, or give the option a new value), or bind an owned copy with `mem_dup` and change that. No in-repo code needed a change.
