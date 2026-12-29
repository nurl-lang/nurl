### Changed

- **The playground's container is placed by Cloudflare's Durable Object
  scheduling policy** (AGORA-1992). A boot under way is let finish after a
  deploy, and an instance that was replaced uses up no recovery.
- **CI, the release build and the images print no warning of a tool that is
  not ours** (AGORA-2033): rustup, npm, pnpm, the relinking and the FreeBSD VM.

### Removed

- The developer certificates that lay in the repository's root. Tests make
  their own.
