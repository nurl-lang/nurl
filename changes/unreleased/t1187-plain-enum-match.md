### Added

- **The certificate translates a match on an enum whose variants carry nothing** (AGORA-1187). An enum of two or more variants, none of which carries a value, is a number: its tag. A match on it was left untranslated ("match arms […]").
  - Its arms are now a chain of choices the translation does not tell apart (`.ite .any`, in variant order). A default arm runs where a variant has no arm of its own, as for a data enum's match. Over-approximating the branch taken is sound for the memory claims. jira_manager's `jira_err_name` is translated now.
  - `C.Elab` leaves such a match out (stricter).
  - New test program `packages/nurl-cert/tests/plain_enum_matched.nu`: every function proved.
