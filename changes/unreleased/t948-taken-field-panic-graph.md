### Fixed

- **A field taken from an `inout` parameter is refused only at a later call that may panic** (AGORA-948). Between `( take . h buf )` and the refill `= . h buf …`, every call of a function of the program or the library was refused, because such a call was taken for one that may unwind, decided on the spot. So this was refused although `next` is `^ + k 1`:

  ```
  : i got ( take . h buf )
  : i n ( next k )
  = . h buf ( vec_new [u] )
  ```

  The same held for a later call in the statement that took the field, `( add ( take . h buf ) ( next k ) )`. Only the statement's own refill call and its own taking call were asked of the module's panic graph (AGORA-939). Now every such report waits for that graph, behind the function the call names: it stands where that function may panic (itself, or through anything it calls, a destructor it runs or a closure it is handed), or is no function of the module, and is dropped where it cannot. A call through a closure value or a trait object names no function and is still refused at once. Programs that compiled before compile as before and pay nothing: a report is parked only where the old rule refused. New guards `inout_field_taken_then_a_call_that_cannot_panic_before_the_refill_runs_clean` and `inout_field_taken_beside_a_call_that_cannot_panic_in_one_statement_runs_clean`, and the refusal `inout_field_taken_then_a_call_that_may_panic_before_the_refill`.
- **A compile refused by a report that waited for the module's panic graph ends with the summary line** (AGORA-948). `error: compilation aborted — N borrow-checker violations (…)` was written before those reports were decided, so a compile they alone refused ended without it, and one refused by both counted only the first kind. The line is now written once, after they are in, with every violation counted.
