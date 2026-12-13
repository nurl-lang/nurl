# ukcloud

Run a NURL unikernel on [Unikraft Cloud](https://unikraft.com) without a
Docker image.

`unikernel/build_unikernel.sh` builds a NURL program into a PVH kernel,
and the platform boots that kernel exactly as it is. Its registry wants
the kernel in the OCI image Unikraft's own tooling lays out: one layer
that holds the kernel at `unikraft/bin/kernel`. ukcloud builds that image
from the ELF, pushes it over the OCI distribution API and starts it
through the platform's REST API. It uses no Dockerfile, no root
filesystem and no Docker daemon. It is pure NURL, built on the stdlib's
HTTP client, TLS, JSON, tar and SHA-256.

```console
$ export UKC_TOKEN=…                 # the API token the console issues
$ unikernel/build_unikernel.sh packages/nproxy/src/main.nu --fs ./root -o nproxy.elf
$ ukcloud deploy nproxy.elf web --port 443:8080 --env NPROXY_CONFIG=/nproxy.toml
https://young-night-5fpf4ujr.fra.unikraft.app
running
$ ukcloud logs web
10.0.3.18 - - [13/Dec/2026:21:43:45 +0000] "GET / HTTP/1.1" 200 36 0.000
$ ukcloud rm web && ukcloud rmi web
```

## Usage

```
ukcloud push   IMAGE.elf NAME[:TAG]      put the kernel in the registry
ukcloud deploy IMAGE.elf NAME [-- ARG…]  push, then start it as instance NAME
        --memory MB        memory (default 128)
        --port PUB:GUEST   publish a port (repeatable)
        --env K=V          environment variable (repeatable)
        --wait             a job, not a server: wait for it to stop and
                           exit with the guest's own status
        --timeout S        how long to wait (30 to start, 300 with --wait)
ukcloud logs   NAME                      the instance's console
ukcloud ls                               instances and their state
ukcloud rm     NAME                      delete an instance
ukcloud rmi    NAME[:TAG]                delete an image
```

`UKC_TOKEN` (or `UNIKRAFT_API_TOKEN`) holds the API token, and
`UKC_METRO` picks the metro (default `fra`). The token goes to the
platform's API and registry and nowhere else. Images go under the
account's own namespace.

`deploy --wait` is how a one-shot guest reports back. The platform has no
exit code of its own to report, so ukcloud reads the `[nurl-exit] N` line
a NURL guest prints last and exits with `N`. It exits with 124 when the
line never comes:

```console
$ ukcloud deploy --wait pqc.elf probe -- probe web.internal:8443
host                              PQ?  group
web.internal                      PQ   X25519MLKEM768   (certificate UNTRUSTED here)
[nurl-exit] 0
```

## What the platform does with a port

The platform's edge terminates TLS on every public port: 443 must use its
`tls` and `http` handlers, and every other port must use `tls`. So
`--port 443:8080` gives the guest the plaintext stream, from a gateway
that negotiates X25519MLKEM768 with clients itself. A guest that should
terminate TLS on its own (nproxy, with its ML-DSA certificate) does so
for other instances, over the private network, where `<name>.internal`
resolves and nothing sits in between.
`packages/nproxy/tests/unikraft_cloud_test.sh` checks both paths.

The guest's half lives in the unikernel: the boot-complete byte, the port
announcements the edge routes by, and the command-line spelling. See
`unikernel/README.md`, "Unikraft Cloud".

## Tests

```sh
./tests/ukcloud_test.sh                          # offline: every refusal
../nproxy/tests/unikraft_cloud_test.sh           # on the platform (needs a token)
```
