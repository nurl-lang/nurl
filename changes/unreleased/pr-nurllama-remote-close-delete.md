### Added

- **nurllama: the web chat disconnects and deletes ncode's remote
  sessions.**
  - **Disconnect:** a connected session's banner has a Disconnect link
    (`POST /web/remote/:id/close`). It closes the session as ncode's own
    close does: ncode's next push or poll finds no session, and ncode stops
    mirroring and says so. The transcript stays.
  - **Delete:** each session in the list has a delete button
    (`DELETE /web/remote/:id`). It disconnects the agent and deletes the
    session and its transcript from the history, so the session is not back
    after a restart and the agent cannot reopen it.

  Only the browser that owns a session can do either.
