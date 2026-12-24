// otel/resource.nu — what produces the telemetry: this process, its host and
// its container, by the names of the semantic conventions.
//
// Nothing here is a secret a program was started with: not its arguments,
// not its environment. What the configuration names already is kept.

$ `stdlib/core/option.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/uuid.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/semconv.nu`
$ `stdlib/std/sysinfo.nu`

@ __put_known inout OtelAttrs a s key ? String value → v {
    ?? value {
        T v → { ? > ( string_len v ) 0 { ( otel_attr_str a key ( string_data v ) ) } {} }
        F → {}
    }
}

@ __file_text s path → ?String {
    ^ ?? ( read_file path ) { T t → @ ?String { T ( string_trim t ) } F _ → @ ?String { F } }
}

// 64 hexadecimal digits in a row in `line`, which is how container runtimes
// name a container.
@ otel_container_id s line → ?String {
    : ( Slice u ) v ( slice_of_str line )
    : ~ i run 0
    : ~ i k 0
    ~ <= k . v len {
        : i c ( slice_byte v k )
        ? | & >= c 48 <= c 57 & >= c 97 <= c 102 { = run + run 1 } {
            ? == run 64 { ^ @ ?String { T ( string_from_slice v - k 64 64 ) } } {}
            = run 0
        }
        = k + k 1
    }
    ^ @ ?String { F }
}

@ __first_container_id s path s mark → ?String {
    ?? ( __file_text path ) {
        T t → {
            : ( Vec String ) lines ( string_split t `\n` )
            ~ line lines {
                ? ( string_contains line mark ) {
                    : ?String id ( otel_container_id ( string_data line ) )
                    ? ( opt_is_some [String] id ) { ^ id } {}
                } {}
            }
        }
        F → {}
    }
    ^ @ ?String { F }
}

// The container this process runs in: its cgroup says, or, with version 2
// of them, the mount its runtime puts over /etc/hostname. (A machine's other
// mounts name the containers it runs.)
@ __container inout OtelAttrs a → v {
    : ?String group ( __first_container_id `/proc/self/cgroup` `/` )
    ? ( opt_is_some [String] group ) { ( __put_known a ATTR_CONTAINER_ID group ) } {
        ( __put_known a ATTR_CONTAINER_ID ( __first_container_id `/proc/self/mountinfo` ` /etc/hostname ` ) )
    }
}

// In a Kubernetes pod: its namespace as the service account names it, its
// name as its host name, and what the pod's own spec passes in.
@ __kubernetes inout OtelAttrs a → v {
    ? ! ( opt_is_some [String] ( env_get `KUBERNETES_SERVICE_HOST` ) ) { ^ } {}
    ( __put_known a ATTR_K8S_POD_NAME ( sys_hostname ) )
    ( __put_known a ATTR_K8S_NAMESPACE_NAME ( __file_text `/var/run/secrets/kubernetes.io/serviceaccount/namespace` ) )
    ( __put_known a ATTR_K8S_POD_NAME ( env_get `K8S_POD_NAME` ) )
    ( __put_known a ATTR_K8S_POD_UID ( env_get `K8S_POD_UID` ) )
    ( __put_known a ATTR_K8S_NAMESPACE_NAME ( env_get `K8S_NAMESPACE_NAME` ) )
    ( __put_known a ATTR_K8S_NODE_NAME ( env_get `K8S_NODE_NAME` ) )
    ( __put_known a ATTR_K8S_CONTAINER_NAME ( env_get `K8S_CONTAINER_NAME` ) )
}

@ __os_name → s {
    : i os ( sys_os )
    ^ ? == os 1 `linux` ? == os 2 `darwin` ? == os 3 `windows` ? == os 4 `freebsd` ``
}

// Everything known about the process, then `given` over it.
@ otel_resource OtelAttrs given → OtelAttrs {
    : ~ OtelAttrs a ( otel_attrs )
    : String exe ( path_basename ( string_data ( env_arg 0 ) ) )
    : String unnamed ( string_from `unknown_service` )
    ? > ( string_len exe ) 0 {
        ( string_push_char unnamed 58 )
        ( string_push_str unnamed ( string_data exe ) )
        ( otel_attr_str a ATTR_PROCESS_EXECUTABLE_NAME ( string_data exe ) )
    } {}
    ( otel_attr_str a ATTR_SERVICE_NAME ( string_data unnamed ) )
    ( otel_attr_str a ATTR_SERVICE_INSTANCE_ID ( string_data ( uuid_v4 ) ) )
    ( otel_attr_str a ATTR_TELEMETRY_SDK_NAME `opentelemetry` )
    ( otel_attr_str a ATTR_TELEMETRY_SDK_LANGUAGE `nurl` )
    ( otel_attr_str a ATTR_TELEMETRY_SDK_VERSION ( pkg_version ) )
    ( otel_attr_int a ATTR_PROCESS_PID ( sys_pid ) )
    ( otel_attr_str a ATTR_PROCESS_RUNTIME_NAME `nurl` )
    ( __put_known a ATTR_HOST_NAME ( sys_hostname ) )
    ( __put_known a ATTR_HOST_ARCH ( __host_arch ) )
    : s os ( __os_name )
    ? != 0 ( nurl_str_len os ) { ( otel_attr_str a ATTR_OS_TYPE os ) } {}
    ( __container a )
    ( __kubernetes a )
    ( _attrs_merge a given )
    ^ a
}

@ __host_arch → ?String {
    ^ ?? ( sys_uname_field 4 ) {
        T m → {
            ? != 0 ( nurl_str_eq ( string_data m ) `x86_64` ) { ^ @ ?String { T ( string_from `amd64` ) } } {}
            ? != 0 ( nurl_str_eq ( string_data m ) `aarch64` ) { ^ @ ?String { T ( string_from `arm64` ) } } {}
            @ ?String { T m }
        }
        F → @ ?String { F }
    }
}
