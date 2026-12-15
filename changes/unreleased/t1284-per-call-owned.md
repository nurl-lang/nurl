### Added

- **nurl-cert takes in a result answered per call whose owned answer hands over storage while its other answers hold nothing** (AGORA-1284, follow-up of AGORA-1197). `read_file_bytes`, `json_parse`, `net_dial` and `jira_request` answer per call (`retdyn=1`). On some calls they hand over a fresh value (`retost=1`: a `Vec`, a `Json`); on the others they answer with an error literal that holds nothing. Their summaries record no way the result could come from a parameter: no lend key, no view of one. Both translators (the `.nu` translator and `C.Elab`) refused them ("a result owned or lent per call"), along with every caller.
  - Dropping an answer that holds nothing frees nothing, so the result is the owned one it is on the other calls. The stub owns its result (`resOwn := true`, lending nothing), and its callers translate.
  - A function that may both hand over storage and lend a parameter (`retost` with a lend key) stays refused; that needs A2's `.dyn` binding.
  - New test program `packages/nurl-cert/tests/owned_per_call_or_holding_nothing.nu`: a conditional certificate, with Cert.elab proved.
  - No rule of the model changed; the compiler is unchanged.
