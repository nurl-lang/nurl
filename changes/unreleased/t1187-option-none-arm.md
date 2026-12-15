### Changed

- **An option matched with a `None` arm is translated whatever its payload type** (AGORA-1187). For an option of an owner (`?String`, `?Json`), nurlc binds the `F _` arm's `_` to the payload's slot. Neither the `.nu` translator nor C.Elab translated that binding ("rvalue payload"), so the function was left out.
  - The binding is now the `None` side, a number lent from the option (`.getl`), where nothing else names it: no read and no `drop` (tolean's `__unnamed`, C.Elab's `payloadNoneB`).
  - New Elab corpus program `tools/ncore/elab/option_none_arm_binds_an_unnamed_payload.nu`. It is fully proved with Cert.elab; before, it was certified only conditionally.
