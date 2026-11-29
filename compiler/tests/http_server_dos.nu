// http_server_dos.nu — DoS connection-cap regression.
//
// Live: spin up a server with max_concurrent=2,
// max_per_ip=2. Open 4 concurrent TCP connections from python; the
// first 2 are accepted and receive a response, the last 2 hit the
// per-IP cap and are closed before the server speaks.
//
// Verification: count how many of the 4 conns receive any data on
// the read. accepted_count must equal 2 (cap value).
//
// The client opens all four connections, then waits (up to 3 s) until
// the server has closed the ones it turns away, and only then sends: a
// slot is given back only when a handler returns, and a handler needs a
// request, so every accept is decided while both slots are held. (With
// a thread per connection that connected and sent at once, a connection
// that a slow runner started more than the handler's 250 ms late found a
// slot given back and was served: accepted=3 on Windows CI.)
// requires: live fibers python3

$ `stdlib/std/net.nu`
$ `compiler/tests/loopback_client_mod.nu`
$ `stdlib/std/process.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/http_request.nu`
$ `stdlib/ext/http_response.nu`
$ `stdlib/ext/http_server.nu`

@ println_label s tag s value → v {
    ( nurl_print tag ) ( nurl_print `=` ) ( nurl_print value ) ( nurl_print `\n` )
}

@ dos_handler HttpRequest req → HttpResponse {
    // Sleep a moment so concurrent connections actually overlap.
    ( sleep_ms 250 )
    ^ ( response_text 200 `dos-ok` )
}

@ run_live_dos_test → v {
    : !TcpListener NetErr lr ( tcp_listen_with_backlog `127.0.0.1` 18793 16 )
    ?? lr {
        T listener → {
            : ( @ HttpResponse HttpRequest ) h \ HttpRequest req → HttpResponse { ^ ( dos_handler req ) }
            : DosLimits dl @ DosLimits { 2 2 }
            : HttpServer srv ( server_new_with_dos listener h dl )

            // Spawn a 3-worker pool so we can actually accept three
            // overlapping conns. The 4th is bounced by the per-IP cap.
            : ( @ v ) worker_fn \ → v {
                : !v NetErr r ( server_run_once srv )
                ?? r { T _ → {} F _ → {} }
            }
            // Spawn 4 acceptors (one per expected conn)
            : !Thread ThreadErr t1 ( thread_spawn worker_fn )
            : !Thread ThreadErr t2 ( thread_spawn worker_fn )
            : !Thread ThreadErr t3 ( thread_spawn worker_fn )
            : !Thread ThreadErr t4 ( thread_spawn worker_fn )

            ( sleep_ms 50 )

            // Fire 4 simultaneous HTTP/1.0 GETs via python; each conn
            // reports how many bytes it received (rejected conns get 0).
            // The client runs synchronously while the four acceptor threads
            // serve; an argument vector, no shell (agora #123).
            : String out ( py_run `import socket,threading,sys
results=[0]*4
socks=[None]*4
for i in range(4):
    try:
        s=socket.socket(); s.settimeout(2)
        s.connect(('127.0.0.1',18793))
        socks[i]=s
    except Exception:
        socks[i]=None
# wait until the server has decided every accept: the connections it
# turns away are closed at once (EOF), the ones it took wait for a request
import select,time
closed=[s is None for s in socks]
end=time.time()+3
while sum(closed)<2 and time.time()<end:
    live=[s for i,s in enumerate(socks) if not closed[i]]
    r,_,_=select.select(live,[],[],0.05)
    for s in r:
        i=socks.index(s)
        try:
            if s.recv(1,socket.MSG_PEEK)==b'': closed[i]=True
        except Exception:
            closed[i]=True
def go(i):
    s=socks[i]
    if s is None: return
    try:
        s.sendall(b'GET / HTTP/1.0\\r\\nHost: t\\r\\n\\r\\n')
        buf=b''
        while True:
            try:
                c=s.recv(4096)
            except Exception:
                break
            if not c: break
            buf+=c
        results[i]=len(buf)
    except Exception:
        results[i]=0
    try: s.close()
    except Exception: pass
ts=[threading.Thread(target=go,args=(i,)) for i in range(4)]
for t in ts: t.start()
for t in ts: t.join()
n_accepted = sum(1 for r in results if r>0)
n_rejected = sum(1 for r in results if r==0)
print(f'accepted={n_accepted}')
print(f'rejected={n_rejected}')
` `client_err` )
            ( nurl_print ( string_data out ) )

            : i _j1 ( thread_join_safe t1 )
            : i _j2 ( thread_join_safe t2 )
            : i _j3 ( thread_join_safe t3 )
            : i _j4 ( thread_join_safe t4 )
            ( server_stop srv )
        }
        F e → ( println_label `listen` ( net_err_name e ) )
    }
}

@ thread_join_safe ! Thread ThreadErr tr → i {
    ?? tr {
        T th → ( thread_join th )
        F _ → 0
    }
}

@ main → i {
    ( run_live_dos_test )
    ^ 0
}
