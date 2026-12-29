### Fixed

- Two TLS handshakes at once no longer race over the runtime's note of whether
  the kernel can rekey kTLS (`nurl_ktls_supported`): the answer is read and
  written atomically (AGORA-1988).
