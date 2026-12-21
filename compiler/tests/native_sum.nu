// native_sum.nu — the sum 1..10 = 55, returned as the exit code.
//
// Build and run from the repository root:
//   ./nurl.sh compiler/tests/native_sum.nu      (.\nurl.bat on Windows)
//   echo $?                                      # → 55

@ sumto i n → i {
    : ~ i acc 0
    : ~ i k 1
    ~ <= k n {
        = acc + acc k
        = k + k 1
    }
    ^ acc
}

@ fib i n → i {
    ? <= n 1
    n
    + ( fib - n 1 ) ( fib - n 2 )
}

@ main → i {
    // sumto(10) = 55, fib(10) = 55 — molemmat antavat 55
    ^ ( sumto 10 )
}
