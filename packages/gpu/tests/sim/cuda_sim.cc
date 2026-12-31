// tests/sim/cuda_sim.cc — a stand-in for the CUDA driver and NVRTC, so that
// the CUDA backend can run where there is no device. It is as late as a real
// device and stricter: every stream is a thread that starts each piece of its
// work CUDA_SIM_DELAY microseconds (200) after it could have, device memory
// lies in pages of its own that nobody may touch once it is freed, and work
// that names memory, a module or an event that is gone ends the program with
// `CUDA_SIM: …`. Kernels are compiled by the host's C++ compiler with the CPU
// backend's header ($CUDA_SIM_HEADER, which run.sh takes out of src/cpu.nu).
//
// It proves lifetimes, orders and bounds as the driver's documentation states
// them. It says nothing about a real driver's speed or its own bugs.
//
//   CUDA_SIM_DEVICES   how many devices there are (1)
//   CUDA_SIM_COUNT     say at the end what was never released
//   CUDA_SIM_NO_REGISTER  memory of the program's own cannot be locked
//   CUDA_SIM_FAIL_COPY the n-th asynchronous copy is refused (never)
//   CUDA_SIM_BREAK     a device that fails: from the refused copy on ("copy") a
//                      wait for its stream, or from the first launch of a kernel
//                      with this in its name on every wait for its context's
//                      streams, answers an error at once. The work goes on.

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <dlfcn.h>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <signal.h>
#include <spawn.h>
#include <string>
#include <sys/mman.h>
#include <sys/wait.h>
#include <thread>
#include <unistd.h>
#include <vector>

namespace {

using i64 = long long;

[[noreturn]] void wrong(const std::string &why) {
    std::string t = "CUDA_SIM: " + why + "\n";
    ssize_t r = write(2, t.data(), t.size());
    (void)r;
    _exit(99);
}

int env_int(const char *n, int d) { const char *v = getenv(n); return v && *v ? atoi(v) : d; }

struct Ctx;
struct Op {
    std::function<void()> run;
    std::vector<i64> names;     // addresses a kernel was given
    uintptr_t lo = 0, hi = 0;   // host bytes a copy touches
    struct Module *mod = nullptr;
};
struct Stream { Ctx *ctx; std::deque<Op> q; bool busy = false; bool capturing = false; std::vector<Op> graph; bool broken = false; int mode = 0; std::thread::id by = {}; bool spoiled = false; };
struct Ctx { int dev; int refs = 0; bool alive = true; std::vector<Stream *> streams; bool broken = false; };
struct Event { Ctx *ctx; i64 sent = 0; std::set<i64> over; bool is_over(i64 n) { return n == 0 || over.count(n); } double at = 0; bool dead = false; };
struct Module { Ctx *ctx; void *so; std::string name; bool dead = false; };
struct Fn { Module *m; void (*launch)(i64 *, i64, i64); int nargs; };
struct Block { Ctx *ctx; size_t bytes, span; char *map; bool dead = false; };
struct Graph { std::vector<Op> ops; bool dead = false; };

// (never destroyed: the streams' threads run until the process ends)
template <class T> T &kept() { return *new T; }
auto &mu = kept<std::mutex>();
auto &cv = kept<std::condition_variable>();
auto &primary = kept<std::map<int, Ctx *>>();
auto &ctxs = kept<std::set<Ctx *>>();
auto &streams = kept<std::set<Stream *>>();
auto &events = kept<std::set<Event *>>();
auto &modules = kept<std::set<Module *>>();
auto &graphs = kept<std::set<Graph *>>();
auto &blocks = kept<std::map<uintptr_t, Block>>();                   // device memory
auto &pins = kept<std::map<uintptr_t, std::pair<size_t, void *>>>(); // page-locked host memory
thread_local Ctx *cur = nullptr;
int copies = 0;

using Lock = std::unique_lock<std::mutex>;

void on_fault(int) { wrong("work touched memory that is not there any more"); }

void worker(Stream *s) {
    int delay = env_int("CUDA_SIM_DELAY", 200);
    Lock l(mu);
    for (;;) {
        cv.wait(l, [&] { return !s->q.empty(); });
        Op op = s->q.front();
        s->busy = true;
        l.unlock();
        if (delay) usleep(delay);
        op.run();
        l.lock();
        s->q.pop_front();
        s->busy = false;
        cv.notify_all();
    }
}

Stream *new_stream(Ctx *c) {
    auto *s = new Stream{c, {}, false, false, {}};
    c->streams.push_back(s);
    streams.insert(s);
    std::thread(worker, s).detach();
    return s;
}

void drain(Lock &l, Stream *s) { cv.wait(l, [&] { return s->q.empty(); }); }

void drain_ctx(Lock &l, Ctx *c) { for (size_t k = 0; k < c->streams.size(); k++) drain(l, c->streams[k]); }

// While a stream is captured, a driver refuses some calls with 900, and the
// capture is lost with the refusal: its end answers 901. Which calls depends on
// the mode it was begun in (0 global, 1 thread local, 2 relaxed). As a driver
// of API 13.2 answers:
//   any mode     a wait for the context, or for the captured stream (`waits`)
//   0, and 1 from the thread that captures
//                memory made, locked or released, a module unloaded, a wait for
//                another stream or an event
bool refused(Ctx *c, bool waits = false) {
    bool no = false;
    for (auto *s : c->streams)
        if (s->capturing && (waits || s->mode == 0 || (s->mode == 1 && s->by == std::this_thread::get_id()))) no = s->spoiled = true;
    return no;
}

// (0 is the context's legacy stream, its first)
Stream *stream_of(i64 h) {
    if (!cur) return nullptr;
    if (h == 0) return cur->streams[0];
    auto *s = reinterpret_cast<Stream *>(h);
    if (!streams.count(s)) wrong("a stream that is not there");
    return s;
}

void send(Stream *s, Op op) { s->q.push_back(std::move(op)); cv.notify_all(); }

// The live device block (or page-locked memory) that holds [p, p + n).
Ctx *home(uintptr_t p, size_t n) {
    auto it = blocks.upper_bound(p);
    if (it == blocks.begin()) return nullptr;
    --it;
    if (it->second.dead || p < it->first || p + n > it->first + it->second.bytes) return nullptr;
    return it->second.ctx;
}

bool pinned(uintptr_t p, size_t n) {
    auto it = pins.upper_bound(p);
    if (it == pins.begin()) return false;
    --it;
    return p >= it->first && p + n <= it->first + it->second.first;
}

bool on_device(uintptr_t p, size_t n) { return home(p, n) == cur || pinned(p, n); }

// A block ends against a page nobody may touch, but for up to 15 bytes that
// keep its start on a multiple of 16, as a program expects of device memory.
// They hold PAD: a write there shows once the kernel is over, or as the block is
// freed.
const unsigned char PAD = 0xA5;
size_t padded(size_t n) { return (n + 15) / 16 * 16; }
void check_pad(uintptr_t p, const Block &b) {
    auto *c = reinterpret_cast<const unsigned char *>(p);
    for (size_t k = b.bytes; k < padded(b.bytes); k++)
        if (c[k] != PAD) wrong("a write past the end of a block");
}

// Nothing under way may still use the memory [lo, hi).
void let_go(const std::string &what, uintptr_t lo, uintptr_t hi) {
    for (auto *s : streams)
        for (auto &op : s->q) {
            if (op.lo < hi && lo < op.hi) wrong(what + " released under a copy");
            for (i64 a : op.names)
                if (uintptr_t(a) >= lo && uintptr_t(a) < hi) wrong(what + " released under work that has it");
        }
}

// Is `s`, or its device, one that fails (CUDA_SIM_BREAK)?
bool broken(Stream *s) { return s->broken || s->ctx->broken; }
const char *breaks() { const char *v = getenv("CUDA_SIM_BREAK"); return v ? v : ""; }
// (a kernel sent, by itself or in a graph)
void sent(Stream *s, const Op &op) { if (op.mod && *breaks() && op.mod->name.find(breaks()) != std::string::npos) s->ctx->broken = true; }

double now_ms() { timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e3 + t.tv_nsec / 1e6; }

int copy_async(uintptr_t dst, uintptr_t src, size_t n, uintptr_t host, i64 st, uintptr_t dev) {
    Lock l(mu);
    if (!cur) return 201;
    if (!on_device(dev, n)) return 1;
    static int fail = env_int("CUDA_SIM_FAIL_COPY", 0);
    if (++copies == fail) { fprintf(stderr, "CUDA_SIM: copy %d refused\n", fail); if (!strcmp(breaks(), "copy")) stream_of(st)->broken = true; return 1; }
    if (!pinned(host, n)) wrong("an asynchronous copy of memory that is not page-locked");
    Op op;
    op.lo = host; op.hi = host + n;
    op.names = {i64(dev)};
    op.run = [=] {
        { Lock l2(mu); if (!pinned(host, n)) wrong("a copy into page-locked memory that is gone"); }
        memcpy(reinterpret_cast<void *>(dst), reinterpret_cast<void *>(src), n);
    };
    send(stream_of(st), op);
    return 0;
}

struct Prog { std::string src, name; };

size_t in_use() { size_t n = 0; for (auto &b : blocks) if (!b.second.dead) n += b.second.bytes; return n; }

// CUDA_SIM_COUNT: what the program still holds as it ends. (A thread it left to
// itself may be letting go of its own just then: it is given two seconds.)
void count_left() {
    Lock l(mu);
    int b = 0, m = 0, e = 0, g = 0;
    cv.wait_for(l, std::chrono::seconds(2), [] { for (auto *c : ctxs) if (c->alive) return false; return pins.empty(); });
    for (auto &x : blocks) b += !x.second.dead;
    for (auto *x : modules) m += !x->dead;
    for (auto *x : events) e += !x->dead;
    for (auto *x : graphs) g += !x->dead;
    fprintf(stderr, "CUDA_SIM: left: %d blocks, %d modules, %d events, %d graphs, %zu page-locked, %d contexts\n", b, m, e, g, pins.size(), [] { int n = 0; for (auto *c : ctxs) n += c->alive; return n; }());
}

} // namespace

extern "C" {

int cuInit(int) { signal(SIGSEGV, on_fault); signal(SIGBUS, on_fault); if (env_int("CUDA_SIM_COUNT", 0)) atexit(count_left); return 0; }
int cuDeviceGetCount(int *n) { *n = env_int("CUDA_SIM_DEVICES", 1); return 0; }
int cuDeviceGet(int *d, int k) { if (k < 0 || k >= env_int("CUDA_SIM_DEVICES", 1)) return 101; *d = k; return 0; }
int cuDeviceGetName(char *p, int n, int d) { snprintf(p, n, "CUDA stand-in %d", d); return 0; }
int cuDeviceGetAttribute(int *o, int a, int) { *o = a == 75 ? 8 : a == 76 ? 9 : a == 16 ? 4 : 0; return 0; }
int cuDeviceTotalMem_v2(size_t *b, int) { *b = size_t(4) << 30; return 0; }
int cuMemGetInfo_v2(size_t *f, size_t *t) { if (!cur) return 201; Lock l(mu); *t = size_t(4) << 30; *f = *t - in_use(); return 0; }

int cuDevicePrimaryCtxRetain(Ctx **out, int d) {
    Lock l(mu);
    Ctx *&c = primary[d];
    if (!c) { c = new Ctx{d, 0, true, {}}; ctxs.insert(c); new_stream(c); }
    c->refs++;
    *out = c;
    return 0;
}
int cuDevicePrimaryCtxRelease_v2(int d) {
    Lock l(mu);
    Ctx *c = primary[d];
    if (!c) return 201;
    if (--c->refs > 0) return 0;
    for (auto *s : c->streams)
        for (auto &op : s->q)
            if (!op.names.empty() || op.mod) wrong("a context released under its work");
    drain_ctx(l, c);
    c->alive = false;
    for (auto *s : c->streams) streams.erase(s);
    primary[d] = nullptr;
    cv.notify_all();
    return 0;
}
int cuDevicePrimaryCtxGetState(int d, unsigned *f, int *a) { Lock l(mu); *f = 0; *a = primary[d] != nullptr; return 0; }
int cuCtxCreate_v2() { return 801; }
int cuCtxDestroy_v2() { return 801; }
int cuCtxSetCurrent(Ctx *c) { Lock l(mu); if (c && (!ctxs.count(c) || !c->alive)) return 201; cur = c; return 0; }
int cuCtxGetCurrent(Ctx **c) { *c = cur; return 0; }
int cuCtxSynchronize() { Lock l(mu); if (!cur) return 201; if (refused(cur, true)) return 900; if (cur->broken) return 999; drain_ctx(l, cur); return 0; }

int cuMemAlloc_v2(uintptr_t *p, size_t n) {
    Lock l(mu);
    if (!cur) return 201;
    if (refused(cur)) return 900;
    if (n == 0) return 1;
    if (n > (size_t(4) << 30) - in_use()) return 2;
    size_t page = 4096, span = (n + page - 1) / page * page + page;
    char *m = static_cast<char *>(mmap(nullptr, span, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0));
    if (m == MAP_FAILED) return 2;
    mprotect(m + span - page, page, PROT_NONE);
    // Its last 16-byte group ends at the page nobody may touch: an access from
    // there on is a fault at once. In the padding before it (check_pad) a write
    // that changes a byte is found afterwards; a read is not, nor a write of
    // the byte that stands there.
    *p = reinterpret_cast<uintptr_t>(m) + span - page - padded(n);
    memset(reinterpret_cast<char *>(*p) + n, PAD, padded(n) - n);
    blocks[*p] = Block{cur, n, span, m, false};
    return 0;
}
// (The driver's documentation does not say that it waits for the work that has
// the memory: a program does. The address is never given out again.)
int cuMemFree_v2(uintptr_t p) {
    Lock l(mu);
    auto it = blocks.find(p);
    if (it == blocks.end() || it->second.dead) wrong("a free of memory that is not there");
    if (it->second.ctx != cur) wrong("a free in another device's context");
    if (refused(cur)) return 900;
    let_go("device memory", p, p + it->second.bytes);
    check_pad(p, it->second);
    it->second.dead = true;
    madvise(it->second.map, it->second.span, MADV_DONTNEED);
    mprotect(it->second.map, it->second.span, PROT_NONE);
    return 0;
}
int cuMemcpyHtoD_v2(uintptr_t d, const void *h, size_t n) {
    Lock l(mu);
    if (!cur) return 201;
    if (!on_device(d, n)) return 1;
    drain(l, cur->streams[0]);
    memcpy(reinterpret_cast<void *>(d), h, n);
    return 0;
}
int cuMemcpyDtoH_v2(void *h, uintptr_t d, size_t n) {
    Lock l(mu);
    if (!cur) return 201;
    if (!on_device(d, n)) return 1;
    drain(l, cur->streams[0]);
    memcpy(h, reinterpret_cast<void *>(d), n);
    return 0;
}
int cuMemcpyDtoD_v2(uintptr_t d, uintptr_t s, size_t n) {
    Lock l(mu);
    if (!cur) return 201;
    if (!on_device(d, n) || !on_device(s, n)) return 1;
    // (its documentation promises nothing where the two overlap)
    if (d < s + n && s < d + n) wrong("a device copy between ranges that overlap");
    send(cur->streams[0], Op{[=] { memmove(reinterpret_cast<void *>(d), reinterpret_cast<void *>(s), n); }, {i64(d), i64(s)}, 0, 0});
    return 0;
}
int cuMemcpyPeer(uintptr_t d, Ctx *dc, uintptr_t s, Ctx *sc, size_t n) {
    Lock l(mu);
    if (!ctxs.count(dc) || !ctxs.count(sc)) return 201;
    if (d < s + n && s < d + n) wrong("a device copy between ranges that overlap");
    if ((home(d, n) != dc && !pinned(d, n)) || (home(s, n) != sc && !pinned(s, n))) return 1;
    drain_ctx(l, dc);
    drain_ctx(l, sc);
    memmove(reinterpret_cast<void *>(d), reinterpret_cast<void *>(s), n);
    return 0;
}

int cuMemHostAlloc(void **p, size_t n, unsigned) {
    { Lock l(mu); if (cur && refused(cur)) return 900; }
    void *m = mmap(nullptr, (n + 4095) / 4096 * 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (m == MAP_FAILED) return 2;
    Lock l(mu);
    pins[reinterpret_cast<uintptr_t>(m)] = {n, m};
    *p = m;
    return 0;
}
int cuMemFreeHost(void *p) {
    Lock l(mu);
    auto it = pins.find(reinterpret_cast<uintptr_t>(p));
    if (it == pins.end()) wrong("a free of page-locked memory that is not there");
    if (cur && refused(cur)) return 900;
    let_go("page-locked memory", it->first, it->first + it->second.first);
    mprotect(p, (it->second.first + 4095) / 4096 * 4096, PROT_NONE);
    pins.erase(it);
    return 0;
}
int cuMemHostRegister_v2(void *p, size_t n, unsigned) {
    Lock l(mu);
    if (env_int("CUDA_SIM_NO_REGISTER", 0)) return 801;
    if (cur && refused(cur)) return 900;
    pins[reinterpret_cast<uintptr_t>(p)] = {n, nullptr};
    return 0;
}
int cuMemHostUnregister(void *p) {
    Lock l(mu);
    auto it = pins.find(reinterpret_cast<uintptr_t>(p));
    if (it == pins.end()) wrong("page-locked memory released twice");
    if (cur && refused(cur)) return 900;
    let_go("page-locked memory", it->first, it->first + it->second.first);
    pins.erase(it);
    return 0;
}
int cuMemHostGetDevicePointer_v2(uintptr_t *d, void *p, unsigned) {
    Lock l(mu);
    if (!pinned(reinterpret_cast<uintptr_t>(p), 1)) return 1;
    *d = reinterpret_cast<uintptr_t>(p);
    return 0;
}
int cuMemcpyHtoDAsync_v2(uintptr_t d, void *h, size_t n, i64 st) { return copy_async(d, reinterpret_cast<uintptr_t>(h), n, reinterpret_cast<uintptr_t>(h), st, d); }
int cuMemcpyDtoHAsync_v2(void *h, uintptr_t d, size_t n, i64 st) { return copy_async(reinterpret_cast<uintptr_t>(h), d, n, reinterpret_cast<uintptr_t>(h), st, d); }

int cuStreamCreate(Stream **o, unsigned) { Lock l(mu); if (!cur) return 201; *o = new_stream(cur); return 0; }
int cuStreamSynchronize(i64 h) {
    Lock l(mu);
    Stream *s = stream_of(h);
    if (!s) return 201;
    if (s->capturing) { s->spoiled = true; return 900; }
    if (refused(s->ctx)) return 900;
    if (broken(s)) return 999;
    drain(l, s);
    return 0;
}

int cuEventCreate(Event **o, unsigned) { Lock l(mu); if (!cur) return 201; *o = new Event{cur}; events.insert(*o); return 0; }
int cuEventDestroy_v2(Event *e) { Lock l(mu); if (!events.count(e) || e->dead) wrong("an event destroyed twice"); e->dead = true; return 0; }
int cuEventRecord(Event *e, i64 st) {
    Lock l(mu);
    if (!events.count(e) || e->dead) wrong("an event that is gone");
    Stream *s = stream_of(st);
    if (!s) return 201;
    if (s->ctx != e->ctx) return 400;
    if (s->capturing) wrong("an event recorded into a graph");
    i64 n = ++e->sent;
    send(s, Op{[=] { Lock l2(mu); e->over.insert(n); e->at = now_ms(); cv.notify_all(); }, {}, 0, 0});
    return 0;
}
int cuEventSynchronize(Event *e) {
    Lock l(mu);
    if (!events.count(e) || e->dead) wrong("an event that is gone");
    if (refused(e->ctx)) return 900;
    i64 n = e->sent;
    cv.wait(l, [&] { return e->is_over(n); });
    return 0;
}
int cuEventElapsedTime(float *ms, Event *a, Event *b) { Lock l(mu); if (!a->sent || !b->sent || !a->is_over(a->sent) || !b->is_over(b->sent)) return 400; *ms = float(b->at - a->at); return 0; }
int cuStreamWaitEvent(i64 st, Event *e, unsigned) {
    Lock l(mu);
    if (!events.count(e) || e->dead) wrong("an event that is gone");
    Stream *s = stream_of(st);
    if (!s) return 201;
    if (s->capturing) wrong("a graph made to wait for an event");
    i64 n = e->sent;
    send(s, Op{[=] { Lock l2(mu); cv.wait(l2, [&] { return e->is_over(n); }); }, {}, 0, 0});
    return 0;
}

int cuModuleLoadData(Module **out, const char *ptx) {
    {
        Lock l(mu);
        if (!cur) return 201;
    }
    if (strncmp(ptx, "//SIM ", 6)) return 200;
    std::string text(ptx), name = text.substr(6, text.find('\n') - 6);
    const char *hdr = getenv("CUDA_SIM_HEADER");
    if (!hdr) return 200;
    // (compiled once for all the runs that share the header's directory)
    std::string h16 = std::to_string(std::hash<std::string>{}(text)), base = std::string(hdr) + "-" + h16;
    // (files of this build's own, whatever thread or process builds the same)
    static std::atomic<int> builds{0};
    std::string so = base + ".so", cc = base + "." + std::to_string(getpid()) + "-" + std::to_string(builds++) + ".cc", tmp = cc + ".so";
    void *h = dlopen(so.c_str(), RTLD_NOW);
    if (!h) {
    FILE *f = fopen(cc.c_str(), "w");
    if (!f) return 200;
    fprintf(f, "#include \"%s\"\n#undef __global__\n#define __global__\n#include <type_traits>\n"
               "// (what CUDA C++ has without an include)\n"
               "template <class A, class B> static inline typename std::common_type<A, B>::type min(A a, B b) { return a < b ? a : b; }\n"
               "template <class A, class B> static inline typename std::common_type<A, B>::type max(A a, B b) { return a > b ? a : b; }\n"
               "%s\n", hdr, text.c_str());
    fprintf(f, "#include <utility>\n#include <cstddef>\n"
               "template <class... A, std::size_t... I> static inline void sim_call(void (*k)(A...), long long *p, std::index_sequence<I...>) { k(*(A *)&p[I]...); }\n"
               "template <class... A> static inline void sim_go(void (*k)(A...), long long *p) { sim_call(k, p, std::index_sequence_for<A...>{}); }\n"
               "template <class... A> constexpr int sim_count(void (*)(A...)) { return sizeof...(A); }\n"
               "extern \"C\" int sim_nargs = sim_count(%s);\n", name.c_str());
    bool coop = text.find("__syncthreads") != std::string::npos;
    if (coop) fprintf(f, "static void sim_entry(void) { sim_go(%s, __nurl_p); }\n", name.c_str());
    fprintf(f, "extern \"C\" void sim_launch(long long *p, long long grid, long long block) {\n"
               "blockDim.x = (int)block; blockDim.y = blockDim.z = 1; gridDim.x = (int)grid; gridDim.y = gridDim.z = 1; blockIdx.y = blockIdx.z = 0;\n"
               "#pragma omp parallel\n{ blockDim.x = (int)block; blockDim.y = blockDim.z = 1; gridDim.x = (int)grid; gridDim.y = gridDim.z = 1; blockIdx.y = blockIdx.z = 0;\n#pragma omp for schedule(static)\nfor (long long b = 0; b < grid; b++) { blockIdx.x = (int)b;\n%s } } }\n",
            coop ? "__nurl_p = p; __nurl_run_block((int)block, sim_entry);"
                 : ("for (int t = 0; t < (int)block; t++) { threadIdx.x = t; threadIdx.y = threadIdx.z = 0; sim_go(" + name + ", p); }").c_str());
    fclose(f);
    std::vector<std::string> cmd{"c++", "-std=c++17", "-w", "-O2", "-fopenmp", "-ffp-contract=off", "-fPIC", "-shared", "-o", tmp, cc};
    std::vector<char *> argv;
    for (auto &x : cmd) argv.push_back(&x[0]);
    argv.push_back(nullptr);
    pid_t pid;
    int rc = posix_spawnp(&pid, "c++", nullptr, nullptr, argv.data(), environ);
    if (rc == 0 && (waitpid(pid, &rc, 0) != pid)) rc = -1;
    unlink(cc.c_str());
    if (rc == 0 && rename(tmp.c_str(), so.c_str()) == 0) h = dlopen(so.c_str(), RTLD_NOW);
    }
    if (!h) return 200;
    Lock l(mu);
    *out = new Module{cur, h, name};
    modules.insert(*out);
    return 0;
}
int cuModuleUnload(Module *m) { Lock l(mu); if (!modules.count(m) || m->dead) wrong("a module unloaded twice"); if (refused(m->ctx)) return 900; for (auto *s : streams) for (auto &op : s->q) if (op.mod == m) wrong("a module unloaded under a kernel of it"); m->dead = true; return 0; }
int cuModuleGetFunction(Fn **o, Module *m, const char *) {
    *o = new Fn{m, reinterpret_cast<void (*)(i64 *, i64, i64)>(dlsym(m->so, "sim_launch")), *static_cast<int *>(dlsym(m->so, "sim_nargs"))};
    return 0;
}
int cuLaunchKernel(Fn *f, int gx, int, int, int bx, int, int, int, i64 st, void **params, void *) {
    std::vector<i64> a;
    for (int k = 0; k < f->nargs; k++) a.push_back(*static_cast<i64 *>(params[k]));
    Lock l(mu);
    Stream *s = stream_of(st);
    if (!s) return 201;
    if (f->m->dead) wrong("a kernel of a module that is gone");
    if (f->m->ctx != s->ctx) return 400;
    Op op;
    op.names = a;
    op.mod = f->m;
    Ctx *own = s->ctx;
    op.run = [=] {
        {
            Lock l2(mu);
            if (f->m->dead) wrong("a kernel of a module that is gone");
            // (a scalar that looks like an address of a block is taken for one;
            // page-locked memory is every context's)
            for (i64 v : a) {
                Ctx *c = home(uintptr_t(v), 1);
                if (c && c != own) wrong("a kernel given another device's memory");
            }
        }
        std::vector<i64> p = a;
        f->launch(p.data(), gx, bx);
        // (the blocks it was given)
        Lock l2(mu);
        for (i64 v : a) {
            auto it = blocks.upper_bound(uintptr_t(v));
            if (it == blocks.begin()) continue;
            --it;
            if (!it->second.dead && uintptr_t(v) < it->first + it->second.bytes) check_pad(it->first, it->second);
        }
    };
    if (s->capturing) s->graph.push_back(op); else { sent(s, op); send(s, op); }
    return 0;
}

int cuStreamBeginCapture_v2(i64 st, int mode) {
    Lock l(mu);
    Stream *s = stream_of(st);
    if (!s || st == 0) return 900;
    if (s->capturing) return 401;
    s->capturing = true;
    s->mode = mode;
    s->by = std::this_thread::get_id();
    s->spoiled = false;
    s->graph.clear();
    return 0;
}
int cuStreamEndCapture(i64 st, Graph **g) {
    Lock l(mu);
    Stream *s = stream_of(st);
    if (!s || !s->capturing) return 901;
    s->capturing = false;
    if (s->spoiled) { *g = nullptr; return 901; }
    *g = new Graph{s->graph};
    return 0;
}
int cuGraphInstantiateWithFlags(Graph **e, Graph *g, i64) { Lock l(mu); *e = new Graph{g->ops}; graphs.insert(*e); return 0; }
int cuGraphUpload(Graph *, i64) { return 0; }
int cuGraphDestroy(Graph *) { return 0; }
int cuGraphExecDestroy(Graph *g) { Lock l(mu); if (!graphs.count(g) || g->dead) wrong("a graph destroyed twice"); g->dead = true; return 0; }
int cuGraphLaunch(Graph *g, i64 st) {
    Lock l(mu);
    if (!graphs.count(g) || g->dead) wrong("a graph that is gone");
    Stream *s = stream_of(st);
    if (!s) return 201;
    if (s->capturing) return 900;
    for (auto &op : g->ops) { sent(s, op); send(s, op); }
    return 0;
}
int cuGetErrorName(int, const char **p) { *p = "CUDA_SIM_ERROR"; return 0; }

int nvrtcVersion(int *a, int *b) { *a = 12; *b = 0; return 0; }
int nvrtcCreateProgram(Prog **p, const char *src, const char *name, int, void *, void *) { *p = new Prog{src, name}; return 0; }
int nvrtcCompileProgram(Prog *, int, void *) { return 0; }
int nvrtcGetCUBINSize(Prog *, size_t *n) { *n = 0; return 1; }
int nvrtcGetCUBIN(Prog *, char *) { return 1; }
int nvrtcGetPTXSize(Prog *p, size_t *n) { *n = p->src.size() + p->name.size() + 8; return 0; }
int nvrtcGetPTX(Prog *p, char *o) { strcpy(o, ("//SIM " + p->name + "\n" + p->src).c_str()); return 0; }
int nvrtcGetProgramLogSize(Prog *, size_t *n) { *n = 0; return 0; }
int nvrtcGetProgramLog(Prog *, char *) { return 0; }
int nvrtcDestroyProgram(Prog **p) { delete *p; *p = nullptr; return 0; }
}
