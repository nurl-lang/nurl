### Changed

- **`nurl-cert` certifies a program that hands one part of a value to several functions that change it** (AGORA-1528). A match's payload, a field or an element may be handed on again after the call, as the language allows; before, the model ended it at the first call.
  - `examples/smtp_send.nu` is accepted; it was refused.
  - A view into the part that is read after such a call is still refused.
  - The term of a program with such functions lends an owner before it hands it to one, in a binding of its own. Any other program keeps its term and its bundle, byte for byte.
