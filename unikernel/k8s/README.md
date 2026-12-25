# A NURL server, with and without a machine under it

`server.nu` is an HTTP server. The same source builds two ways:

* **As a machine.** `build_unikernel.sh` turns it into a bootable PVH kernel,
  and `Dockerfile` puts that kernel next to a hypervisor. There is no
  operating system under the program: the router, the HTTP parser, the TCP
  stack, the DHCP client, the scheduler and the allocator are NURL and C from
  this repository, over a virtio-net device and a CPU.
* **As a process.** `build_static_image.sh` links it into a static Linux
  binary in a `FROM scratch` container, where the node's kernel answers the
  socket calls.

Both run as ordinary, unprivileged Kubernetes workloads.

## Run it, in order of how much you have to install

You need `clang`, `qemu-system-x86_64`, and `./build.sh` run once (for
`build/nurlc`). Docker and a cluster are optional and come later.

### 1. No container, no Kubernetes

```sh
unikernel/build_unikernel.sh unikernel/k8s/server.nu -o build/unikernel/k8sd.elf
unikernel/k8s/smoke.sh
```

`smoke.sh` boots the image, waits for the guest to say it is
listening, and checks all four routes, a 404, that the first answer comes
inside a cold-start budget (`SMOKE_BUDGET_MS`, default 1000), and that a
second client is answered while a first holds a connection open.

The same by hand; `-netdev user` needs no privileges:

```sh
qemu-system-x86_64 -M microvm,acpi=off,rtc=off \
    -accel kvm -cpu max -m 256 \
    -nodefaults -no-reboot -no-user-config \
    -global virtio-mmio.force-legacy=false \
    -kernel build/unikernel/k8sd.elf \
    -append "tsc_khz=3500000 wallclock=$(date +%s) pod=laptop port=8080 platform=unikernel" \
    -device virtio-net-device,netdev=n0 \
    -netdev user,id=n0,hostfwd=tcp:127.0.0.1:8080-:8080 \
    -serial stdio -display none
# then, in another terminal:
curl localhost:8080/ ; curl localhost:8080/info
```

`-accel kvm` needs `/dev/kvm`; drop to `-accel tcg` without it and set
`tsc_khz` to your host's nominal TSC frequency ([the
clock](#the-clock-which-the-guest-refuses-to-invent)).

### 2. As a container

```sh
unikernel/k8s/build_image.sh                      # alpine + qemu + the guest
docker run --rm -p 8080:8080 -e POD_NAME=laptop nurl-unikernel-httpd:0.1.0
curl localhost:8080/

unikernel/k8s/build_static_image.sh               # the binary, and nothing else
docker run --rm -p 8081:8080 -e pod=laptop -e platform=linux nurl-static-httpd:0.1.0
curl localhost:8081/
```

### 3. On Kubernetes

The manifests reference bare local tags, so a local cluster needs the
image loaded rather than pulled:

```sh
kind create cluster                               # or: minikube start
kind load docker-image nurl-unikernel-httpd:0.1.0 # or: minikube image load ...
kubectl apply -f unikernel/k8s/deploy.yaml
kubectl -n nurl-unikernel port-forward svc/nurl-unikernel 8080:80
curl localhost:8080/info
```

`deploy-static.yaml` is the same for the other build, in the
`nurl-static` namespace. `ingress.yaml` is an example: change its
`ingressClassName` and `host`.

For a real cluster: retag to your registry (`build_image.sh -t
registry.example.com/you/nurl-unikernel-httpd:0.1.0 --push`), put that
reference in the manifest's `image:`, and add an `imagePullSecrets:`
entry if the registry needs one. Nothing else in the manifests is
site-specific.

Routes: `/` (text), `/healthz` (probes), `/info` (JSON), `/metrics`
(Prometheus).

## What the pod is allowed to do

QEMU's user-mode network stack is ordinary userspace code, so the
forwarded port needs no tap device, no `CAP_NET_ADMIN` and no
`NET_RAW`. The pod therefore runs `runAsNonRoot`,
`readOnlyRootFilesystem`, all capabilities dropped, `RuntimeDefault`
seccomp, no privileged flag, no `/dev/kvm`, no `runtimeClass`.

`entrypoint.sh` uses `/dev/kvm` when the node hands it over and falls back
to TCG. `deploy.yaml` does not ask for it, because asking takes a privileged
container or a device plugin ([giving the guest
KVM](#optional-giving-the-guest-kvm)).

`nodeSelector: kubernetes.io/arch: amd64` is required: PVH is an x86 boot
protocol, and the image holds `qemu-system-x86_64`.

The guest halts between poller ticks, so an idle machine does not spin a
host core. The server handles each connection in a fiber
(`server_run_async`): the readiness and liveness probes are clients too, and
a server that takes one connection at a time makes them wait behind an open
keep-alive connection until the kubelet replaces the pod.

## The clock, which the guest refuses to invent

Under KVM the guest reads the TSC frequency from CPUID leaf
0x40000010. Under TCG there is no such leaf, and QEMU's `rdtsc` is the
*host's* `rdtsc`, so `tsc_khz=` must be the host's nominal TSC
frequency. `entrypoint.sh` derives it (the kernel's own figure, else
Intel's nominal frequency out of `/proc/cpuinfo`'s model name, else the
current core frequency). A wrong value makes every guest timer, DHCP's
included, run fast or slow by that factor.

## Configuration

Everything the launcher says reaches the guest as a kernel command line
key, which `boot/cmdenv.c` presents as an environment variable. The
static build reads the same keys straight from the environment.

| key | set by | meaning |
|---|---|---|
| `pod` | `POD_NAME` (downward API) | printed by `/` and `/info` |
| `port` | `GUEST_PORT` | the port the server binds |
| `platform` | the launcher | `unikernel`, `linux`, or `unknown` |
| `tsc_khz` | derived by `entrypoint.sh` | TSC frequency (guest only) |
| `wallclock` | `date +%s` | boot epoch, seconds (guest only) |
| `cert`, `key` | `TLS=1` (`TLS_CERT`, `TLS_KEY`) | certificate and key in the image's filesystem; the server then speaks TLS 1.3. `build_image.sh --tls` bakes in a self-signed pair |

`entrypoint.sh` also reads `PORT` (the container's port, default 8080) and
`MEM` (the guest's memory in MiB, default 256).

`platform` is stated by the launcher, because a program cannot find out what
is beneath it.

## Limits of the static build

* **Static glibc and NSS.** The link warns about functions such as
  `getaddrinfo`: they resolve through `dlopen`'d NSS modules that a static
  binary has no loader for. This server calls none of them. A program that
  resolves a name would fail at runtime; build that one against musl
  (`zig cc -target x86_64-linux-musl`).
* **The link bypasses `nurl.sh`**, which has no hook for link flags, so it
  skips the ThinLTO configuration and feature-library probing.
* **There is no machine boundary**: the TCP stack, the scheduler and the
  allocator are the node's.

## Optional: giving the guest KVM

`kvm-device-plugin.yaml` runs a device plugin on the nodes that have
`/dev/kvm`, after which a workload asks for `devic.es/kvm: 1` and stays
exactly as unprivileged as it was: no privileged flag, no hostPath, no
capability added. The scheduler knows where the device is.
`deploy-kvm.yaml` is a whole deployment of this kind, with TLS; its image is
`build_image.sh --tls -t nurl-kvm:0.1.0`.

```sh
kubectl apply -f unikernel/k8s/kvm-device-plugin.yaml
kubectl label node <node> devic.es/kvm=true
kubectl -n nurl-unikernel patch deploy nurl-unikernel --type strategic -p '
  {"spec":{"template":{"spec":{
     "securityContext":{"supplementalGroups":[993]},
     "containers":[{"name":"qemu","resources":{"limits":{"devic.es/kvm":"1"}}}]}}}}'
```

`993` is the gid of the `kvm` group **on that node** (`getent group
kvm`), not a constant. The device arrives in the container with the
host's ownership — `root:kvm 0660` — and a container running as a
non-root user is not in that group. Without the
group the pod comes up, passes its probes and serves correct answers under
emulation, only slower. `entrypoint.sh` logs `accel=kvm` or `accel=tcg` on
its first line; that line is the check.

Under KVM the guest uses much less CPU than under TCG, per request and at
idle.

Requesting the device puts the deployment only on nodes that have it. On a
cluster where one node has `vmx` and the others do not, the pods all land on
that node.
