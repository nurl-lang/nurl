#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/library_scaling.sh — what a call of the library does grows
#  linearly with its input, not with its square.
#
#  One program runs each operation below on an input of n and of 4n parts: XML
#  with many children, attributes, comments and references, and deep in
#  elements; a path of many segments; a zip entry looked up by name for every
#  entry; a JSON object built, read and looked into by every member's name; big
#  integers and decimals of n digits multiplied, divided, read and written; n
#  TCP connections opened, one of them written to n times while the others
#  idle; two replicated sets of n elements merged, and one element that comes
#  and goes n times; a hash ring of n members; n peers, identities, leases, job
#  results and peers of a secure node; n files whose names begin alike, made in
#  one directory of a FAT disk, and each looked up, listed, renamed and removed;
#  n UDP sockets, each sent to, closed and opened again; n tasks of an MCP
#  server, each found by its id; n jobs of a cluster node, submitted and then
#  their results taken; n connections made one after another to a listener n
#  fibers accept on; a text of n bytes against a pattern of four stars; a gauge
#  that a callback answers for n sets of attributes, read three times; a text
#  whose end is looked at after each of n appends; a server-sent event of n
#  lines; n small gzip members in one piece.
#
#  Four counts, and random numbers that are the same in every run, so the gate
#  depends on no clock, no machine and no chance: the steps the
#  library's own code takes (the edges of its control flow, counted by the
#  compiler's coverage hook), the bytes asked malloc for, the comparisons of
#  memory, and the bytes read to measure a string. A table searched from its
#  start, a digit at a time over the whole number so far and a limb at a time
#  over the other factor show in the first, a value copied once a level in the
#  second, a document measured again for each of its parts in the last
#  (AGORA-1424, 1423, 1416, 1478, 1426, 1731, 1733).
#
#  At 4n a linear operation does 4x the work and a quadratic one 16x. The limit
#  is 4.4x, 5.6x for what sorts or keeps an order, and 10x for the products of
#  long numbers, which take n^1.58.
#
#  Linux with clang; elsewhere it says so and passes.
#  Exit 0 iff every count of every operation stays under its limit.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CLANG="${CLANG:-clang}"
NURLC="${NURLC:-$ROOT/build/nurlc}"
# (the compile runs elsewhere: a relative override is the caller's path)
case "$NURLC" in /*) ;; *) NURLC="$PWD/$NURLC" ;; esac

[ -x "$NURLC" ] || { echo "library_scaling: no nurlc — run ./build.sh" >&2; exit 2; }
if [ "$(uname -s)" != Linux ] || ! command -v "$CLANG" > /dev/null; then
    echo "library_scaling: skipped (needs Linux and clang)"; exit 0
fi

WORK="$(mktemp -d)" && [ -n "$WORK" ] || { echo "library_scaling: no temporary directory" >&2; exit 2; }
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-34s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

cat > "$WORK/count.c" <<'EOF'
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/types.h>
static unsigned long long steps, bytes, cmps, measured;
static void *(*real_malloc)(size_t);
static void *(*real_realloc)(void *, size_t);
void __sanitizer_cov_trace_pc(void) { steps++; }
static void find(void) {
    real_malloc = (void *(*)(size_t))dlsym(RTLD_NEXT, "malloc");
    real_realloc = (void *(*)(void *, size_t))dlsym(RTLD_NEXT, "realloc");
}
void *malloc(size_t n) { if (!real_malloc) find(); bytes += n; return real_malloc(n); }
void *realloc(void *p, size_t n) { if (!real_realloc) find(); bytes += n; return real_realloc(p, n); }
int memcmp(const void *a, const void *b, size_t n) {
    const unsigned char *x = a, *y = b;
    cmps++;
    for (; n; n--, x++, y++) if (*x != *y) return *x - *y;
    return 0;
}
// (what clang makes of a memcmp whose answer is only asked for zero)
int bcmp(const void *a, const void *b, size_t n) { return memcmp(a, b, n); }
size_t strlen(const char *s) {
    const char *e = s;
    while (*e) e++;
    measured += (size_t)(e - s) + 1;
    return (size_t)(e - s);
}
size_t strnlen(const char *s, size_t n) {
    size_t k = 0;
    while (k < n && s[k]) k++;
    measured += k;
    return k;
}
// (the system's random numbers, the same in every run: the key of a keyed hash
// decides which names share a bucket, and so how many are compared)
static void same_bytes(unsigned char *p, size_t n) {
    static unsigned long long s = 20261228;
    for (; n; n--) { s = s * 6364136223846793005ull + 1442695040888963407ull; *p++ = (unsigned char)(s >> 56); }
}
ssize_t getrandom(void *p, size_t n, unsigned int flags) { (void)flags; same_bytes(p, n); return (ssize_t)n; }
void arc4random_buf(void *p, size_t n) { same_bytes(p, n); }
__attribute__((destructor)) static void done(void) {
    const char *f = getenv("COUNT_TO");
    FILE *o = f ? fopen(f, "w") : NULL;
    if (o) { fprintf(o, "%llu %llu %llu %llu\n", steps, bytes, cmps, measured); fclose(o); }
}
EOF
cat > "$WORK/ops.nu" <<'EOF'
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/decimal.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/xml.nu`
$ `stdlib/ext/zip.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/net/pktbuf.nu`
$ `stdlib/net/inet.nu`
$ `stdlib/net/ipv4.nu`
$ `stdlib/net/stack.nu`
$ `stdlib/net/tcpseg.nu`
$ `stdlib/net/tcp.nu`
$ `stdlib/net/tcpstack.nu`
$ `stdlib/net/transport.nu`
$ `stdlib/net/securedgram.nu`
$ `stdlib/dist/crdt.nu`
$ `stdlib/dist/replicator.nu`
$ `stdlib/dist/ring.nu`
$ `stdlib/dist/identity.nu`
$ `stdlib/dist/lease.nu`
$ `stdlib/dist/job.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/fs/blkdev_file.nu`
$ `stdlib/fs/fat.nu`
$ `stdlib/fs/fatfs.nu`
$ `stdlib/fs/fatfmt.nu`
$ `stdlib/net/socket.nu`
$ `stdlib/ext/mcp_tasks.nu`
$ `stdlib/ext/compress.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/metric.nu`
$ `stdlib/std/metric_read.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/thread.nu`

// `head`, `n` times `unit`, `tail`.
@ many s head s unit i n s tail → String {
    : String o ( string_from head )
    : ~ i k 0
    ~ < k n { ( string_push_str o unit ) = k + k 1 }
    ( string_push_str o tail )
    ^ o
}

@ name i k → String { : String o ( string_from `part-` ) ( string_push_int o + 1000000 k ) ^ o }

@ xml String t → i { ^ ?? ( xml_parse ( string_data t ) ) { T _ → 1 F _ → 0 } }

@ nested i n → String {
    : String o ( many `` `<e>` n `x` )
    ( string_push_str o ( string_data ( many `` `</e>` n `` ) ) )
    ^ o
}

@ archive i n → ( Vec u ) {
    : Zip z ( zip_new )
    : ( Vec u ) data ( bytes_from_str `x` )
    : ~ i k 0
    ~ < k n { ?? ( zip_add_stored z ( string_data ( name k ) ) data ) { T _ → {} F _ → {} } = k + k 1 }
    ^ ( zip_finish z )
}

@ zip_names i n → i {
    ^ ?? ( zip_open ( archive n ) ) {
        T a → {
            : ~ i found 0
            : ~ i k 0
            ~ < k n { ? == ( zip_find a ( string_data ( name k ) ) ) k { = found + found 1 } {} = k + k 1 }
            ? == found n 1 0
        }
        F _ → 0
    }
}

@ object i n → Json {
    : Json o ( json_obj_new )
    : ~ i k 0
    ~ < k n { : b _new ( json_obj_set o ( string_data ( name k ) ) ( json_int k ) ) = k + k 1 }
    ^ o
}

@ json_names i n → i {
    : Json o ( object n )
    : String text ( json_stringify o )
    ^ ?? ( json_parse ( string_data text ) ) {
        T back → {
            : ~ i found 0
            : ~ i k 0
            ~ < k n { ? ( json_obj_has back ( string_data ( name k ) ) ) { = found + found 1 } {} = k + k 1 }
            ? == found n 1 0
        }
        F _ → 0
    }
}

// `n` digits, no two runs of them alike.
@ digits i n i seed → String {
    : String o ( string_new )
    : ~ u64 x # u64 seed
    : ~ i k 0
    ~ < k n {
        = x + * x 6364136223846793005 1442695040888963407
        ( string_push_char o + 49 # i % >> x 33 9 )
        = k + k 1
    }
    ^ o
}

@ number i n i seed → BigInt {
    ^ ?? ( bigint_from_string ( string_data ( digits n seed ) ) ) { T x → x F _ → ( bigint_zero ) }
}

// a·b, and a·b / b with its remainder, for numbers of n digits.
@ products i n → i {
    : BigInt a ( number n 1 )
    : BigInt b ( number n 2 )
    : BigDivRem d ( bigint_divrem ( bigint_mul a b ) b )
    ^ ? & ( bigint_is_zero . d rem ) == 0 ( bigint_cmp . d quot a ) 1 0
}

// n digits read and written.
@ texts i n → i {
    : String t ( digits n 3 )
    ^ ?? ( bigint_from_string ( string_data t ) ) {
        T x → ? ( string_eq ( bigint_to_string x ) t ) 1 0
        F _ → 0
    }
}

// 1 with n zeros behind the point, dropped.
@ zeros i n → i { ^ ? == 0 ( dec_scale ( dec_normalize @ Decimal { ( bigint_pow10 n ) n } ) ) 1 0 }

@ machine i host → TcpStack {
    ^ ( tstack_new ( stack_new + 2199023255552 host ( ipv4_make 10 0 0 host ) ( ipv4_make 255 255 255 0 ) ( ipv4_make 10 0 0 254 ) ) host )
}

// The frames in `first`, from `a` to `b`, their answers, and so on to the last.
@ settle TcpStack a TcpStack b sink PktBuf first i now → v {
    : ~ PktBuf wire first
    : ~ b to_b T
    ~ > ( pktbuf_count wire ) 0 {
        : PktBuf back ( pktbuf_new )
        : ~ i k 0
        ~ < k ( pktbuf_count wire ) {
            : ( Vec u ) f ( vec_new [u] )
            ( pktbuf_copy_to f wire k )
            : TRx _r ? to_b ( tstack_rx b f now back ) ( tstack_rx a f now back )
            = k + k 1
        }
        = wire back
        = to_b ! to_b
    }
}

@ connections i n → i {
    : TcpStack a ( machine 1 )
    : TcpStack b ( machine 2 )
    : i door ( tstack_listen b ( ipv4_make 10 0 0 2 ) 80 16 )
    : ~ i now 1000
    : ~ i last 0
    : ~ i k 0
    ~ < k n {
        : PktBuf w ( pktbuf_new )
        = last ( tstack_connect a ( ipv4_make 10 0 0 2 ) 80 0 now w )
        ( settle a b w now )
        // (the first one waited for the address: its timer sends it)
        ? == k 0 { = now + now 2000 : PktBuf t ( pktbuf_new ) : i _t ( tstack_tick a now t ) ( settle a b t now ) } {}
        ? != ( tstack_accept b door ) k { ^ 0 } {}
        = k + k 1
    }
    : ( Vec u ) data ( bytes_from_str `hello` )
    = k 0
    ~ < k n {
        = now + now 1
        : PktBuf w ( pktbuf_new )
        : i _w ( tstack_write a last data 0 5 now w )
        ( settle a b w now )
        : PktBuf t ( pktbuf_new )
        : i _t ( tstack_tick b now t )
        ? != ( tstack_next_timeout b now ) -1 { ^ 0 } {}
        = k + k 1
    }
    : ( Vec u ) got ( vec_new [u] )
    ^ ? == ( tstack_read b last got * 5 n now ( pktbuf_new ) ) * 5 n 1 0
}

@ fat_path s prefix i k → String {
    : String o ( string_from `/dir/` )
    ( string_push_str o prefix )
    ( string_append o ( name k ) )
    ^ o
}

// n files made in a directory of a new volume, then `op` with each.
@ fat_files i n s op → i {
    : String img ?? ( fs_tempfile `` `scaling` ) { T p → p F _ → { ^ 0 } }
    ; { ?? ( file_delete ( string_data img ) ) { T _ → {} F _ → {} } }
    : i dev ( blkfile_create ( string_data img ) 16384 )
    ? ! & ( fat_format dev `SCALING` ) ( fat_mount dev T ) { ^ 0 } {}
    : ~ b ok == ( fatfs_mkdir `/dir` ) 0
    : ~ i k 0
    ~ < k n {
        : i h ( fatfs_open ( string_data ( fat_path `` k ) ) | | ( fo_rdwr ) ( fo_creat ) ( fo_excl ) )
        ? | < h 0 != ( fatfs_close h ) 0 { = ok F } {}
        = k + k 1
    }
    = k 0
    ? != 0 ( nurl_str_eq op `fat_lookups` ) {
        ~ < k n { ? ! ( fatfs_exists ( string_data ( fat_path `` k ) ) ) { = ok F } {} = k + k 1 }
    } {}
    ? != 0 ( nurl_str_eq op `fat_renames` ) {
        ~ < k n { ? != 0 ( fatfs_rename ( string_data ( fat_path `` k ) ) ( string_data ( fat_path `new ` k ) ) ) { = ok F } {} = k + k 1 }
        = k 0
        ~ < k n { ? != 0 ( fatfs_unlink ( string_data ( fat_path `new ` k ) ) ) { = ok F } {} = k + k 1 }
        ? != 0 ( fatfs_rmdir `/dir` ) { = ok F } {}
    } {}
    ? != 0 ( nurl_str_eq op `fat_listing` ) {
        // (mounted anew: the first reading of a directory there is)
        ( fat_unmount )
        = ok & ok ( fat_mount dev F )
        : i h ( fatfs_open `/dir` 0 )
        : String one ( string_new )
        ~ ( fatfs_readdir h one ) { = k + k 1 ( string_clear one ) }
        ? != k + n 2 { = ok F } {}
    } {}
    ( fat_unmount )
    ( blkfile_close dev )
    ^ ? ok 1 0
}

// n tasks with a TTL, each asked for by its id, as a client's poll does.
@ mcp_polls i n → i {
    : McpTaskStore store ( mcp_task_store_new )
    : ( Vec McpTask ) made ( vec_new [McpTask] )
    : ~ i k 0
    ~ < k n {
        ( vec_push [McpTask] made ( mcp_task_create store `tools/call` `t` ( json_obj_new ) + 60000 k 0 ) )
        = k + k 1
    }
    : ~ i found 0
    ~ t made {
        : Json params ( json_obj_new )
        ( json_obj_set params `taskId` ( json_str_lit ( mcp_task_id t ) ) )
        ? ( json_obj_has ( mcp_tasks_handle_get store ( json_int 1 ) params ) `result` ) { = found + found 1 } {}
    }
    ^ ? == found n 1 0
}

// n jobs of a node that owns every key: submitted, then each result taken. Once
// more, so that what the first round leaves behind would show.
@ job_rounds i n → i {
    : ( Vec u ) me ( bytes_from_str `a node` )
    : Ring ring ( ring_new )
    ( ring_add_member ring me 8 )
    : JobNode node ( job_node_new ( transport_none ) ring me 1 )
    ( job_register node 0 \ ( Vec u ) p → ( Vec u ) { ^ ( bytes_slice p 0 ( vec_len [u] p ) ) } )
    : ~ i taken 0
    : ~ i round 0
    ~ < round 2 {
        : ( Vec i ) ids ( vec_new [i] )
        : ~ i k 0
        ~ < k n { ( vec_push [i] ids ( job_submit node 0 me me ) ) = k + k 1 }
        ~ id ids {
            ? ( job_has node id ) { ?? ( job_await node id ) { T _ → { = taken + taken 1 } F → {} } } {}
        }
        = round + round 1
    }
    ^ ? == taken * 2 n 1 0
}

@ port_of TcpListener l → i {
    : String a ( tcp_local_addr l )
    : ~ i port 0
    : ~ i k 0
    ~ < k ( string_len a ) {
        : i ch ( string_get a k )
        = port ? == ch 58 0 ? && >= ch 48 <= ch 57 + * port 10 - ch 48 port
        = k + k 1
    }
    ^ port
}

// n fibers accept on one listener, and n connections come one after another.
@ accepts i n → i {
    ( runtime_init 1 )
    : TcpListener l ?? ( tcp_listen `127.0.0.1` 0 ) { T x → x F _ → { ^ 0 } }
    : i port ( port_of l )
    : Atomic taken ( atomic_new 0 )
    : ~ i k 0
    ~ < k n {
        ( spawn_owned \ → v {
            : ~ b open T
            ~ open {
                ?? ( tcp_accept_transport l ) { T c → { : i _t ( atomic_add taken 1 ) } F _ → { = open F } }
            }
        } )
        = k + k 1
    }
    ( spawn_owned \ → v {
        : ~ i j 0
        ~ < j n {
            ?? ( tcp_connect `127.0.0.1` port ) { T c → { ~ <= ( atomic_load taken ) j { ( sleep_ms 1 ) } } F _ → {} }
            = j + j 1
        }
        ( tcp_close_listener l )
    } )
    ( runtime_run )
    ( runtime_shutdown )
    ^ ? == ( atomic_load taken ) n 1 0
}

// Two sets of n elements merged into one, over the wire as well.
@ sets_merged i n → i {
    : OrSet a ( orset_new )
    : OrSet b ( orset_new )
    : ~ i k 0
    ~ < k n { ( orset_add a 1 * 2 k ) ( orset_add b 2 + 1 * 2 k ) = k + k 1 }
    ( orset_merge a b )
    ? ( orset_merge_bytes b ( orset_encode a ) ) {} { ^ 0 }
    ^ ? && == ( vec_len [i] ( orset_elems a ) ) * 2 n ( crdt_in_sync ( orset_encode a ) ( orset_encode b ) ) 1 0
}

@ set_history i n → i {
    : OrSet s ( orset_new )
    : ~ i k 0
    ~ < k n { ( orset_add s 1 5 ) ( orset_remove s 5 ) = k + k 1 }
    ^ ? ( orset_contains s 5 ) 0 1
}

@ key i k → ( Vec u ) { : ( Vec u ) v ( vec_new [u] ) ( bytes_push_u64_be v # u64 k ) ^ v }

@ ring_members i n → i {
    : Ring r ( ring_new )
    : ~ i k 0
    ~ < k n { ( ring_add_member r ( key k ) 8 ) = k + k 1 }
    ^ ?? ( ring_owner_pk r ( key 7 ) ) { T _ → ? == ( ring_point_count r ) * 8 n 1 0 F → 0 }
}

// n of each: replica identities, leases on resources and on one, a counter's
// replicas, a transport's peers, and jobs done.
@ cluster i n → i {
    : IdRegistry ids ( identity_new )
    : LeaseTable leases ( lease_new )
    : PNCounter c ( pncounter_new )
    : Transport t ( transport_none )
    : Ring r ( ring_new )
    ( ring_add_member r ( key 0 ) 4 )
    : JobNode node ( job_node_new t r ( key 0 ) 0 )
    ( job_register node 1 \ ( Vec u ) p → ( Vec u ) { ^ ( vec_clone [u] p ) } )
    : SecureNode sealed ?? ( securedgram_open `127.0.0.1` 0 @ CryptoKeypair { ( key 1 ) ( key 1 ) } ( key 1 ) ) { T s → s F _ → { ^ 0 } }
    : ~ i k 0
    ~ < k n {
        ? && == ( identity_of ids ( key k ) ) k ( identity_is_live ids k ) {} { ^ 0 }
        ? && ( lease_admit leases ( key k ) 1 k ) ( lease_admit leases ( key 0 ) 1 + n k ) {} { ^ 0 }
        ( pncounter_inc c k 1 )
        ( transport_add_peer t ( key k ) )
        ( securedgram_add_peer sealed ( key k ) `127.0.0.1` 9 )
        // (looked up, and refused: there is no session)
        ?? ( securedgram_send sealed ( key k ) ( key k ) ) { T _ → { ^ 0 } F _ → {} }
        ? ( job_has node ( job_submit node 1 ( key k ) ( key k ) ) ) {} { ^ 0 }
        = k + k 1
    }
    ^ ? == ( pncounter_value c ) n 1 0
}

// n sockets open: a datagram for each, and each closed and opened again.
@ sockets i n → i {
    : i lo ( ipv4_make 127 0 0 1 )
    : SockTab st ( sock_new ( tstack_new ( stack_new 2199023255553 lo ( ipv4_make 255 0 0 0 ) 0 ) 1 ) lo )
    ( sock_seed_self st 0 )
    ( sock_set_max_fds st 0 )
    : ~ i k 0
    ~ < k n { ? != ( sock_udp_bind st lo + 1000 k ) + 3 k { ^ 0 } {} = k + k 1 }
    : ( Vec u ) data ( bytes_from_str `hello` )
    : ~ i right 0
    = k 0
    ~ < k n {
        : i _s ( sock_udp_send_to st 3 lo + 1000 k data 0 5 0 )
        : i _l ( sock_loopback st 0 )
        = right + right ( sock_udp_recv_from st + 3 k ( vec_new [u] ) 100 )
        ? != ( sock_next_stirred st ) + 3 k { ^ 0 } {}
        ? != ( sock_next_stirred st ) -1 { ^ 0 } {}
        = k + k 1
    }
    = k 1
    ~ < k n {
        ( sock_close st + 3 k 0 )
        ? != ( sock_udp_bind st lo + 1000 k ) + 3 k { ^ 0 } {}
        = k + k 1
    }
    ^ ? && == right * 5 n == ( sock_open_count st ) n 1 0
}

// A name against a pattern of four stars that it does not match, and how much
// of a text a pattern takes from its front and its end.
@ globs i n → i {
    : String t ( many `` `a` n `` )
    : s d ( string_data t )
    ? ( fs_match `*a*a*a*b` d ) { ^ 0 } {}
    ? | != n ( fs_match_prefix `a*a` d T ) != 2 ( fs_match_prefix `a*a` d F ) { ^ 0 } {}
    ^ ? | != n ( fs_match_suffix `a*a` d T ) != 2 ( fs_match_suffix `a*a` d F ) 0 1
}

// The gauge's series at the first read, others at the second, all at the third:
// what a read has is looked up in what the one before had, and back.
@ observed i n → i {
    ( metric_collect_on \ Metric _m → MetricPlan { ^ @ MetricPlan { T * n 4 F ( vec_new [f] ) @ ?( Vec String ) { F } } } )
    : ( Locked i ) round ( locked_new [i] 0 )
    : Metric _g ( metric_observe_gauge 0 `depth` `` `` \ MetricObserver o → v {
        : i r ( locked_get [i] round )
        : ~ i k ? == r 1 / n 2 0
        : i end ? == r 0 / n 2 n
        ~ < k end {
            : ~ OtelAttrs a ( otel_attrs )
            ( otel_attr_int a `partition` k )
            ( metric_observe o k a )
            = k + k 1
        }
        ( locked_set [i] round + r 1 )
    } )
    : MetricReader reader ( metric_reader F F )
    : ~ i points 0
    : ~ i k 0
    ~ < k 3 {
        : ( Vec MetricShot ) shots ( metric_read reader )
        ~ shot shots { = points + points ( vec_len [MetricPoint] . shot points ) }
        = k + k 1
    }
    ^ ? == points * n 2 1 0
}

// A text that grows by n pieces, its end looked at after each.
@ suffixes i n → i {
    : String t ( string_new )
    : ~ i ends 0
    : ~ i k 0
    ~ < k n {
        ( string_push_str t ? == 0 % k 2 `even;` `odd;` )
        ? ( string_ends_with t `even;` ) { = ends + ends 1 } {}
        = k + k 1
    }
    ^ ? == ends / n 2 1 0
}

// One server-sent event of n lines.
@ event_lines i n → i {
    : String e ( many `` `data: x\n` n `` )
    : SseEvent ev ( sse_parse_frame ( string_data e ) - ( string_len e ) 1 )
    ^ ? == ( string_len . ev data ) - * 2 n 1 1 0
}

// n gzip members of one byte each, unpacked from one piece.
@ gzip_members i n → i {
    : ( Vec u ) one ?? ( gzip_compress ( bytes_from_str `x` ) ) { T v → v F _ → { ^ 0 } }
    : ( Vec u ) all ( vec_new [u] )
    : ~ i k 0
    ~ < k n { ( vec_extend [u] all ( vec_clone [u] one ) ) = k + k 1 }
    : ( Vec u ) out ( vec_new [u] )
    : ~ Gunzip z ( gunzip_init 0 )
    ?? ( gunzip_update z all out ) { T _ → {} F _ → { ^ 0 } }
    ?? ( gunzip_final z out ) { T _ → {} F _ → { ^ 0 } }
    ^ ? == ( vec_len [u] out ) n 1 0
}

@ main → i {
    : s op ( nurl_argv 1 )
    : i n ( nurl_str_to_int ( nurl_argv 2 ) )
    : ~ i ok 0
    ? != 0 ( nurl_str_eq op `xml_children` ) { = ok ( xml ( many `<r>` `<a>x</a>` n `</r>` ) ) } {}
    ? != 0 ( nurl_str_eq op `xml_attributes` ) { = ok ( xml ( many `<r` ` a="b"` n `/>` ) ) } {}
    ? != 0 ( nurl_str_eq op `xml_comments` ) { = ok ( xml ( many `<r>` `<a/><!-- c -->` n `</r>` ) ) } {}
    ? != 0 ( nurl_str_eq op `xml_references` ) { = ok ( xml ( many `<r>` `a &lt; b ` n `</r>` ) ) } {}
    ? != 0 ( nurl_str_eq op `xml_levels` ) { = ok ( xml ( nested n ) ) } {}
    ? != 0 ( nurl_str_eq op `path_segments` ) { = ok ? == ( string_len ( path_normalize ( string_data ( many `` `/ab` n `` ) ) ) ) * 3 n 1 0 } {}
    ? != 0 ( nurl_str_eq op `zip_names` ) { = ok ( zip_names n ) } {}
    ? != 0 ( nurl_str_eq op `json_names` ) { = ok ( json_names n ) } {}
    ? != 0 ( nurl_str_eq op `bigint_products` ) { = ok ( products n ) } {}
    ? != 0 ( nurl_str_eq op `bigint_texts` ) { = ok ( texts n ) } {}
    ? != 0 ( nurl_str_eq op `decimal_zeros` ) { = ok ( zeros n ) } {}
    ? != 0 ( nurl_str_eq op `tcp_connections` ) { = ok ( connections n ) } {}
    ? != 0 ( nurl_str_eq op `sets_merged` ) { = ok ( sets_merged n ) } {}
    ? != 0 ( nurl_str_eq op `set_history` ) { = ok ( set_history n ) } {}
    ? != 0 ( nurl_str_eq op `ring_members` ) { = ok ( ring_members n ) } {}
    ? != 0 ( nurl_str_eq op `cluster` ) { = ok ( cluster n ) } {}
    ? != 0 ( nurl_str_eq op `open_sockets` ) { = ok ( sockets n ) } {}
    ? != 0 ( nurl_str_eq op `mcp_polls` ) { = ok ( mcp_polls n ) } {}
    ? != 0 ( nurl_str_eq op `job_rounds` ) { = ok ( job_rounds n ) } {}
    ? != 0 ( nurl_str_eq op `accepts` ) { = ok ( accepts n ) } {}
    ? != 0 ( nurl_str_eq op `globs` ) { = ok ( globs n ) } {}
    ? != 0 ( nurl_str_eq op `suffixes` ) { = ok ( suffixes n ) } {}
    ? != 0 ( nurl_str_eq op `event_lines` ) { = ok ( event_lines n ) } {}
    ? != 0 ( nurl_str_eq op `observed` ) { = ok ( observed n ) } {}
    ? != 0 ( nurl_str_eq op `gzip_members` ) { = ok ( gzip_members n ) } {}
    ? ( string_starts_with ( string_from op ) `fat_` ) { = ok ( fat_files n op ) } {}
    ^ ? == ok 1 0 1
}
EOF
cc() { "$CLANG" -O1 -Wno-override-module "$@" 2> "$WORK/err" || { echo "library_scaling: the program does not build"; head -5 "$WORK/err"; exit 1; }; }
(cd "$WORK" && NURL_STDLIB="$ROOT" "$NURLC" ops.nu) > "$WORK/ops.ll" 2> "$WORK/err" || {
    echo "library_scaling: the program does not compile"; head -5 "$WORK/err"; exit 1
}
libs=(-lm -lpthread -ldl)
printf 'int main(void){return 0;}\n' > "$WORK/probe.c"
for f in "sqlite3 -lsqlite3" "pq -lpq"; do
    read -r feature lib <<< "$f"
    [ -f "$ROOT/stdlib/runtime.$feature" ] && "$CLANG" "$WORK/probe.c" "$lib" -o "$WORK/probe" > /dev/null 2>&1 && libs+=("$lib")
done
read -r -a flags < <(cat "$ROOT/stdlib/runtime.cflags" 2>/dev/null; echo)
cc -fsanitize-coverage=trace-pc -c "$WORK/ops.ll" -o "$WORK/ops.o"
cc -fno-builtin -c "$WORK/count.c" -o "$WORK/count.o"
cc "${flags[@]}" -c "$ROOT/stdlib/runtime.c" -o "$WORK/rt.o"
cc "$WORK/ops.o" "$WORK/count.o" "$WORK/rt.o" -o "$WORK/ops" "${libs[@]}"

# counts OP N: "<steps> <bytes> <comparisons> <bytes measured>", nothing when it
# fails. (Without ADX: that kernel is one instruction sequence to the counter,
# however long the row.)
counts() {
    rm -f "$WORK/count"
    COUNT_TO="$WORK/count" NURL_CPU_ADX=0 "$WORK/ops" "$1" "$2" || return
    cat "$WORK/count"
}

for spec in xml_children:1000:440 xml_attributes:1000:440 xml_comments:1000:440 xml_references:1000:440 \
            xml_levels:50:440 path_segments:1000:440 zip_names:500:440 json_names:500:440 \
            bigint_products:5000:1000 bigint_texts:5000:1000 decimal_zeros:5000:1000 \
            tcp_connections:400:440 sets_merged:500:560 set_history:500:440 ring_members:300:560 \
            cluster:500:440 open_sockets:500:440 \
            fat_creates:500:440 fat_lookups:500:440 fat_renames:500:440 \
            fat_listing:500:440 mcp_polls:500:440 job_rounds:500:440 accepts:100:440 globs:150:440 suffixes:500:440 event_lines:500:440 observed:250:440 gzip_members:500:440; do
    IFS=: read -r op n limit <<< "$spec"
    read -r s1 b1 c1 m1 <<< "$(counts "$op" "$n")"
    read -r s4 b4 c4 m4 <<< "$(counts "$op" $((4 * n)))"
    if ! [[ "${s1:-} ${b1:-} ${c1:-} ${m1:-} ${s4:-} ${b4:-} ${c4:-} ${m4:-}" =~ ^[0-9]+(\ [0-9]+){7}$ ]]; then
        bad "$op: n=$n and 4n" "wrong answer, or no count"
        continue
    fi
    worst=""
    for t in "steps:$s1:$s4" "bytes:$b1:$b4" "comparisons:$c1:$c4" "bytes measured:$m1:$m4"; do
        IFS=: read -r what one four <<< "$t"
        # (a count that is next to nothing at n says nothing about growth)
        [ "$one" -ge 200 ] || { [ "$four" -lt 2000 ] || worst="$worst $what $one → $four"; continue; }
        [ $((four * 100 / one)) -le "$limit" ] || worst="$worst $what $one → $four"
    done
    if [ "$s1" -lt 1000 ]; then bad "$op: n=$n" "$s1 steps: the counter does not see the library"
    elif [ -n "$worst" ]; then bad "$op: n=$n to 4n" "$worst"
    else note "$op: n=$n to 4n" "ok (steps $s1 → $s4, bytes $b1 → $b4, comparisons $c1 → $c4, measured $m1 → $m4)"; fi
done

[ "$fails" = 0 ] || { echo "library_scaling: $fails failure(s)"; exit 1; }
echo "library_scaling: ok"
