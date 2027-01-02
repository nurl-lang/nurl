# Changelog

## [0.33.48] — 2027-01-02

### Fixed

Broken LLVM of six kinds was `validated` (AGORA-2251, AGORA-2255):

- **A closure's environment that nobody lets go where a call panics**: one that a call made for an argument, or a name's, in no slot of the panic journal, or in one that says `null`, or there twice, or after its release. tv follows each environment that is the function's own, on every way from where it is made.
- **A name's closure whose mark does not say that it is the name's.**
- **A new value released in place of the old one it was put over.**
- **A field whose value a slot took, left as it was**: both had it.
- **An environment put into another one and let go by its own name, too.**
- **A call marked `tail` while the panic journal has a slot of the frame's**: LLVM drops the stores that only the journal reads.

A block of `nurl_alloc` that is never let go is still `validated`: raw memory is outside what tv says.

### Added

- **An environment in the panic journal that is the function's own** has an answer, where tv said that the model doesn't track the slot: about 60 more functions of 323 programs are `validated`.
- **`nurl_closure_adopt_in`** (AGORA-2255), the runtime's adopt for an environment that has an owner already, is known.

## [0.33.47] — 2027-01-02

### Fixed

- **A view of one field of a struct, read after another field changed, is proved** (AGORA-2256): `: s t ( string_data . p a )`, then `` ( string_push_str . p b `c` ) ``, then `( nurl_str_len t )` is a correct program, and certify refused it. What is lent of a struct that the function owns or changes is now of the field, by its path (`Rhs.field`, `Kind.fld`), also of a struct in a struct. A change of the field itself, of what holds it, or of the struct whole ends it as before.

### Changed

- A field is read in one step, `.field [true, false] 3`, where it was a chain of `.snd` and `.fst`. A bundle of a program with structs is made again.
- **A name for a field stays in the term beside a change of another field** (AGORA-2256): `: String n . p b`, and `` ( string_push_str . p a `x` ) `` while `n` is read. Such a function was assumed.

### Known limits

- A function that is handed the struct and changes one field of it ends what is lent of every field.

## [0.33.46] — 2027-01-02

### Added

- **A name for an owner's field is in the term** (AGORA-2252): `: ( Vec String ) l . b lines`, of a struct that is a parameter, a local or an element of a Vec. It is a borrow of the field, so a push through the name grows the field, and a name read after the struct or its Vec changed is refused. Every function with one was assumed. One whose name nurlc copies, where it is handed back, put into a literal, given to a `sink` parameter or captured, is assumed as before, and so is a name for a field that is an option, a function that changes another field of the struct after it made the name (AGORA-2256), and one that only clears, truncates, pops or stores numbers through a name for a field of a parameter.
- **A field of plain numbers is copied** (AGORA-2252): `: Mode m . cfg mode`, an enum of bare variants or a struct of numbers, where only a number itself was read out. Every function with one was assumed.

### Fixed

- **Text appended to a matched payload does not end its name** (AGORA-2167): `?? o { T r → { ( string_push_str r `bc` ) = n ( string_len r ) } … }` is a correct program, and certify refused it. An append, a clear, a reserve or a store through a name that is a borrow is a change through that name, as a `vec_push` is.

### Known limits

- An element read through such a name after a push through it is refused, as it is through the field's own path.

## [0.33.45] — 2027-01-01

### Changed

- Refuses a core IR of a format older than 7: it needs a nurlc that says `sharew`.
- **The kernel builds the term of a program with a function that hands back raw text out of a parameter** (AGORA-2267). The translator took such a function and `C.Elab` did not, so the whole term rested on the translator.

### Fixed

- **A number written where an `Arc` shares it** (AGORA-2245). The stub of `slice_put` changes nothing through a borrow, so a program that writes a number into an `Arc`'s payload while another thread reads it was accepted with `--core-only`, M.race assumed. nurlc says of such a function that it changes what threads share (`sharew=1`), through any calls, and it has neither a term nor a stub now. No certificate without `--core-only` was wrong by it: nurlc refuses the program.
- **A correct program was refused** (AGORA-2267) for a function whose raw text is its own on one path and a parameter's on another (`? > k 9 { ^ ( nurl_str_int k ) } {} ^ ( string_data … )`). Its callers hand it an owner cell now, as for a `String` answered so; nurlc says of such a function `retdyn=1`, `retost=1` and `lkind`.
- **A function that hands on lent text was refused if the one that lends it is defined below** (AGORA-2266): nurlc says `ret_unowned=1` of it in either order now.

## [0.33.44] — 2027-01-01

### Fixed

- **Correct programs were refused** (AGORA-2258), in three everyday shapes:
  - a closure that puts a value it captured into a struct (`\ → i { : Part p @ Part { 1 ag } … }`). nurlc copies the value there and the environment keeps its own; the term moved it.
  - a slice of one field read after a call that stores a number into another (`vec_put`, `vec_set`) of the struct it is handed. A number written over a number moves no buffer; that was known of a `Vec` parameter only (AGORA-2151), and not of a struct with one in a field.
  - a function that hands back raw text either as it was given or out of a struct with a share in it, a `HashMap` say.
- **`Cert.elab` was not tried** for a term with a result that may view what a share holds.

## [0.33.43] — 2027-01-01

### Added

- **A library handle whose state has a destructor of the program's own** (AGORA-2235): `( Arc S )`, `( Locked S )`, `S` with a `% Drop`. It is a share whose state the term does not show, as `( Arc State )` is. The destructor runs where the last share ends; a ledger row, `hidden-destructors`, says so and names it, and it is among the functions a run can enter. Such a type alone was the reason of more than 1,100 functions of eight packages to have no term, for two types of `gpu` and `gpukit`. Needs a nurlc that says `p` (docs/dev/CORE_IR.md); with an older one the type is refused as before.
- **`arc_clone` of an `Arc` whose state the term does not show** is a new share of it, where the function was refused ("of a payload the term cannot show").

### Fixed

- **`vterm` wrote a term that Lean then refused** for a program with a form the value layer has none for (a share, a closure, a `vec_free`). It says which, as `fmodel` does.

## [0.33.41] — 2027-01-01

### Fixed

- **What an assumed function changes through a slice is no longer lost** (AGORA-2264): `unsafe @ ch ( Slice ( Vec String ) ) ss → v { ( vec_clear [String] ( slice_at [( Vec String )] ss 0 ) ) }`. The slice is a view, and a signature that takes one says that nothing in it changes, so a caller could keep an element the call released. Such a function can not be assumed, as one that changes what an `Arc` shares can not. `slice_put` into a slice of Strings, Vecs or other owners is one: it releases the element it puts over.
- **Nor what a closure without a term does** (AGORA-2264). A closure that can be neither translated nor assumed is left out of the term, and the type of its callers' parameter then said that no closure of the type changes anything. A function that calls a closure of that type is left out with it, where the closure changes an argument it does not take `inout`, or leaves a value in one.

nurlc refuses the programs that show either, so no certificate was wrong by them; `certify --core-only` accepted some. CI now asks it of every hole probe nurlc rejects (`tests/coverage.sh rejected`).

## [0.33.40] — 2027-01-01

### Fixed

- **A loop's element given to an owner is copied** (AGORA-2259): `~ x a { ( vec_push [String] u x ) }`, and `@ Row { x 1 }` in such a loop, are correct programs, and certify refused them. nurlc gives the other Vec, or the struct, a copy of what `a` keeps, and the term gave it the element itself. It has the copy now, of text, a struct, an enum, a Vec in a Vec or a handle, pushed into a struct's field too, and by a second name for the element (`: String y x`). 0.33.39 refused packages/lua's `file:lines` for this, which was assumed before.

### Added

- **The Lean kernel builds the term of a loop over elements that own something** (AGORA-2259), where it built that of a loop over numbers: a Vec of structs, enums or handles, and a borrowed Vec of Strings or of Vecs. A certificate of a program with one trusted the translator for it.

## [0.33.39] — 2027-01-01

### Added

- **A Vec or a Box of options or results is in the term** (AGORA-2244): `( Vec ?String )`, `( Vec ! i String )`, `( Box ?P )`. Every function with such a value was assumed, and with it each that calls one. The type of an element was read off the Vec's mangled name, which for an option is no type; it is read off the type's own line now.
- **A copy of a value is in the term** (AGORA-2246): `( mem_dup x )` of text, a buffer, a struct, an enum, an option, a handle or a number, and nurlc's own copy at a `^` of what a call lent. Every function with one was assumed. A copy reads what it copies, so one of an element whose Vec was cleared is refused. Of raw text and of a slice, which `mem_dup` hands back as they are, of a closure, and of a type with a destructor, they are assumed as before.
- **Lent text needs no name to be read through a slice** (AGORA-2250): `: ( Slice u ) b ( slice_of_str ( string_data t ) )` and `: s w ( string_data ( vec_at [String] v k ) )` were assumed: the end of the statement was taken for the end of the text. It was the most common reason in packages/ and examples/, 259 functions, 224 of them in nurl-cert itself. Text that the temporary owns is as before.
- **An element of a Vec is taken apart by a `match` where it lies** (AGORA-2244): `?? ( vec_at [Node] v k ) { … }`, of an enum, an option or a result, bound to a name first or not. What the match binds is lent as the element is.
- **An element of a Vec is handed back** (AGORA-2244): `@ at ( Vec Cell ) v i k → Cell { ^ ( vec_at [Cell] v k ) }`, of a Vec in a field of a parameter too, and on one path where the others hand back a value of the function's own. In packages/lua one such function, `slot`, kept 140 others out of the term; 418 of its 735 functions are assumed now, of 500.
- **An element that owns something is stored over another** (AGORA-2244): `vec_set` and `vec_put` of a String, a struct, an enum, an option or a share, where only numbers had a term. Of a type with a destructor, of raw text, and of a payload that a match lends, they are assumed as before.
- **A lookup's element outlives a push** (AGORA-2244): what `@ get ( Vec V ) v i k → V { ? >= k ( vec_len [V] v ) { ^ @ V { Nil } } {} ^ ( vec_at [V] v k ) }` hands back was refused after a `vec_push` onto `v`. A push moves the buffer, and not what an element owns. A function that hands back an element on every path had this already.
- **A part of an option that a call lent, handed back from a match two deep, is assumed and not refused** (AGORA-2244), as it is from the first match. nurlc copies it there, and its core IR does not say so yet (AGORA-2249).

## [0.33.38] — 2027-01-01

### Added

- **SIMD vectors** (AGORA-2234). `v128`, `v256` and `v512` are values of numbers: made, joined, given to a name that changes, handed on and read out of, by any of the compiler's own operations on them but the loads and stores, which take a pointer. Of 24 packages some 630 functions had no term for that type alone, and the functions that call them none for theirs. A function that uses `slice_v128` and `slice_put_v128` is checked with those two assumed.

## [0.33.37] — 2027-01-01

### Fixed

- **A value of the function's own handed back where its summary says a borrow** (AGORA-2237) was `validated`: each caller is told that the result is not its own to release, so it is lost.

### Added

- **A value read out of a handle's memory and handed back as a borrow** (AGORA-2237), `@ mlkem_ek MlkemKeys h → ( Vec u ) { : *MlkemKeysImpl p ( __MlkemKeys_ptr h ) ^ . p ek }`, has an answer: the memory is reached through what the function is lent, and nothing is let go between the read and the return.
- **The registration of what has nothing to release** (AGORA-2238), in the panic journal, has an answer: the environment of a closure that captures nothing, the owner slot of a name that only views its closure, and the parameter of a destructor whose type has nothing else in it.
- **A name that takes over what a field it looks at had** (AGORA-2241), where the field is given another value: nurlc asks the name (`@__nurl_view_take`), and tv reads the question as the branches it stands for. TLS's handshake messages and `btree_set` are among them.

About 1,300 more functions of 323 programs are `validated`, and none less.

## [0.33.36] — 2027-01-01

### Changed

- **A program that nurlc refuses is not `accepted`** (AGORA-1983). certify judges the core IR, which a program has that nurlc refuses to compile, too, and said `accepted` of it where the checker takes its term, with no word that there is no binary. It is `unsupported` now, with nurlc's first error (exit 2). What the memory model does not say is thereby no hole in a certificate: that what an `Arc` shares may not be written, for one. verify refuses an accepted bundle without LLVM IR. `--core-only` judges the core IR alone, as before, for tests of the checker.

## [0.33.35] — 2027-01-01

### Added

- **A name that is a borrow on one path and a value of its own on another may be handed on** (AGORA-2233), where the function was assumed: back to the caller, to a `sink` parameter, into a Vec or a struct. The term hands on the owner beside the name where that holds a value, and a copy of what the name borrows where not, as nurlc does. The name may be given a value in a loop, and may be joined out of another such name, whose owner it shares.

### Fixed

- **A correct program was refused** (AGORA-2233) where such a name's value is changed through the name (`( string_push_str r … )`), or where the name is a parameter's payload or a value of its own in two joins, one in the other. The first is assumed now, by name, and the second checked.
- **`certify` took hours on enums of enums** (AGORA-2240). The translator writes a type in full and walked each way down for every variable of the type: a program of 43 lines, ten enums of eight variants in one another, did not come to an end. A struct or an enum of more than a million bytes is `unsupported` now, by name, which takes under a second there. Nothing is lost by it: at six such levels (5 MB) Lean gave up after 11 minutes, and five (0.7 MB) are checked as before.

## [0.33.33] — 2027-01-01

### Changed

- **A long function is translated in time proportional to its length** (AGORA-2073); it was its square, and for raw text joined out of literals more than its cube. One function of 2,000 `String` bindings: `translate` 6.75 → 0.05 s. One of 2,000 structs: `fmodel` 52.5 → 0.26 s. Forty lines of ``: s x ? … `x` `y` ``: 15,575 → 20 million instructions. Each question about a variable read all lines of its function, and each binding's term held a copy of the term of all that follows it. Now the lines that name a variable are listed once, what is asked of it again and again is worked out once, and a long term is written once. Every term, model and refusal is the same to the byte over the repository's 2,816 programs. tests/scaling.sh holds it, by counts of bytes asked for and strings compared.

## [0.33.32] — 2027-01-01

### Changed

- `tv` takes 1 % fewer instructions on the two largest programs: a word is looked for in a line where the line's kind, or a symbol in it, says that it can be there.

## [0.33.31] — 2026-12-31

### Added

- **A name that is a borrow on one path and a value of its own on another is checked** (AGORA-2201), where the function was assumed: `: String r ?? ( vec_get [String] v n ) { T x → x F → ( string_from `none` ) }`, the element or a value in its place, in a loop too; the element or a parameter; a JSON member or a default; and a `: ~` name given a value of its own in a block. The name has an owner beside it in the term, made fresh, and is a borrow always. It must be only read: one that is handed on, changed, or given an owner in a loop is assumed as before.

## [0.33.30] — 2026-12-31

### Fixed

- **What a slot had, used after it was let go** (AGORA-2221), could be `validated` in two forms: the slot's address given to a call after its release, and a value that has what was read out of the slot (`insertvalue`) given to one. On each way from a release, neither comes before another value is put in the slot.
- **Closures' environments that are never let go** (AGORA-2221): also one that a call or a closure gives, and one that a name takes out of memory.

## [0.33.28] — 2026-12-31

### Fixed

- **More closures' environments that are never let go** (AGORA-2221) could be `validated`: a copy that the function makes (`nurl_closure_own_copy`, `nurl_closure_clone`), one that a container took a copy of, one that a call gives, and one in a part of a slot where another closure is put.
- **A name of the reader's own** (AGORA-2221). Where paths meet only to return, and where a counted handle is kept in a slot, `tv` reads the function with registers of its own; one whose function has such a name already is left as it is.

## [0.33.27] — 2026-12-31

### Fixed

- **A correct program was refused** (AGORA-2169) where a closure that changes what it is run on (`( locked_with a \ ( Vec T ) w → v { ( vec_push w x ) } )`) is written in a function that has no term. What a closure's code does to its parameters is collected by its type, at the literals of the program, and that literal was not among them: the code's parameter was taken for one it only reads, and its own push refused. It has the modes its own summary says now. `nproxy` is accepted (705 functions, none refused, 305 assumed).

## [0.33.26] — 2026-12-31

### Fixed

- **A closure's environment let go twice, or used after** (AGORA-2218), where one register names it, could be `validated`; and so could one that a function makes for a call, and never lets go. Each way from the release, and from the making, is followed.
- **The block of a counted value never freed** (AGORA-2219) could be `validated` in `rcbox_release`, which lets a share go by the block's address. It is asked now what a handle's destructor is: each way through it takes the share off once, and where that was the last, moves the value out and frees the block once.
- **A name's closure whose environment is never let go** (AGORA-2221) could be `validated`: its owner mark was read by the release, and with none in sight nobody asked what it had said. Each way from where the mark is set comes to a release or a hand-over before the mark is cleared.

## [0.33.25] — 2026-12-31

### Fixed

- **Soundness: a write into a string literal** (AGORA-2212). Since 0.33.13 (AGORA-2136) the stub of `slice_put` says that it changes nothing through a borrow, for a number written over a number ends nothing. A program that wrote so into the text of a literal, which lies in memory that may not be written, was accepted with `slice_put` alone assumed. nurlc refuses such a program (AGORA-2111, AGORA-2155), and says of the function in the core IR what it refuses (`textw=1`): that function has neither a term nor a stub now, and the program no certificate. A write through a slice of a buffer is as it was. Found by the guard over the hole sweep.
- certify, translate and verify refuse a core IR below format 6, which does not say `textw`: this version needs the nurlc of a NURL after 0.109.0, and a bundle made before is made again.

## [0.33.24] — 2026-12-31

### Fixed

- **A value let go in its place in memory twice** (AGORA-2217). Before another value is put over one in memory, `tv` asked for the release of the old one, and not that there is only one: a second `@__nurl_rawdrop` of the place could be `validated`. What was let go there is neither let go nor read again before the next is put in.
- **A call's result that is let go on one way and not on another** (AGORA-2217) could be `validated`, for on the second no line named it. Each way from the call to the function's end, or round to the call again, is followed.

## [0.33.23] — 2026-12-31

### Fixed

- **A value that is lost where the panic journal has its slot** (AGORA-2211). With the only release of such a slot taken out of nurlc's LLVM, `tv` could still say `validated`: it took the slot for one of the copies that nurlc keeps for the journal, which own nothing. A slot is a copy's only where no line reads it and another line holds each value that is put in it.
- **An option's slot, a result's** (AGORA-2208) was no owner's, for its type was compared with its spaces. A second release of what was in one could be `validated`. Of 323 programs, eight functions lose an answer that they were given without this.

### Changed

- **A value taken out of memory whose place is left empty** (AGORA-2208), as `vec_pop` and `mem_take` do: the function's own from there, where the place is emptied, whole, with nothing called or stored in memory on the way. It is asked for in functions that have an answer, too; two that hand such a value on in a form `tv` does not follow have none now.
- Of 323 programs, 516 more functions are `validated`, and 10 fewer; `tv` takes 7 % fewer instructions on the two largest.

## [0.33.22] — 2026-12-31

### Changed

- **A counted handle's making** (AGORA-2206). `tv` had no answer for `shared_new`, `arc_new` and `rc_new`, which put a value in a new block and hand its address back. It now reads that the block is new and of its type's size, has one owner, takes the value once and in the place its destructor takes it from, that nothing is called on the way, and that the address goes nowhere but into the handle.
- **Two addresses that are one** (AGORA-2199). Where a part of a value is handed on under another name, nurlc leaves the value's drop flag to a comparison of the two addresses, and the function had no answer ("a drop flag given a computed value"). What each slot holds is followed over all paths, and where both addresses are read out of what one value was, the comparison is known, and with it the flag, and whether a copy is made (`@__nurl_cloneif_T`).
- **Paths that meet only to return** (AGORA-2199) need not hold the same in every slot: where that stops the walk, each is read with a return of its own.
- Of 323 programs, 1,387 more functions are `validated`, and none fewer; `tv` takes 2 % fewer instructions on the two largest.

## [0.33.21] — 2026-12-31

### Changed

- **A refusal says which function is refused** (AGORA-2135): `the verified checker refuses __host_say at src/board_cli.nu:172 (C.certOK2BA is false, proved by the kernel)`, where it was "the program", for one function of 718. Up to three are named, and counted from there. Lean's compiled code finds them, in the parts of a large program that failed; the kernel then proves the refusal of the first. In the manifest these functions are `refused` and the others `open`: every function of a refused program was `refused`. Where every function is accepted and the entry or a condition on the whole program is not, it is still "the program".
- Lean reads a large program's term in three quarters of the time (AGORA-2135): under the `kernel` profile no code is made of it. packages/RISC-V-emulator, 718 functions: 36 → 27 s in each run of Lean, and the check of its claims 342 → 314 s and 4.0 → 3.7 GB.

Requires NURL 0.107.1. (The versions from 0.33.17 on said 0.106.0, with which it does not compile.)

## [0.33.20] — 2026-12-31

### Fixed

- **A correct program was refused** (AGORA-2170) where a function that returns `s` hands back text of its own on some paths, joined there or a copy of text in an element, and a literal on the others. The term had the literal as a number and the copy as the view it is made of. nurlc says now of a function that each of its answers is its own or a literal (`ret_text=1` in the core IR), and the term has a fresh text for both. `grpc_header_value`, one of the functions `nproxy` is refused for, is accepted.

## [0.33.19] — 2026-12-31

### Fixed

- **Three edits that `tv` let through** (AGORA-2200), each of LLVM that nurlc does not write. An `if` that is made to go one way only no longer switches off the protection of a binding that is found by counting `if`s: the function keeps the answer it had. Between a closure's store over another and the release of the old one's environment nothing is called, another environment's release included, as a destructor may stop there. And the address of a value read in place is known by whatever name: out of a slot, out of memory, worked out again. None of 241,000 functions of 323 programs loses its answer.

## [0.33.18] — 2026-12-31

### Fixed

- **One function cost a program its certificate** (AGORA-2102, AGORA-2104) where a name in it is a borrow on some paths and an owner on others: `: ~ String body trimmed … = body inner` in a branch, or `?? ( json_obj_get p k ) { T v → v F _ → @ Json { JNull } }`. The checker's bindings are one or the other. The function has no term now and is assumed, by name in the certificate, and the rest of the program is checked. The payload of an option that a call lends on some calls, and that holds nothing on the others, was taken for the function's own. `mermaid-server`, `f5tts` and `anomaly` were refused for it.

## [0.33.17] — 2026-12-30

### Fixed

- **A value put into memory over one that nobody took out** (AGORA-2173) left that one to nobody, and the function was `validated`. In checked code, where nurlc takes the old one out first, it has no answer now, but into memory the function made. In `unsafe` code, which may fill memory it was handed empty, the verdict names the function under `assumed:`: 298 functions of 323 programs, most of them the library's, that write past the end of a `Vec` or fill a new block.

### Changed

- **A value read in place out of memory is a view of it** (AGORA-2164): `: Header h . data i`, or each element of a `~ row rows` loop. The slot it is put in has no drop flag, and the walk took it for an owner that leaks. It is a view where the value stays in its place and is only read: the place is not written, emptied by another address or given to a call, no memory is freed that nothing in the function follows, and no function takes the value over.
- **A value put into memory where another was taken out is followed** (AGORA-2172): `= . p f v` through a pointer, and `mem_replace`. The old value, loaded whole from the place, is a new value of the function's, to release or hand on; the new one goes with the place. The two addresses are compared by how they are worked out, and between the two there is no call but the old value's own release, where that cannot stop half way, and nothing is stored in memory.
- **`tv` takes a third less memory** on the largest programs (136 to 93 MB for one of 298,000 lines of core IR), and no more time than 0.33.13: what asks which functions may stop reads the calls of the core IR, and no longer keeps the rest.
- **An answer that is always yes** (AGORA-2177): a function that tells its caller at run time who owns its result (`@__nurl_hown_pub`), and tells it `true` before each of its returns, is one whose result is the caller's, where the caller asks right after the call. Its flag had "a computed value", and the caller no answer. And `xor i1 %f, false`, which nurlc writes where a flag stays as it is, is the flag %f.
- **A flag joined with its value** (AGORA-2177): `: T v ?? x { T a → a  F _ → ( fresh ) }` binds one arm's value or the other's, and nurlc joins its drop flag with it. The flag had "a computed value" and the function no answer. What it holds is followed over all paths now, the way that no tag takes is left out, and where the flag is true whichever way a run comes, the value is the function's own.
- Together, of 323 programs, 2,524 more functions are `validated`, in no more time. 7 closures that were have no answer now: each puts a closure over another whose release goes by a mark known at run time (AGORA-2173).

## [0.33.16] — 2026-12-30

### Fixed

- **A correct program was refused** (AGORA-2171) where a function hands a closure it was handed to `recover`. A library function that takes a closure and calls none was taken for one that keeps it, and a closure that is kept must be one a thread could take. `recover` has the runtime run it, at once. What a library function does with a closure is read off its summary now: `invoke_only`, which nurlc writes for `recover` too.

## [0.33.14] — 2026-12-30

### Fixed

- **A correct program was refused** (AGORA-2168) where a function with a result ends in a loop that only a `^` leaves (`~ T { … ? done { ^ k } {} … }`). The checker took what follows the loop for a place that a run comes to, with no result set. The term has a panic there now, after the loop, and the checker takes the end of code that cannot go on to be where the `^` left. No rule of A2 changed.

## [0.33.13] — 2026-12-30

### Fixed

- **A correct program was refused** (AGORA-2136) where a value that holds a slice, a bit reader say, is handed to a function that writes numbers through another slice with `slice_put`. The stub of `slice_put` said that it changes something through a borrow, and a function that calls one that does takes no value that holds a view. A number written over a number ends nothing, and the stub says so now. The term does not show that write, so in such a program the element of a loop is any number, as one read out of a `Vec` is. `image` was refused for it.
- **A correct program was refused** (AGORA-2151) where one `Vec` of numbers is handed twice to a function that only writes numbers in it (`copy v 4 v 0`, with `vec_put`). A parameter that a function changes at all was one that may end whatever views it. Where every line that changes it writes a number over a number (`vec_put`, `vec_set`, or a call of a function that does no more), it is read only now, as A2 sees it: the buffer neither moves nor ends. One that a line grows or cuts is as before. `objdet` and `video` were refused for it.
- **A correct program was refused** (AGORA-2154) where a function hands back an element of a `Vec` in a field of its struct parameter (`^ ( vec_get . t segs k )`). It lies inside the elements, and the signature says so now where the struct names the element's type nowhere else.

## [0.33.11] — 2026-12-30

### Changed

- **The destructor of a counted handle is followed** (AGORA-2156): `Shared_drop__T`, `Arc_drop__T`, `Box_drop__T`. It takes the handle's one pointer for a number, which the walk of owners does not follow, so the handle was a value that leaks. Every path of the function that lets the block go is read by itself now: the share goes once, or there is no block; the last one moves each owner out of the block, frees it once and names it no more; one that is not the last touches nothing; and nothing that may panic runs while a share is owed. Of 323 programs, 2,149 more functions are `validated`, and none fewer; and the releases in `rcbox_release__T` are no longer among the `assumed:` ones.

## [0.33.10] — 2026-12-30

### Fixed

- **Soundness: an `unreachable` that a run can come to** (AGORA-2140). A block that ends in one was taken to end the run, so a function whose panic was taken out in front of it was `validated`, though LLVM may continue such a run as it likes. Each is asked for its reason now: a call that does not return is in front of it (the runtime's, or a function of the module whose every run ends in one), a branch on a constant leads elsewhere, or every value of the tag was asked for on the way there. No function that nurlc wrote loses its answer.
- **Soundness: a release of memory nothing in the function follows** (AGORA-2139): `nurl_free` of an address made of a number, or read out of memory that is no slot of it, was in no graph and nothing was said of it. In checked code, where nurlc writes none, it has no answer now. In `unsafe` code, whose author answers for it, `tv` says so: `assumed: 7 releases of memory nothing here follows, in unsafe code: functions 5`, and `-v` names each function.

## [0.33.9] — 2026-12-30

### Changed

- **A refusal is proved of the functions that are refused, not of the whole program** (AGORA-2106). A large program's verdict is stated in parts, so that the kernel lets go of one before the next; that the checker refuses it was one theorem about all of it, and took packages/RISC-V-emulator, 718 functions, to 9.2 GB (13.8 with 0.30.0, where the run ended in an error). It takes 1.4 GB and 17 s, a fifth of the time, and the package has its answer on a machine of 16 GB: refused. New: `formal/C/Refuse.lean`.
- **A check that was killed is undecided** (AGORA-2106): `undecided: signal 9 stopped Lean before it had checked the program`, exit 4, and a bundle that was there stays. It was an error with no reason in it, exit 1.

## [0.33.8] — 2026-12-30

### Fixed

- **Soundness: a call's result that a slot took over, used by its register after** (AGORA-2134). The register was a value of its own to the walk, so a function that released it by the register and by the slot, gave it to a second slot, or read it by the register once the slot had released it was `validated`. The register now names the slot's value: each of them is refused. nurlc writes none of them.
- A struct literal with a call's new result in it, handed to nobody by the return, has no answer (AGORA-2134): the result was the literal's, the literal nobody's, and the leak was `validated`.
- A release of a constant's address (`nurl_free` of a text written in the program) has no answer (AGORA-2134): it was no release the walk knew, and `validated`.

### Changed

- **The panic journal's own copy of a value, where nobody reads the journal** (AGORA-2130): in a function that runs under no `recover`, a slot that only the journal is given is no slot of its graph. Of 323 programs, 546 more functions are `validated`, and none fewer.
- **A destructor of the program's own (`% Drop`) that a panic may leave is followed** (AGORA-2137): its parameter is in the panic journal with the release of its parts, `@__jglue_T`, since the destructor has run. `tv` reads it there, off its body, and refuses `@__jdrop_T`, which would run the destructor again. Of 323 programs, 240 more functions are `validated`, and none fewer.
- A slot that holds an option or a result is known by its journal helper's name for it (`@__jdrop___opt.T`); a slot's flag that only the journal is told of, in a function that runs under no `recover`, is no reason to refuse it; and a release of a value's parts, or a take out of a `Vec`, whose constant flag makes it nothing is read as nothing. 156 more functions.
- The reason "read or written in part" names the slot it is about.

## [0.33.7] — 2026-12-30

### Fixed

- **A correct program was refused** (AGORA-2101) where a function hands an element of a parameter, `vec_get`'s or `vec_at`'s, to one that changes it. An assumed function's stub said of such a result that it is the `Vec` or a view of its buffer. It is neither, by its type: it lies inside the elements, and the stub says so now. And the parameter is `inout .drop` in the function that hands a part of it on, and in its callers, where nurlc's summary says only that an element's buffer may move. `nurlbox` was refused for it.

### Known remaining

- Text appended to an element, `( string_push_str x … )`, ends the name `x` itself: the append goes through a borrow of it.

## [0.33.6] — 2026-12-30

### Fixed

- A slot left in the panic journal at a return has no answer, whatever it holds (AGORA-2130): of one that held a view, its flag down, the journal was not read, and a function that left it there was `validated`. A later panic would have read it in a frame that is gone. nurlc writes none.

### Changed

- **A binding whose value always moves out, in the panic journal, is followed** (AGORA-2130): `: ( Vec i ) out ( vec_new [i] ) … ^ out` with a call between that may panic. It has no drop flag, and is always owned till it is handed on. Of 323 programs, 1,599 more functions are `validated`, and none fewer.

## [0.33.5] — 2026-12-30

### Fixed

- **A correct program was refused** (AGORA-2105) where a number is written into a `Vec` of numbers while a slice over it is in use, `( vec_put [f] d k x )` in a loop that reads the slice on. A2 gave the write the effect of dropping an element, which ends every view. It ends none now: the buffer stays where it is, and nothing is released. The proof of that is new (`MInv.sim`, `formal/A2/NumEq.lean`); no theorem's statement changes. A set of an element that owns, or that is a view, ends what it ended.

### Known remaining

- A slice does not outlive a call that writes the number: a function that does so takes the `Vec` `inout .drop`, and its caller ends its views.

## [0.33.4] — 2026-12-30

### Changed

- **A field read out of a call's result, and the rest released, is followed** (AGORA-1534): the field is what the call made for the function, and the rest is gone, once. Where the result is only lent, `drop__T.but<k>.if(i1 false, …)` releases nothing and is read so. Of 323 programs, 51 more functions are `validated`. Where a destructor among the rest may panic there is no answer yet.

## [0.33.3] — 2026-12-30

### Fixed

- **A correct function was a mismatch** where a new value is lent to a call inside an option, `( start @ ?Mark { T ( mark_share m ) } ups dns )`: the option was counted as one more owner of it, that no journal held. The value is the owner, and is let go of after the call by its own name (`gpu_xfer_after`, in nurllama).

## [0.33.2] — 2026-12-30

### Fixed

- **An owner that a function takes (`sink`) is its own from the start** (AGORA-2112), as in the model. It was met where a line first named it: a function in which none did was `validated`, though it leaked what it was given on every call. nurlc writes no such function; no program of the tree loses its answer.
- **A buffer released and handed back under another type's name was `validated`**: `String` and `( Vec u8 )` are made of each other by the pointer alone, and what came of it was taken for a value of its own. It is the value in the slot, and followed as that; made in any other way of an owner's memory, there is no answer. nurlc writes no such release.
- A conditional copy that copies nothing cannot panic: a value taken out of an option and pushed was a mismatch where its type's copy may (`__pfunc_for` in nwasm).
- **A helper that its callers know by its name has the body that name stands for** (AGORA-2107), or no answer. `__nurl_cloneif_T`, `__nurl_cloneptr_T`, `__nurl_clear_if`, `__nurl_hown_pub` and their like were walked as functions with no summary, and one that did something else was `validated`: a conditional copy that handed its argument back, say. The methods that copy a closure's environment were too: each capture's copy goes to its own place, once, and what the environment's destructor releases is copied, or given away by the mark that is its own. nurlc writes all of these right: of 323 programs none loses its answer. `tools/ncore/tv/break_helpers.py` breaks each helper of a module in turn.
- A slice made of a place in a new block, and one whose element's place is used for more than a store (freed, say), have no answer (AGORA-2059); nurlc writes neither.
- A module that defines a function that the reading knows as the runtime's (`nurl_malloc`, `nurl_vec_clone`, the panic journal's …) has no answer; nurlc writes none.
- **A copy made part by part keeps each part for its release where a later one may panic** (AGORA-2055), or has no answer. That was asked of a closure's environment alone; of a struct, a copy whose registration in the panic journal was gone, or whose flag was never raised, or written over, was `validated`.

### Changed

- `string_from`, `string_new` and the other functions of std's that make a `String` of a buffer, or lend it as one, have an answer: 831 more functions of 323 programs, and none fewer.
- **The copy of an enum is followed, of one that holds others of its own type too** (AGORA-2051): `Json` and all that holds one, a tree. Each variant copies the payloads that it owns, each in its place, as the core IR says what it owns. So is a copy of a closure in a field and of a `Vec` of options, and a conditional copy of any value whose copy is. Of 323 programs, 1,248 more functions are `validated` than in 0.30.3, and none fewer.
- **The copy of an owned slice of owners is followed** (AGORA-2051), `[String` or `[Json`: a loop that puts each element's copy in its place, with what is made so far in the panic journal where an element's copy may panic. So is the copy of a struct with a text (`s`) that it views, and of a `Vec` of over-aligned elements. Every copy that nurlc makes has an answer now in each of the programs among the 323; four modules compiled on their own, with no `main`, have copies with none.

## [0.33.1] — 2026-12-30

### Fixed

- **A correct program was refused** (AGORA-2103) where a function hands a parameter on to one that takes more of it than the summaries say: to an assumed function, whose stub says the most, or to one that grows it under another name, `: ~ more v`. Where the summary says that only an element's buffer may move (`ireallocs`), the function's own mode was `inout .dropIn`, and a parameter held so cannot be handed to one that asks for `inout .drop`. It is now `inout .drop` there, and so are its callers' that hand theirs on. Only programs that had no certificate change. `nurldb`'s `__agg_add` was one.

## [0.33.0] — 2026-12-30

Requires NURL 0.106.0.

### Added

- **A function that says at run time who owns its result is read with what it says** (AGORA-1970). A function whose result is its caller's on some calls and lent on others publishes which (`@__nurl_hown_pub`), and its callers release the result or not by that. `tv` had no answer for any of them, and took their word for it where they are called. Now each return is read with its answer: a result said to be the caller's is handed over there, one said to be lent is read and stays, so a wrong answer is a leak or a second owner, which the kernel refutes. An answer that is a drop flag's is the model's `clr`. One that is given under another function's key, not given on some way out, or given before another call that may overwrite it, has no answer.
  - It finds a leak in what nurlc made (AGORA-2023): `^ @ D { y 3 }` over a text that was copied, said to be lent.
  - `vec_get` of any type, `pick`-like functions, and every reader of an element (`vec_at`, `box_get`, `box_clone`) are `validated`: what is read out of the memory that a borrowed parameter holds is a part of that parameter.
- `formal/CLAIM.md` asks no more that such a callee tell the truth where it is `validated` itself.

### Changed

- A line's registers are read where they lie, not out of a copy of the line.

### Fixed

- **The question a caller asks of who owns a result (`@__nurl_ret_own`) is taken for one only where the module's helper is the one nurlc writes**: a caller was `validated` over a helper that turned the answer round. The same holds of `@__nurl_hown_pub`.

## [0.32.0] — 2026-12-30

### Fixed

- **A correct program was refused** (AGORA-2038) where a closure gives a binding it captures a new value, `\ → v { = out ( txt ) }`, and is called more than once, or in a loop. The closure's package names the binding, and the first call, which replaces what the binding holds, ended the package with every other view of it. Where a function does nothing with such a closure but call it, its variable holds the environment, and each call is a call of the closure's code on the environment, the arguments and the captured bindings: what a call through the package runs (`Step.callc`). A view of the old value is still ended by the call. The stub of an assumed function names the closure's code for such a call, as its term would. Both the translator and the kernel's own (`C.Elab`) do so.

### Known remaining

- Such a closure handed to a function, or captured by another closure, has no proof yet: a function handed it cannot say what the call replaces (`NoRepl`).

## [0.30.3] — 2026-12-30

### Changed

- **One more owner of a shared state is followed, whatever the state holds** (AGORA-2051). Where a state may hold a view, a closure's or a `dyn` object's, the core IR says of `shared_clone`, `arc_clone` or a type's `_share` that the result holds what the parameter views (`rviews=:%0`). `tv` took that for a borrow of the parameter, and had no answer on the function that hands the result on. It is a value of the caller's own. Of 323 programs, 611 more functions are `validated`, and none loses its answer.

### Fixed

- **An owned slice literal is followed from where it is made** (AGORA-2059). `[i | a b]` made for a call was met at its release alone: with no release, or one on one way of two, the function was `validated` though the block leaked. And with the literal in the panic journal over the join of a later argument's two ways, a right release was a mismatch, as in packages/nurllama. It is read as the result of a call that makes one now. Of 323 programs no function loses its answer.
- What nurlc does not write in the copy of a closure's environment is refused there too
  (AGORA-2055): a copy kept in its register while the next is made, a constant put over one
  the journal holds, an address whose index has another width.
- A slice of a new block that is not made as nurlc writes a literal has no answer (AGORA-2059):
  two slices of one block were both released, and the second release was passed over. The copy
  of an owned slice of numbers is read line for line.
- A module that calls a function by a name of the checker's own, `@__tv.…`, has no answer there
  (AGORA-2059); nurlc writes none.

## [0.30.2] — 2026-12-30

### Changed

- **`tv` reads the copies nurlc writes now** (AGORA-2055): what such a copy has made is in the panic journal where the copy of a later part may panic. The captures of a new environment are held each in its place, by the release of its own type, till the last is copied; a `Vec` by the runtime, `nurl_vec_clone_held`, which is given the release of a `Vec` of that type. A copy with a registration left in it is read under the journal. The 26 functions that 0.29.3 gave no answer have one. Of 323 programs compiled by the compiler of this change, 215,261 functions are `validated`, where 214,939 were before both; one is not any more, the copy of a slice of closures.

### Fixed

- **The release of an owned slice panics where that of its elements may, and not elsewhere** (AGORA-2055): the function that `nurl_slice_drop_dtor` is handed was not read, so a right destructor of a struct with a slice in it was a mismatch.
- The changelog of 0.29.3 did not say it: the raw text that a `dyn` method, or any call through a value, hands back is not followed (AGORA-2043).

## [0.30.1] — 2026-12-30

Requires NURL 0.106.0.

### Performance

- **`fmodel` writes the tactics of the equations only before an equation** (AGORA-2063), and imports Lean's elaborator only there. Lean compiled them for three seconds in each file and checked the model in a quarter of one: a program with no equation of its own is checked in 0.25 s, 3.3 s before. What is proved is the same.

### Changed

- `tests/nurl-cert_test.sh` runs a part of its sections with `CERT_PART=A`, `B` or `C` (AGORA-2063).

## [0.30.0] — 2026-12-29

A bundle of 0.29.0 to 0.29.3 verifies against the `formal/` it was made with. To check a program against this release's, certify it again.

### Added

- **A slice of numbers in an option or a result** (AGORA-1625): `^ @ ? [i { T [i | n 7] }` had no term, nor had what calls or matches it. The slice moves into the option, a `match` lends it out, to be read, looped over and handed on, and the option's drop releases it.
- **A slice of numbers that is owned on some calls and lent on others** (AGORA-1625): `@ pick b c [i a → [i { ? c { ^ a } {} ^ [i | 7 8] }` had no term, nor had what calls it. The slice of its own goes into a cell of the caller's, whose end is nurlc's release, as a `String`'s and a `Vec`'s did.
- **Such an answer handed on** (AGORA-1625): `^ ( pick c a )`, of a slice, a `String` or a `Vec`, had no term. The call gets the function's own cell. So is a fresh value handed back by a name.
- **The kernel makes these terms itself** (`C.Elab`): a program with a function that answers per call had to trust the translator for its whole term.
- **Structs, enums and options owned on some calls and lent on others** (AGORA-2030), as a `String` and a `Vec` were; and the function may lend a payload that a `match` lends it: `?? ( json_obj_get o key ) { T v → { ^ v } … } ^ ( json_null )`.

### Fixed

- **A program that nurlc refuses was proved** (AGORA-2016). `: ~ String t s` followed by `( eat t )`, `eat` taking its parameter over: `t` is a borrow of `s`, which still releases the value, and nurlc refuses the call. The term gave `s` itself away, so `M.safe` was `proved` for code that would release it twice. So it was for a second name of a parameter, and for `: ~ String t ? c a b`. A function with such a call has no term now. nurlc refuses every program of these shapes that we tried.
- **Two shapes of correct programs were refused** (AGORA-2030), `packages/agora` for both. A function as above: the core IR did not say that it answers per call, which the compiled code does. And raw text out of a temporary made in an arm, `( string_from ? c ( string_data ( name n ) ) `` )`: the term ended the temporary with the arm, nurlc with the statement.
- **A literal handed back by a function that answers per call** (AGORA-2030) is a lend where nurlc marks its parts lent, `^ @ Pair { a b }` of two parameters, and the function's own where it is not marked, `^ @ Pair { ( mk ) ( mk ) }`; such a function had no term.
- **The numbers of a `[u64` or an `[i32` that a struct holds** (AGORA-1625) have their own type in the values layer: `> . . o items 0 k` had no term there. The core IR names an unsigned element in a field's slice type now, as in a variable's.
- **A slice handed on many times over** took the translator time that grew with every path: four functions of forty calls each, 94 seconds. Each function is asked once: under 10 milliseconds. The same for what a call lends, handed to a call again and again.
- **A slice of `i8` in a result** (AGORA-1625) was read as raw text there, and its function had no term; in an option it had one.

### Changed

- **The kernel makes a term with a little less work** (AGORA-1407): the walk that looks for a payload read after its value was named collects no names until there is such a read. For `examples/find.nu`, 1 % fewer steps and 4 MB less memory than 0.29.3, the new cases included.

### Known remaining

- A slice that a returned struct or option borrows has no term yet, nor has an answer per call that a caller keeps in a binding it changes, a struct or a `Vec`: such a function is named as not translated.

## [0.29.3] — 2026-12-29

### Fixed

- **A raw text that stays in the register of the call that made it** (AGORA-2043) is released once on each way out, and read no more after that. One that is only read, that one way out alone releases, or that a loop makes again before it is released, leaks; so does one in hand where a call panics under a `recover`, which no slot of the journal holds; one released twice, or read after its release, is freed memory. All were `validated`: `tv` followed such a text only from where a slot or a callee took it, and a `nurl_free` of the register was neither. A line that writes through the text, or makes another name of a place in it, does not take it. No function of 323 programs has one, and none loses its answer.
- **A clone helper that hands back what it is given** (AGORA-2051) has no answer. It was `validated`. No caller took its result for a new value: a clone is one only where its body is seen to make it (AGORA-1110).
- **New values in a literal that no slot of the journal holds, where a call panics under a `recover`** (AGORA-2051), have no answer: they leak. nurlc writes that in the copy of a struct whose later field makes its copy by code that may panic (AGORA-2055). So have the copies the runtime makes, of a closure's environment and of a `Vec`, where that of a capture or an element may panic: 26 functions of 3 programs, `validated` before. Clones are read under the journal where a `recover` may reach them.

### Added

- **5,072 more functions of 323 programs are `validated`** (AGORA-2051): 209,696 → 214,742, the 26 above taken off. They are the clones nurlc writes, `__nurl_clone_String`, of a `Vec`, of a struct. Their bodies were read already, for their callers; the walk of the helper itself did not know what that found. A clone of an option, or of a value that is one thing or another, is read now too: what is there is copied, and what is not owns nothing.

## [0.29.2] — 2026-12-29

### Fixed

- **A raw text made for a function and released by nobody** (AGORA-2036) has no answer: one that a call says is its caller's (`ret_owned=str`), put into a slot that nothing releases, or read by nothing; and one that a function takes over (`sink`) and puts into such a slot. They were `validated`, and they leak. No function of 323 programs has one.

### Added

- **15,826 more functions of 323 programs with a `recover` are `validated`, and none fewer** (AGORA-2036): 193,870 → 209,696.
  - A release of raw text by value (`__dropifv_rawstr`) that nothing calls makes raw text no owner. nurlc asks for that helper before it knows that a call needs one, and in the 57 programs that had it every raw pointer was read as one that may own.
  - A raw text's slot, which nurlc clears with `null` before its first value, is read as empty until then, and as one that borrows where all it is given after is borrowed.
- **A raw text that a closure hands back, kept where nothing owns it** (AGORA-2044), as `vec_map`, `iter_map` and the `_clone_with` functions keep one. nurlc now writes a constant that says no closure which gets there makes its text, and `tv` takes it where the code of every closure of that type says the same. Elsewhere the function has no answer; one that asks at run time and drops the answer is a mismatch. The view given to `iter_map`, `res_map_err`, `box_clone_with` or `par_map_index`, which is right, was one.
- `tv` says what it does not read of a slot with no drop flag. It named the slot alone, whatever stood in the way.

### Changed

- `tv` takes 0 to 3% less time over those programs, and the same memory: a slot with no drop flag is taken into the graph in the one walk and not in a second, a call's line is parsed once, and a block's last successor takes its state over.

## [0.29.1] — 2026-12-29

### Fixed

- **What a closure's release runs is asked for its journal** (AGORA-2024), where it may run under a `recover`: the environment's destructor and all it calls. `tv` followed calls alone, and a closure is let go by the runtime through its environment's table, so a destructor with every journal entry taken out was `validated`. nurlc itself left them out where the closure is made outside the `recover` (AGORA-2026): a program made by an earlier nurlc has no answer there.

### Added

- **What no run reaches is not asked about**: nurlc settles some drop flags once a function is written, and leaves `br i1 false` in front of what that flag guards. Such a function was refused for a journal entry that is never made. Over 323 programs with a `recover`, 3,279 more functions are `validated`; 40 are not any more: five destructors of the library's (`Fiber`, `TcpConnImpl` and the like), which put their whole value in the journal under a helper of its own, a form `tv` does not read and never did where a call led to one.

### Changed

- `tv` reads those functions in the time it refused them in, and in 5% less memory: the core IR is let go once its calls are taken, what one check of a destructor found right is taken for right by the next, a load or a store is parsed once and not three times, no record is made of a line that is none of its kind, and the texts are searched for their line ends and calls by the C library, not a byte at a time.

## [0.29.0] — 2026-12-29

A bundle an older version made is not this version's: Claims.lean and Elab.lean are written otherwise, and `verify` compares them byte for byte. Certify again. `formal/` must be of this release too, which has the library `K` the two import.

### Changed

- **A certificate is checked in about 60 % of the time, and two thirds of the memory** (AGORA-1407). What Lean takes for the whole bundle, before and after:

  | program | time | memory |
  |---|---|---|
  | `examples/find.nu` | 17.5 s → 10.2 s | 1.97 GB → 1.26 GB |
  | `examples/chaotic-showcase.nu` | 19.1 s → 11.1 s | 1.75 GB → 1.11 GB |
  | `examples/csv_demo.nu` | 5.5 s → 2.8 s | 0.88 GB → 0.66 GB |
  | `packages/dnsd`, the server | 196 s → 123 s | 5.19 GB → 3.67 GB |

  The kernel decides the verdict and the term with its own evaluator, which copies a function's whole body to run one branch of it, and goes through a fold's steps again whenever one of them asks for the value so far. It now runs a second form of the checker that has neither, written from the first and proved equal to it (`formal/K/`). The claims say what they said, of the same checker, and rest on the same axioms.
- **Elab.lean writes the program's words in fewer terms**: a line is `K.l3 a b c` where it was `[a, b, c]`, and 32 lines are one definition.

## [0.27.2] — 2026-12-29

### Fixed

- **A value given to a function that takes another type** (AGORA-2021), another type's destructor say, has no answer where either type owns something. It was `validated`: `tv` read that the callee takes the value over, and not what it takes it for.
- **The bytes a call lends out of a value the function owns, released by `nurl_closure_drop`** or the release of a counted handle (AGORA-2021), have no answer. They were `validated`, with the value released as well; for `nurl_free`, and for a value the function is only lent, that was refused already.

An address is asked for by the type that stands there, and a call gives one argument for each parameter. That is asked of a call of a function the module defines, by its name: not of one through a closure, or of a foreign function; and of an address, where both sides name its type (`ptr` and `i8*` do not). No function of over 4,300 programs loses its answer.

### Changed

- `tv` does about 0.3% less work: what is asked of every line of a function, and is nearly always no, stops at the first answer.

## [0.27.1] — 2026-12-29

### Changed

- It compiles without a warning: helpers its files share are named with one
  underscore, as the next NURL release asks.

## [0.27.0] — 2026-12-29

A bundle an older version made verifies against the `formal/` it was made with, but its compiled code is read by this version's rules, which 0.26.1 to 0.26.3 changed: certify again one that no longer verifies; `verify --rebuild` needs the version that made it.

### Added

- **A slice of numbers that a function lends** (AGORA-1625). `@ id [i a → [i { ^ a }` had no term, nor had what calls it. Where nurlc marks the result a borrow on every call, it is a view of the argument: it may be bound, read, looped over and handed on.
- **A slice parameter handed on** (AGORA-1625) to a function that only reads it, itself in a recursion or another, up to four deep, is a view as one that is read in place.
- **The numbers of a slice that a struct holds** (AGORA-1625): `. . o items length` and `. . o items k` had no term, so the function that reads them was left out and assumed.
- **A lent slice put into a struct of the function's own** (AGORA-1625) is copied, as nurlc copies it.

### Known remaining

- A slice borrowed by a struct that is handed back, a slice in an option, and one that is owned on some calls and lent on others have no term yet: such a function is named as not translated.

## [0.26.3] — 2026-12-29

### Added

- **`tv` reads the last destructors nurlc writes that it said nothing of** (AGORA-1972): a closure environment's (`__cenv_drop.`, `__cenv_odrop.`) with its stages, and the drops nurlc knows by a number, of a dictionary's key, of a counted block and of a journal's record. An environment's must release each capture the environment owns once, by its type's own destructor, under the mark or flag of that capture where it has one, and have the rest in the journal while one that may panic runs; what an environment owns is read off its copy, which nurlc writes apart. A release left out of one of these, doubled, or of another capture was `validated`; it has no answer now. The numbered drops had no answer at all and are `validated`: 787 more functions over 4,300 programs, and none fewer.

### Fixed

- **An enum's variant written over the one its payloads were put in under** has no answer; it was `validated`, and nobody releases such a payload.
- **`tv` stopped with an index out of bounds** at a slice's destructor that takes the slice's length for its memory, where the core IR's panic sets are given. It has no answer for it now.

## [0.26.2] — 2026-12-29

### Fixed

- **`tv` follows a value into an enum that keeps it as a word** (AGORA-1990): a `String` or another handle is handed on as the number its one pointer is. Where the function had it in a slot, that slot looked still full: with its drop flag down the function was called a leak, three times in one program of ours, and with its flag left up, which releases the value the enum has, it was `validated`. Such a value moves into the enum now, as into a struct.
- **What stands in an enum's word is looked at** (AGORA-1990). A value put into a word its variant keeps nothing in, or keeps another type in, and a plain number where a value or a box belongs, have no answer; they were `validated`.
- **A literal of fresh values lent to a call and never released is a mismatch** (AGORA-1990), as a call's fresh result was already. It was `validated`.
- **A lent text's bytes stored by a slot's address that was itself read out of memory**, and freed out of the slot, have no answer. They were `validated`.
- **A part of a value the function owns, freed out of other memory it was put in** (AGORA-2006), with the value released as well, was `validated`. What is read out of memory that is no slot, where a run may come to it past the store of such a part, is not the function's to release now. What a place held before is read first, and stays.

Two functions of over 4,300 programs lose their answer. Each puts a value it keeps into a closure's environment or a slice, and then releases a closure it reads out of other memory; the reader does not tell the two places apart.

## [0.26.1] — 2026-12-29

`verify` reads the compiled code again, and 0.26.1 reads some functions otherwise than an older one: certify again a bundle whose program calls a function that hands back a part of a parameter, or a value of its own, by the call.

### Added

- **`tv` answers for an enum's destructor and a trait object's** (AGORA-1952). An enum's tag must be asked once for each variant that owns something, each payload of it released once by its type's own destructor, and a boxed payload's box freed beside it: a variant never asked, a payload or a box never released or released twice, and one in no journal while a destructor that may panic runs are mismatches. A payload of one pointer whose type has a `% Drop` of the program's own has a box too, and so has a vector; a box is read past the test of its word alone. A trait object's drop has one form, and is read as it is written.
- **`tv` knows a slot that holds a view for one** (AGORA-1962): a field read in place out of a borrowed value (`: String n . r name`, `r` a parameter), and an element a call lends out of a field. It was `an owning slot with no drop flag`. The slot names the value it is a view of, so a use past that value's release is refused, and so is one of a field read out of a borrowed slot, which was tied to nothing.
- **`tv` answers for a caller of a function whose result is the caller's on some calls and lent on others** (AGORA-1969). The caller asks at run time which it is, and is read as two paths from there on, one for each answer; the kernel checks both. Where the answer is one for every call, no path is parted, and a getter that hands back a field of its parameter is known to lend it.

Over 4,300 programs 3,109 more functions are `validated`, 340 of them the programs' own. It takes no more time than 0.24.1.

### Fixed

- **`tv` took such a result for the caller's own on every call** (AGORA-1969): with its drop flag always up in the compiled code, which releases a lent value, or always down, which leaks an owned one, the caller was `validated`.
- **`tv` let go of a view kept in a slot with a drop flag** (AGORA-1969). `: ~ String p ( name_of r ) ? c { = p … } {}`: `p`'s flag is down while it holds a part of `r`, and nothing tied it to `r`, so a use of `p` past `r`'s release was `validated`. The slot is a view of its owner now, on each path it may be one.
- **A value of a function's own put in a slot whose drop flag is down**, or never set, is `unsupported`: nobody releases it, and the function was `validated`.

- **Four more changes of the compiled code that release wrongly were `validated`** (AGORA-1973), found by changing every line of a function in turn: a slot released, or named in the journal, by the helper of another type; a drop flag that nothing sets; a flag put up over a slot that still holds a view; a literal of fresh values whose flag stays down. Each is `unsupported` now. `tools/ncore/tv/mutate.py` makes those changes, and the selftest runs it over its programs.

- **A function lent a value could release its memory** (AGORA-1973): a field's, or the bytes `string_data` hands back, by `nurl_free` or `nurl_vec_drop` in the compiled code, whatever name of its own the function had given it since, or had put it in and read it out of. What a call does with it is not followed. Such a function was `validated`; it has no answer now.

- **A slot read with nothing stored in it was `validated`** (AGORA-1974) where it owns nothing, a view's: a load that some path from the entry reaches with no store before it is `unsupported` now (`tv_init.nu`; a call the slot's address is handed to counts as a store, whether it stores there or not), and so is one read past its end, or by another type than its own. The slot's own address put into other memory, the panic journal's table included, stores nothing in it. Nine functions whose `defer` or match reads such a slot under a test the reader does not follow lose their answer.

- **A lent text's bytes freed by a function that gets them from a `simd` tier** of the one that hands them back were not seen.

253 functions that were `validated` over those programs have no answer now.

## [0.26.0] — 2026-12-28

A bundle whose term has a literal of lent parts is checked by 0.26.0 or later. A bundle an older version made verifies as before, against the `formal/` it was made with, but for what 0.24.1 says of the compiled code; `verify --rebuild` needs the version that made it.

### Added

- **A literal that lends what it names** (AGORA-1644). `@ answer ( Vec i ) body → Answer { ^ @ Answer { 200 body } }` lends its caller `body` under a struct, an option or an enum. The calculus had no value of lent parts, and refused every program with such a function. It has one now (`Rhs.lent`), a borrow of all that its parts borrow: the function is proved, and a caller that reads the answer after what it lends was released is refused, at that caller.

## [0.25.1] — 2026-12-28

A bundle made with a `nurlc` that defines `nurl_strdup` in the module (from the next NURL release on) is checked by 0.25.1 or later: an older `verify` finds no owner for the copy a `sink` parameter is handed.

### Changed

- **`tv` knows `nurl_strdup` as `nurlc` now writes it**: a short function of the module's own that answers null and the shared empty string in place and calls the runtime (`nurl_strdup_nonempty`) for every other copy. Its result is fresh text where the definition is that one to the letter, or where the runtime's is only declared, as before. Any other definition gives no fresh text, and a slot that would release what it handed back stays `unsupported`.
- **The interpreter has a model of `string_push_int`**, which writes a number's digits into the String's own buffer now: without it seven of the compiler's tests were no longer run.

## [0.25.0] — 2026-12-28

A bundle with a hole among its globals is checked by 0.25.0 or later. A bundle an older version made verifies as before, against the `formal/` it was made with, but for what 0.24.1 says of the compiled code; `verify --rebuild` translates the sources again and compares the terms, so it needs the version that made the bundle. The exception is a bundle that says `unsupported` for a module global: 0.25.0 has a term for that program, so it refuses the old record. Certify the program again.

### Added

- **A module global that has no term no longer costs the program its certificate** (AGORA-1644). Where what makes a global at start can be neither translated nor assumed, its place among the term's globals is a hole, the functions that read it are left out, and the rest is checked. The claims are over whatever fills the hole (`C.certOKGHA_open`), and the ledger's row `left-out-globals` names each such global.
- **A reader handed on** (AGORA-1644). A function that takes a struct of numbers and views `inout`, and hands it to one that gives it a value whole, was refused: the term said that it only read it. A library function that changes such a struct is no longer taken to change what the struct views.
- **What a literal keeps of a parameter** (AGORA-1644): a struct or an enum that nurlc copies into it, a struct of numbers put into two places, and a slice that a local struct holds were refused, and are read as what the binary does. So are a handle cast to a number and one more share of an `Rc`.
- **A struct of numbers pushed into a `Vec`** (AGORA-1644), where an element of another or a parameter lends it, is copied, as the binary copies it; it was refused.
- **A reader of one's own** (AGORA-1644): `: ~ Reader r from`, over a parameter's struct of numbers and views, was refused where `r` was then handed on to be changed; it is the copy that the binary makes.
- Packages arima, embed, lua and pctiles have their first certificate.

### Fixed

- **A function of very many bindings stopped the check** (AGORA-1644): Lean makes code of each definition too, and that recurses once a binding. Program.lean's bound on it counts them now (packages whisper, nwasm and swarm-mcp).
- **A left-out function that changes a field of its own struct** (AGORA-1644): its stub said that it changes something through a borrow, which its body, since 0.24.0, does not. Lean then refused the proof that the term is the core IR's (`Cert.elab`), and no body completes such a stub. The stub now says what the body does.
- **The functional model of a program with structs of numbers** (AGORA-1644): since 0.24.0 the plain term copied such a struct as numbers from nowhere, which the values term does not, so the proof that the one erases to the other failed for some. The two halves of a model follow one rule now. What the value layer has no form for (a borrow, a struct of buffers copied into a literal) is refused by name.
- **A global with no term whose maker can start a thread** is no hole: such a program is `unsupported`, as `verify` has it.

## [0.24.1] — 2026-12-28

`verify` reads the compiled code again by its own rules: check a bundle with the release that made it, or certify again. Over the programs below no function of a program's own is answered otherwise than before; the graph of one that releases a closure may be another.

### Added

- **`tv` answers for the destructors nurlc writes** (AGORA-1946): `drop__T`, `drop_glue__T`, their stages (`.from1`) and `drop_ptr__T`, for a struct, an option, a result, a `Vec`, a slice and a closure. Which parts of a value own something is read off the core IR, and each must be released once, by its own type's destructor: a field never released, one released twice or in another's place, a stage that leaves a part out, and a part in no journal while a destructor that may panic runs are mismatches. A `Vec` whose elements no one releases, or by another type's destructor, has no answer. An enum's drop and a trait object's are `unsupported`; they were `validated` with nothing said of what they release. Over 4,300 programs 22,127 more functions are `validated`, and 633 no longer are.
- **The helpers beside them are read too** (AGORA-1946): `__dropif_T`, `__dropifv_T`, `__slice_drop__T`, `__elem_drop__T`, `__jdrop_T` and their like. They were `validated` whatever they did, a loop that skips an element, say. The frame nurlc writes is compared word for word, and the body in it read as a destructor's.
- The destructor of a large struct, which is given its value by address (`byval`), is read as the others are. It was `validated` whatever it released.
- A library type's own destructor (`Mutex_drop`, `Shared_drop__T`) releases its value whole where the core IR says that it takes it. What the compiled code calls does not make a function one.

### Changed

- The release of a closure's environment counts as a call that may panic only where an environment's destructor in the module may, as nurlc has it.

## [0.24.0] — 2026-12-28

A bundle 0.23.0 made verifies as before, against the `formal/` it was made with; `verify --rebuild` of one needs 0.23.0, whose terms for a change of a field are other ones.

### Added

- **A buffer beside a view may be changed** (AGORA-1644). A parser that holds the slice it reads and the `Vec`s it fills was refused wherever it pushed into one: the calculus took a field of a struct for a view of all that the struct's other fields view. A field depends on what the struct views only where it is a view itself (`projHeld`, `formal/A2`), so such a push is checked for what it is, and a function that makes one may be handed a struct that views a local.
- **Values handed on** (AGORA-1644). Each of these was refused, though nurlc compiles it safely: a struct of numbers read out of an element or a parameter and handed back, or given to another; a slice's own `len`; a text lent from what an `Arc` shares, or from one of two parameters call by call; an option's payload given away on each way out, or after its fields were read; `: ~ String out head … ^ out`; and a parameter's buffer changed under a second name.
- Packages gguf, image, ncode, pki-server, psql, redis and torchpt have their first certificate.

### Changed

- **A program is not refused for a type the calculus does not have** (AGORA-1644). A struct with a field that is a slice of values holding views, and an option's payload that a call lent and the function hands on as its own, are named as not translated, with why.

## [0.23.0] — 2026-12-28

A bundle whose `main` is open is checked by 0.23.0 or later. A bundle 0.22.2 made of a program it accepted or refused verifies as before, against the `formal/` it was made with (of an older one, the entries of 0.22.2 and 0.22.1 say which); certify again a program it called `unsupported`.

### Added

- **A function that can be neither translated nor assumed no longer costs the program its certificate** (AGORA-1644), where something is left to check without it and no global of the program's is made by it. It has no term, nor has what calls it; `main`'s stub says nothing of its body, and the claims are over every program that holds the functions left out, each assumed to keep the language's rules (`C.CompletesOpen`, `C.cert_safe_open`). The rest is checked as before. Each function left out is named with why, the ledger has a row for them that the claims' premises name, and what they can do is still in `N.cap`. Every example has a certificate now, and packages benchmark, gpu, hub, iforest, lsmdb, nurl-cov, nurl-mcp, ply, registry, safetensor, swarm, tokenizer and ukcloud have their first.

### Changed

- **The verdict on a large program takes a third of the time** (AGORA-1644). Which functions change something through a borrow was found anew, from every body, in each of the theorems that a large program's verdict is split into. It is now found from one number a body: 23 s and 6.1 GB a theorem became 7.5 s and 3.0 GB on nurl-cert's own source (1,326 functions, 77 theorems).

## [0.22.2] — 2026-12-28

`verify` reads the compiled code again, and 0.22.2 reads some functions otherwise than an older one: certify again a bundle whose program matches on an option, a result or an enum that owns something, or has a `% Drop` of its own.

### Fixed

- **`tv` took a part of another value for a value of its own** (AGORA-1943). `?? o { T s → { ^ ( eat ( mem_dup s ) ) } … }`, `o` a parameter: with the copy left out of the compiled code, which releases the payload twice, the function was `validated`, and as nurlc compiles it, it was `unsupported`. A part is a view of the value it is read out of now. It is the function's own only where a call's result that is the caller's gives it up, once. A function that owns a part of anything else is `unsupported`.
- **`tv` read the call of a destructor as one that only borrows** (AGORA-1943). `drop__T` and `drop_glue__T` take what they are given, so a lent value released is a mismatch, and a `% Drop` body that releases its value's fields twice, or never, is too. The value of a type that owns nothing stays lent to its `% Drop`. The glue's own bodies are `unsupported`: they were `validated` with nothing said of what they release. So were the library destructors that hand a part of their value, or raw memory, on to another one. In all 8,403 functions are no longer `validated` over the programs below, 125 of them the programs' own, and none is a mismatch.
- **`tv` lost sight of a field read in place** (AGORA-1943). A field loaded through its address, or a part taken out of a loaded value, was tied to no owner: with the compiled code changed to use it after the value's release, the function was `validated`. Such a part is a view of the value it was read out of now, whatever its slot holds later. An owning field written over by a constant has no answer.
- **`tv` has an answer for functions it had none for** (AGORA-1937): a closure's owning parameter, an enum's payload read out of a parameter, a second name of a value its first name keeps, a library handle's destructor. Over the hole probes, the compiler's tests, the certify corpus and the examples (4,300 programs), 5,263 more functions are `validated`, 550 of them the programs' own.

## [0.22.1] — 2026-12-28

A bundle whose program has a closure that captures an owning value is checked by 0.22.1 or later: `verify` reads the compiled code again, and an older one reads such a closure otherwise. A bundle made before 0.22.1 for a program with a module global set at start, or with such a closure, no longer verifies: the ledger's row on globals says more, and the closure's graph is another. Certify it again.

### Added

- **A program with a global `FiberLocal` is certified** (AGORA-1752): `: ( FiberLocal Num ) g ( make )` was `refused`, for the key such a global holds is a number, which owns nothing that A3.6's declaration could share. The term declares a lock over the number, by a function of its own that calls the program's `make`, so the `make` runs in its place among the others; a use of the global is any number. The kernel builds the same term from the core IR.

### Fixed

- **`tv` accepted a closure that gave a capture away without telling its owner** (AGORA-1874). The body of a closure marks a captured value it gives away, in the environment or by the drop flag of the frame that made it, and whoever owns the value releases it only where the mark is absent. `tv` did not read the marks: with one left out, a double release, the body was `validated`. Each capture's mark is now read as its drop flag, and a capture with no mark as lent, so a mark left out, written for another capture, or written with the value given to nobody is not validated. Which mark is which capture's is read off the function that makes the environment and off its destructor.
- **`tv` had no answer for most closures that only read what they capture**, and has one now: over the hole probes, the compiler's tests, the certify corpus and the examples 1,123 more functions are `validated`, and none fewer. Where the term reads the capture as a parameter by name, or as all the environment holds, the body is placed in its graph too (`Cert.drops_embedded`).
- **`tv` took a type for a value** (AGORA-1884): in a call through a value, the type of an argument was read as a register of the same name, which could turn a leak into `unsupported`.
- **A value handed to a function that releases a parameter its summary lends** is `unsupported`, not a mismatch.

## [0.22.0] — 2026-12-28

Certify again any bundle whose program has a function no run of it enters (none that starts from `main`, a hook of a type or a global's maker): `verify` asks for its new status, `unreached`, and for the ledger's row, and refuses a bundle without them. A bundle that has them is checked by 0.22.0 or later.

### Added

- **A function no run enters costs a program nothing** (AGORA-1870). A package's `main.nu` compiles its whole library, and one function that nothing calls could cost the program its certificate: an `unsafe` one that hands back a `*u`, say. What `main` cannot reach is left out of the term, named in `coverage.functions` with the status `unreached`, and counted in the coverage table; the ledger has a row, `unreached-functions`, where there is one. `verify` works the list out again. Nothing changes for a program without such functions.

### Fixed

- **`panics` missed the places in a `% Drop` body and in a generic handle's hooks** (AGORA-1934). `% Drop W { @ drop W w → v { … / 100 n … } }` divides by zero where a `W` is released, and the list said nothing of it: a hook was known by the end of its name, which is `drop__W` for an impl and `Kit_drop__i64` for an instance of a generic handle's. The hooks of the standard library's own handles are followed too.

## [0.21.2] — 2026-12-26

A bundle whose program holds one of the two shapes below is checked by 0.21.2 or later: an older `nurl-cert verify` reads the compiled code again and calls the shape a mismatch.

### Fixed

- **`tv` called two more sound shapes a mismatch.**
  - The value of an `inout` parameter handed on by a second name (`: ?H z a ( eat z )`): once `__nurl_zero_if` has emptied the caller's place, the value is the function's own.
  - A call that hands back one of the values made for it: the result is that value by a second name, and its journal entry is the value's while the other one's destructor runs.

- **`tv` stopped at a value handed to a call through a value.** Whether the callee keeps it is not known, so the function is `unsupported`; another value of the function's that leaks is told now all the same.

- **`tv` passed over a value left in a caller's place.** A slot whose flag is set up over a value read out of an `inout` parameter's place, with the place neither emptied nor written, is `unsupported`: the caller releases that value too.

## [0.21.1] — 2026-12-26

### Fixed

- **`tv` called four sound functions a mismatch, and passed over a journal registration it could not read.** `certify` refused programs with one of them.
  - A raw text in a struct's `s` field is a view while the text's own slot still releases it, no part of the struct. It is read so only where the struct is done with before the text is released, replaced or handed on, by every use of the struct: its destructor, a call, a `^`.
  - A closure environment's copy (`nurl_closure_adopt` and the others) may panic only if a method of the module that copies one may, as `nurlc` has it.
  - A result's slot is registered at each `^` under a flag of its own. Flags that are always true where they are registered are one flag.
  - A journal thunk's name may have a `$` or a `-` in it (a slice of closures). Its registration was passed over; one that still cannot be read is now `unsupported`.

## [0.21.0] — 2026-12-26

Requires NURL 0.106.0.

### Added

- **A closure may give one of its captures away and keep the others** (AGORA-1840): `spawn \ → v { ( serve conn id ) }`, where `serve` takes `conn` over. Such a closure cost the program its certificate, or had the program refused, unless it was the only capture. A closure that hands a capture to a function that takes it over without the word `sink` hands it a copy, as nurlc does, and may run again. A run-once closure handed to a function, or one that gives nothing away in its first statement, is left out with that reason, no longer refused. A function may spawn one run-once closure and run another, and its term is still `C.Elab`'s own (`Elab.lean`).
- **An `Arc`'s payload is in the certificate** (AGORA-1738): `arc_new`, `arc_clone` and `arc_get` are translated, by the frozen payload that the proof has had all along (`Ty.arc`), and each has its refinement in `formal/B`. Before, an `Arc` over the program's own types was a share whose content the term did not see, the three calls were assumed, and so was every function that read a payload. `. ( arc_get [App] a ) n`, a `Vec`'s element in a payload, an `Arc` inside another's payload: a program made of these is proved whole, with nothing assumed. An `Arc` over a type that reaches itself through one, or that holds a closure, a `% Drop`, a `HashMap` or a channel, stays as it was, except that a function that makes or clones one is assumed itself.
- **A closure may hand back a function's `Json`, or another type that may hold views** (AGORA-1644). `nurlc` writes a copy there, `__nurl_ret_copy_v`, that it makes only where the function lent its answer; where it lends on no run, the copy is a use of the answer, as it was for other types (AGORA-1324). Such a closure cost a program its certificate.
- **A function may hand back a struct that holds a slice of its argument** (AGORA-1758): a cursor over a `Vec` or a slice (`^ @ Cur { ( slice_from_vec [u] buf ) 0 n }`). The result is the caller's own and views the argument, as one that keeps raw text did before (AGORA-1187). Such a function was neither translated nor assumed, and cost a program its certificate.
- **A function may hand back a slice of what its argument holds** (AGORA-1758): `^ ( slice_window [i] ( slice_from_vec [i] . t buf ) a n )`. It is lent of each parameter the summary names; before, such a function cost the program its certificate.
- **The compiler's scalar instructions are part of the certificate** (AGORA-1644): `nurl_ctz`, `nurl_clz`, `nurl_popcnt`, `nurl_bswap32` and `64`, the rotates, `nurl_umulhi`, `nurl_smulhi`, the carries and `nurl_cpu_x86_v3`. Each is an assumed row of its own: numbers in, a number out. A function that called one had no term.
- **A program with module globals set at start is certified** (AGORA-1639): `: ( Channel i ) g ( make )`, `: Mutex g ( mutex_new )`. One such line left the whole program `unsupported`. Program.lean declares each global (`globals`: the function that makes it, its type), `C.Elab` builds the same declarations, and the claims are A3.6's: each `make` in order before `main`, then `main` from every start they can leave. A use of a global (an argument, a channel operation, a binding, a struct's field, a result) is a share of its own. The leak claim says that what the globals hold stays until the process ends. Not certified: a global made by a function that can start a thread, and one of a type that does not synchronise itself in the model, which asks for a lock's or an `Arc`'s share (`Ty.sync`: a `Mutex`, a `Locked T`, a `Channel T`, an `Arc T`); the language's `Sync` marker is wider. The ledger row is `enc-globals`.
- **A library handle that holds the program's own types has a term** (AGORA-1644): `( Arc State )`, `( HashMap String Entry )`. Its state is not in the term, only that it is shared and released once; the library's functions on it are assumed. A handle of the program's own whose `X_share` only shares what it holds is the struct it is.
- **A closure may read a parameter its function only borrows** (AGORA-1644): `: ( @ i ) f \ → i { ^ ( vec_len [i] v ) }`. A captured `String` or `Vec` of numbers is a view of the parameter; before, every program with such a closure was refused.
- **Ordinary uses of a struct's fields are translated** (AGORA-1677): a push into the `Vec` a field holds (`( vec_push [i] . s items x )`), a number field handed back (`^ . s n`), pushed, or put into a literal. The functions that use them were assumed.
- **A number may be taken `inout`** (AGORA-1674): `@ step inout i k → v { = k + k 1 }`, a struct's field handed over (`( step . c at )`), a struct of numbers. Every program with such a function was refused, or, where the function was assumed, certified on a premise no function meets.
- **Elements of a `Vec` that a struct's field holds are translated** (AGORA-1716): `( string_len ( vec_at [String] . t names k ) )`, `. ( vec_at [Col] . t cols k ) ty`, an element of an element's own `Vec`. The kernel builds these terms from the core IR's words itself, as it now does for a read of a whole `Vec`'s element that is no number. A call that hands back a number is no longer refused as one that may lend its argument.
- **A function that releases a part of what it is handed says so in its stub** (AGORA-1716): the summary's `drops=0.p.rows` was read past, and an assumed function with it taken as one that changes nothing, so a caller that read an element afterwards was accepted. `nurlc` refuses these programs itself.
- **A function that hands an `Arc`'s payload to a closure that changes it is not assumed** (AGORA-1674). `nurlc` refuses such a program at the call of the function, so the certificate, which assumed the function, rested on a premise that its body does not meet.
- **Any type that holds no view and no closure may be captured, and sent on a channel** (AGORA-1644), where only numbers, `String`s and `Vec`s of numbers could.

### Changed

- **A large program's verdict and `Cert.elab` are several theorems, each about a range of its functions** (AGORA-1632). The kernel keeps what it has reduced until a theorem is done, so one theorem took the memory of all of them. The statements of the claims are the same, and so is every byte of a small program's bundle. dnsd's answering engine: 203 s and 10.3 GB before, 158 s and 4.6 GB now. Its server did not fit in a machine of 16 GB, and takes 228 s and 4.9 GB.
- **`tv` reads a parameter as nurlc writes it now, `%.x`** (AGORA-1552): `%.x.ctl` is the block of the parameter `x`, `%.ctl` a parameter the program named `ctl`.
- **`verify` replays an object built with `-mno-incremental-linker-compatible`** (AGORA-1388), which `nurl --certify` passes on Windows: without it clang writes the time of day into the object, and no second compile gives the same bytes.
- **A library handle two threads may use at once is a lock share in the term** (AGORA-1639): `.lk .int` for a `Mutex`, a `Locked T`, an `Arc T`, an `Atomic`, a `TcpListener` (nurlc's `t` on the `ty` line), where it was a cell, `.cell .int`, which A3 calls not `Sync`. 114 terms of the corpus differ in that type alone, and no verdict changed.

### Fixed

- **A copy made on a condition may stop the program** (AGORA-1485). An owner that no journal entry covers was not reported where `@__nurl_cloneif_T` copies under it with an element cloner that runs code; a plain `@__nurl_clone_T` was.
- **Where Lean is not installed, the message says so and names what to install** (AGORA-1388). It was `could not start lake: ProcessNotFound`.
- **The built-in table of runtime functions that may stop knows four more** (AGORA-1589): `nurl_rand_id`, `nurl_local_key`, `nurl_pthread_create_owned`, which runs the copy hooks of what a thread begins with, and `nurl_runtime_shutdown`, which may run destructors.
- **Soundness: a function that takes a parameter over without the word `sink` says so in its stub** (AGORA-1830). `serve` hands its `Vec` to a thread in a closure, and releases it; the core IR did not say so, `serve` was assumed to only read it, and a program that read the `Vec` after the call got a certificate, conditional on a premise that `serve` does not meet. `nurlc` refuses such a program. The same held of a function that changes, through what it is lent, something the compiler's older analysis does not follow, and of one whose result views a parameter in a way it does not name (a closure over an option's payload, handed back): such a function is not assumed. A core IR of a format before 5, an older `nurlc`'s, is refused. **Certificates made before this that name an assumed function should be made again.**
- **A number stored into a struct's field leaves the views of its other fields** (AGORA-1676). The store was translated as a new value for the whole struct, so a safe function that held a view of one field was refused. A2 tracks no number a field holds in a program that stores into one: a read of it is any number. A struct handed `inout` to a function that changes only numbers in it is read, too.
- **A `Vec` may be written through a `slice_window` of it** (AGORA-1676). The result of a function that lends a slice of numbers was taken to hold views of its own, and to be lent from the window's length as well.
- **A closure may change what it captured through a function** (AGORA-1656): `box_set`, or one of the program's own that pushes into the `Vec` it is handed. Only calls of a fixed list of library functions counted as a change, so a safe program was refused.
- **`certify` no longer stops with "LLVM drop validation failed" on programs whose drops are right** (AGORA-1637): a parameter a thread's closure takes over, a lent parameter a closure hands back, text given to a method of a `dyn` value, a released slot whose address alone is compared, a literal that a call lends back whole, a binding read again for a later argument after it moved into a call (AGORA-1867). Each is validated, or `unsupported` with its reason; no program of the tree has a mismatch.
- **The text of a local may be handed back** (AGORA-1669): `^ ( string_data x )`. nurlc copies it before the local ends; the term had no copy, and the function was refused.
- **A stub says all its function's summary says, or is not made** (AGORA-1678). Three things were left out of the stub of a program's own function: that running a closure it hands back changes what the function was handed, that it stored a view of a value into that same value, and that a buffer may move through another name of a parameter. A caller that read such a value afterwards was accepted. `nurlc` refuses these programs itself. The nightly run now also checks that the line `nurlc` rejects is never in a translated function of an accepted program.
- **A closure bound to a name and handed back by it does not own what it captured** (AGORA-1678), unless the core IR says so.
- **The same table knows `nurl_end_add` and `nurl_end_done`** (AGORA-1589), which run the copy hooks and the destructors of what a closure holds that is to run at the program's end.
- **A library function's lent result is not the caller's own** (AGORA-1664). The stub of `rc_get`, `arc_get` and `slice_at` said that the caller owns the result, and `slice_sub`'s option of a slice held nothing, though their summaries say what they lend. A program that read such a value after its source was changed or released was accepted, with only the library's functions assumed. `nurlc` refuses these programs itself, so no wrong certificate could be made from one; the certificate now refuses them on its own too. A stub whose summary says that the result may lend an argument, and that would say nothing of it, is not made. 102 of the repository's test programs lose a certificate that rested on such a stub, 62 of them programs that `nurlc` refuses; no example and no package does.
- **A match's payload is taken out by the last statement that names it** (AGORA-1644): handed back by its arm (`T s → { ^ s }`), read and then put into a literal, or an error handed up in a result of another type (`F e → { ^ @ !A E { F e } }`). It was taken out only where one statement alone named it; else the term lent it, and the checker refused the function.
- **A function that calls one the program does not hold can be assumed** (AGORA-1644): a foreign function, or the library's with no stub of its own (`sort_by`, handed a closure). One such call left the whole program `unsupported`.
- **A struct literal that leaves out its last fields, numbers, is a whole value** (AGORA-1644). Its term was some fields short, and refused.
- **The reason a program is `unsupported` names the function that decides it** (AGORA-1644): the first that is neither translated nor assumed, with both reasons. It named the first function not translated, which may well be assumed.

## [0.20.0] — 2026-12-23

Requires NURL 0.106.0.

### Added

- **The calls of `stdlib/std/hostio.nu` have terms** (AGORA-1615): sockets and files by number. `__host_call` in the translator and `hostCallB` in `C.Elab` say what each operand is (a number, a text or a Vec that is read, a Vec that is written over), and the term follows from that: another call of the kind is another row. Each is an assumed row of `B.summaryTable`, so a server over them is certified whole, and its ledger names the calls it uses and nothing else of the library.
- **Capability class `proc.user`** (AGORA-1615): a program that can change the user it runs as.
- **A slice of numbers (`[i`) is an owned value** (AGORA-1573): made by a literal, handed back by a function, bound, given to a variable that held another, chosen by `? c a b`, viewed, looped over, and taken over by a `sink` parameter. Its term is A2's owned `.vec .int`, and `C.Elab` builds the same one, so `Cert.elab` holds for it. A number of one (an element, its length) may be bound, computed with, handed back or handed to a function, though not yet to a closure, and one may be stored into it, also through a parameter that lends it. Before, only a literal that stayed where it was bound had a term. Not translated yet, as before: a slice that is only lent (a parameter handed back, or copied into a struct's field), and a call's slice given straight to a struct's field.

### Fixed

- **`tv` sees a temporary that is never released** (AGORA-1608). A call's result nobody binds was met only at its release, so a function without that release was `validated`. It is the function's from the call on now, and a path that does not let go of it is a mismatch. A result `nurlc` marks as a borrow (`ret_borrow=1`) is no longer taken for the caller's where it is released or handed to a `sink`.
- **A payload an arm hands to a call that takes it over is taken out of its option or result** (AGORA-1618): a result's error too (`.takel`), and by a library function whose summary says it takes or keeps it (`string_free`, `vec_free`, `vec_push`), not only by a `sink` of the program's own. The term lent it, and the checker refused the call.
- **A match on a bool by `T`, `F` and `_` is a choice of its arms** (AGORA-1573), as a match on a number is. It was read as an option's, and the function refused.
- **`tv` follows a temporary registered with the panic journal for one call** (AGORA-1573). The journal's slot is a second name of the value, which stays its register's, or the struct literal's that carries it already. `certify` stopped with "by-value release of already-released, sunk, or borrowed value" or "returns a value it released or handed on" on such a function. A temporary that is journaled and then never released is now a mismatch; it was missed.
- **`vterm` refuses a loop over a Vec or a slice by name** (AGORA-1573): `foreach (values)`. It printed Lean text that does not elaborate, and exited 0.
- **A value of a recursive type reached through a struct is translated** (AGORA-1416): `( Dict Json )`, a dictionary of values that may hold such a dictionary. A program that called a function of one was `unsupported`.

## [0.19.1] — 2026-12-23

Requires NURL 0.106.0.

### Fixed

- **`tests/coverage.sh` counts on 10 GB for a program of the tests corpus** (AGORA-1563), not 3: checking `net_frames` takes 9.8. It starts no more of them at once than the memory holds.
- **A push into a match's payload, or through a cursor, is a change through a borrow** (AGORA-1351). The term wrote it as a change of an owner, and the checker refused every function with one.
- **An assumed function's stub says that a push into a field, a payload or an element is a change through a borrow** (AGORA-1351), as its body would. It said there was none, so the certificate's premise did not fit the function.
- **A lent result of a type that holds no view holds none** in every program (AGORA-1351), not only in one with a parameter changed in place.

## [0.19.0] — 2026-12-23

Requires NURL 0.107.0, the release after 0.106.0: its `formal/` (A2's `thru` parameters and the write-back of a call, `C.Elab.elabIRMarked`).

### Added

- **A function's parameter changed in place may be handed a part of a value** (AGORA-1316). The translator marks such a parameter where some call hands it a borrow (`src/marks.nu`): the term's `thru` and `thruPart`. A program that hands it owners only keeps its term. `examples/jira_manager.nu` is accepted.
- **A part of a value may be handed to such functions as often as the program does** (AGORA-1528): an owner handed to a marked parameter is lent first, in a binding of its own (`src/marks.nu`, C.Elab's `lendS`). `examples/smtp_send.nu` is accepted.
- An assumed function's ledger row names the parameters it changes so (`thru := [0]`).

### Changed

- **A function that reads a field with no copy out of a call's result is `unsupported`** (AGORA-1475), where the result's other fields own something. The compiler releases those with a helper of the type's own, `drop__T.but<k>`, and the model has no word for a value released in part (AGORA-1534).

### Fixed

- **A type too large to write out is `unsupported`** (AGORA-1563). The translator writes a type in full, and one whose parts multiply at every level (eight Vecs of the level below, ten levels deep) grew until the machine had no memory left. It stops at 64 KB.
- **A struct or an enum a closure's code changes in place is taken `inout`** (AGORA-1553), as a function's parameter is (AGORA-1434). The closure's interface took it read only. A program was refused for it where the code was its own (`examples/ws_deflate_echo.nu`, now accepted), and could be accepted on an assumption the closure did not keep where the code was assumed: one that reads a view of the struct after the call is refused now, as `nurlc` refuses it.
- **`nurl-cert tv` no longer reports a false mismatch when it cannot start `nurlc`** (AGORA-1461). It asks `nurlc --may-panic` which runtime functions may stop. With no answer it took every one to, so a function that is right, such as `__set_grow` under a `recover`, was a mismatch. It now uses the table `certify` and `verify` use, and says so on stderr.
- **The built-in table of runtime functions that may stop agrees with `nurlc --may-panic`** (AGORA-1461). It took `nurl_closure_drop_nonnull`, whose drop may run a destructor that panics, for one that cannot stop, so a call of it needed no journal check in `certify` and `verify`. `nurl_inline_check` was missing too, but a function that holds one is marked already. A test compares every runtime function's name.
- `nurl_runtime_run` may stop (AGORA-1515): inside a fiber it is a panic. The built-in table says so, as `nurlc --may-panic` does.
- `verify` reads what an assumed function's `inout` parameters are left holding (`outHolds`) into its signature, as `certify` writes it. It refused a bundle with such a function.

## [0.18.4] — 2026-12-22

### Changed

- **A release through `nurl_block_free` is read as a raw release** (AGORA-1385), as one through `nurl_free` is. A program whose own `unsafe` code releases memory a tracked value owns with it is refused (`unsupported`).

### Fixed

- **`tv` tells the runtime functions that cannot start a panic by their whole names** (AGORA-1385). A function of the program's own that keeps a literal name (`--keep`) beginning like one of them, `nurl_free_all` say, was taken for one as well, and a caller that did not prepare for its panic validated. A raw release is told by its whole name too: a caller that handed such a function memory it owned was refused (`unsupported`).

## [0.18.3] — 2026-12-22

### Fixed

- **`nurl-cert interp` runs a function the program defines under a runtime function's name** (AGORA-1436). A program's own `nurl_str_int`, `nurl_print` or `strlen` is a body in the core IR, and the interpreter ran the runtime's instead, by its name. No certificate was affected: `certify` refuses a program with a function named like a library call it models.

## [0.18.2] — 2026-12-21

Requires NURL 0.106.0, the release after 0.105.0: its `formal/` (C.Elab's `modeOf` takes a changed struct or enum `inout`). NURL 0.105.0's `formal/` gives such a parameter `.inp`, so C.Elab's term would differ from this translator's and certify would keep the translator's `translation` row.

### Fixed

- **A struct or enum parameter a function changes in place is the caller's owner, taken `inout`** (AGORA-1434), as a changed `Vec` or recursive value already was. A2 freezes an `.inp` parameter, so no well-typed body changes one. A library function's stub summarised `.inp`, with a change through a borrow, therefore stood for code other than the real function, and a conditional certificate resting on it said nothing of the real program.
  - **Before.** `smtp_ehlo SmtpClient c …`, which pushes into `c`'s `rxbuf`, was `(.inp, (.prod (.cell .int) …))`, and examples/smtp_send was conditional on an obligation no proof could discharge.
  - **Now.** It is `((.inout .drop), …)`. A caller that hands it a value it owns types as before. examples/smtp_send and examples/ws_deflate_echo hand a match's payload, a part lent out of an owner, so their certify verdict is now refused, not conditional; typing that hand-over is AGORA-1316's A2 work.

## [0.18.1] — 2026-12-21

Requires NURL 0.105.0: its `formal/` (C.Elab's choices as `cond`, comparisons as `Nat.beq`).

### Changed

- **The test of the module way accepts `Cert.elab` on any of the standard axioms** (for AGORA-1396), as `nurl-cert verify` does. It no longer asks for exactly `propext` and `Quot.sound`: with C.Elab's choices reduced as `cond`, the term of some programs needs `propext` alone.

## [0.18.0] — 2026-12-21

Requires NURL 0.105.0: its `stdlib/caps.tsv` of table version 3.

### Fixed

- **N.cap no longer says "never stops with an error" of a program that reaches a runtime function that stops when something fails** (AGORA-1397). A capability-table row now gives a function every class it has, joined by `+` (`nurl_read_file` is `fs.read+panic`), and the claim's classes take each one. The witness chain of a class finds the runtime call whose row has it. The wasm import check reads every class of an `env` import.
  - **Before.** A row had one class, so a function that reads a file and stops the process when it cannot open it had only `fs.read`, and the claim's "It never:" list held "stop with an error message".
- **The `caps-table` trust row states the machine's resources not running out.** A failed allocation, or the panic journal's 64-bit sequence running out, stops any program with an error; no class counts that stop.

### Changed

- **A capability table without `# table-version 3` leaves N.cap open.** certify with such a table leaves N.cap open, and verify refuses a bundle whose N.cap rests on one, since its claim may say "never" of panic. Migration: certify again with the standard library of NURL 0.105.0 or later; keep the nurl-cert that made an old bundle only to read it, not as a current assurance.

## [0.17.1] — 2026-12-20

Requires NURL 0.105.0: its nurlc refuses a NUL byte in a source.

### Changed

- **The test of a source with a NUL byte expects nurlc's refusal** (for AGORA-1383). nurlc now reads a source whole and refuses a NUL byte at its line and column, so such a file certifies nothing because nurlc compiles nothing. Before, nurlc compiled the bytes before the NUL and certify refused the file as not the bytes nurlc compiled.

## [0.17.0] — 2026-12-20

Requires NURL 0.105.0: its `formal/` (C.Elab's `goDmatch` with the default in a block after the chain, `M.loopExit`).

### Fixed

- **A data enum's match whose default holds a match and runs for several variants keeps a result on every path** (AGORA-1346). The default still runs once, after the chain of tag tests, but now in a block: the chain is in a block of its own, the default after it, and a block around both. Each arm that ends leaves both blocks (its tail is `exit 1`; an arm ending in `ret` has no tail, so no exit follows an exit). Where a variant's arms may all fail, the chain leaves the inner block only (`exit 0`), and the default runs. C.Elab's `goDmatch` builds the same term.
  - **Before.** The chain set a flag and the default ran where the flag said so. The checker read both branches of that test, so a function ending in such a match, every arm returning, had a path with no result, and `resEndB` refused it.
- **`break` and `continue` exit by the depth of the innermost loop's body**, as `ret` exits by the function's: the translator keeps the depths of the loops open (`lds`), and C.Elab keeps the innermost (`M.loopExit`). They were fixed `exit 1` / `exit 0`, which the blocks of such a match between them and their loop would have miscounted.

## [0.16.0] — 2026-12-18

Requires NURL 0.104.0: its `formal/` (the B rows `slice_index_unquoted` and `string_from_slice` and their refinements, C.Elab's `intrSliceP`, `intrStringP` and `ownFreshB`).

### Added

- **`slice_index_unquoted` is a proved primitive** (for AGORA-1312). The translator now takes a call of it as an A2 construct, the form `slice_byte`'s is:
  - its two numbers' operands are read first;
  - the view is read, checked live;
  - a number the model does not track is bound (`B.slice_index_unquoted_refines`; C.Elab's `intrSliceP` mirrors it).

  The JSON parser's scan for a string's end is this call (stdlib/ext/json.nu). It is not translated in the values mode yet.
- **`string_from_slice` is a proved primitive** (for AGORA-1312). It is taken as `string_substr` is (`.new .int`): its two numbers' operands are read first, then the view is read, then a fresh buffer is bound (`B.string_from_slice_refines`; C.Elab's `intrStringP` mirrors it). Its copy is its caller's own buffer (`__own_fresh`). It is not translated in the values mode yet.

## [0.15.0] — 2026-12-18

Requires NURL 0.104.0: its `formal/` (the B rows `string_substr`, `string_to_lower` and `string_to_upper` and their refinements, C.Elab's `intrStringP` and `ownFreshB`).

### Added

- **`string_substr` is a proved primitive** (for AGORA-1187). The translator now takes a call of it as an A2 construct (`.new .int`): its two numbers' operands are read first, the string is read, then a fresh buffer is bound as `string_from` binds one (`B.string_substr_refines`; C.Elab's `intrStringP` mirrors it). Before, it was a raw library function taken in as a stub. The copy is its caller's own buffer, so a borrow of it is fresh (`__own_fresh`). It is not translated in the values mode yet.
- **`string_to_lower` and `string_to_upper` are proved primitives** (for AGORA-1187). They are taken as `string_from` is: the string read, then a fresh buffer (`B.string_to_lower_refines`, `B.string_to_upper_refines`; C.Elab's `intrStringP`). Their copies are their callers' own buffers (`__own_fresh`).

## [0.14.0] — 2026-12-18

Requires NURL 0.104.0 (no change to its `formal/`: C.Elab stays stricter on each rule below, so it answers no term for those programs).

### Added

- **`examples/claude_agent.nu` certifies, conditionally** (for AGORA-1187). Before, it was unsupported.
  - **A recursive value a library function changes in place is its caller's owner, taken `inout`** (`__mode`), as a `Vec` is: json_arr_push's and json_obj_set's `Json`. The change is no change through a borrow (`__lib_nothru`, `__rec_enum`), so the Json builders and run_tool are no through-changing functions. A caller that hands such a parameter only a lend is refused, as before.
  - **Raw text a translated body hands back pointing into its parameters** (`retptr`) is a view of each, at every kind a call's result composes (`.view`, `.self`, `.inner`, `.share`, `.own`). Before, only a stub stated such a view. More dependencies make each caller more conservative, and the checker verifies the body's result (`resEndB`).
    A library body handing back such text is now checked rather than stubbed (json_str_data), so a program that assumes nothing else has every function proved. Before, it was accepted conditionally.
  - **A parameter taken over (`sink`) handed back is a move, not a lend** (`__lends_sink_only`): truncate_for_model's result is owned on every call.
- New suite block: claude_agent accepted, conditionally.

### Changed

- **The translator finds the functions that may call a closure in one pass** (`__clo_callers`, AGORA-1293's least set). It reads each call once, groups the callers by callee and marks callers from a worklist. Before, it rescanned every word of every unmarked function on each round. The answer is the same: the translation of each of the 71 examples is byte-identical. Instructions to translate: jira_manager −10.4 %, claude_agent −8.7 %, find −2.1 %, json_basic −1.2 %.

## [0.13.0] — 2026-12-18

Requires NURL 0.104.0: its `formal/` (C.Elab's rules below, the checker's `cellClone` in `C.chanRhs`, and B rows for `nurl_path_type` and `nurl_path_type_follow`).

### Added

- **`examples/find.nu` certifies, conditionally** (for AGORA-1187). Before, it was unsupported.
  - A helper that changes only its own buffers changes nothing through a borrow. That covers a String parameter the translation takes `inout`, and a buffer given a new value only by a move of a fresh one (`__own_fresh`, three moves deep, `__owned_call`).
  - Raw text is read only, whatever a summary says changed: what holds the view changed (`__mode`, `__view_param`, `__lib_nothru`).
  - A library handle's share that a match lends, pushed into a Vec, is pushed as a share of its own (`.cellClone`).
  - `nurl_path_type` and `nurl_path_type_follow` are foreign functions of a text.
  - The standard library's element read of a `Vec` of shares (`vec_get`) gets a stub.
  - A closure may capture a `Vec` of shares.
  - C.Elab mirrors each rule (`ownFreshCore`/`ownedCallB`, `modeOf`, `viewParamB`, `libNoThruB`, `payloadLentB`, `kVecFile`, `capTy`), and `elab_parity` reports 0 differences.
- New tests: `tools/ncore/elab/helpers_change_only_their_own_buffers.nu` (matched by elab_parity), and a suite block certifying find.

### Changed

- **The conditional-certificate fixture's `relabel_and_grow` now clears an element it borrows.** A change of a `Vec` parameter the translation takes `inout` is now the frame's own, so the fixture keeps a change through a borrow for its `hasThru` checks.

## [0.12.0] — 2026-12-18

Requires NURL 0.104.0: its `formal/` holds C.Elab's rules below.

### Added

- **A struct holding a slice of numbers is translated** (for AGORA-1187). A slice field (`[i`, `{ T*, i64 }`) in a struct of the program's own is A2's `.vec .int`. The struct owns its own buffer: nurlc copies a binding into a literal (`__nurl_clone_sl`) and releases the copy with the struct. A struct literal given a slice literal's binding copies it in, element by element (`__copy_loop`), and the binding keeps its own buffer. The struct is read by its slice's length (`. . p xs length`, the field lent through the pairs, `.len`), and its slice may be handed to a function that only reads it as a view. C.Elab mirrors the rule (`numSliceFldB` in `tyR` and `dtorU`, `fieldVarS`, `sliceBind`, `argsS`).
- **A field of a field is read**: the place `v0/o/b` (`. . q o b`) is walked a field at a time, each through its own struct's pairs (`__field_temp`, C.Elab's `fieldWalk`/`fieldPathTemp`/`placeTy`). Before, any nested place was refused ("nested field …", or "the field … moved or copied").
- **An option's or a result's match whose second arm is `_`** (`T v → v _ → 0`) takes `_` for the variant the first arm does not name, which binds no payload (C.Elab's `goOmatch`). Before, it was refused ("match arms ['T', '_']").

### Changed

- **enigma is proved, every function** (6 of 6; M.safe, M.leak and N.cap proved). Before, the program was unsupported ("type %{ i64*, i64 }"). Its term is the translator's: C.Elab takes no recursive enum yet (its `N` holds a `Box N`).
- **A call of a library function the translation left out names why.** It now reads "call of X, left out of the program: <the stub's refusal>", e.g. "stub: a library function handed a closure" for `mcp_server_serve_stdio`. Before, it read only "call of X, not in the program", which hid the cause (`TlMod.exclwhy`).

New tests:
- `tests/struct_holding_a_slice_of_numbers.nu`: every function proved, the kernel's own term.
- `tools/ncore/elab/struct_holding_a_slice_of_numbers.nu` and `tools/ncore/elab/field_of_a_field_read.nu`: each matched by `elab_parity`.
- The suite also certifies `examples/enigma.nu`, with every function proved.

## [0.11.0] — 2026-12-18

Requires NURL 0.104.0: its `formal/` (C.Elab's rules below, `B.string_get_refines`, the `rand_hex_str` row), its nurlc (a file-private helper later in its file read as safe code) and its standard library (`uuid_parse` through `slice_byte`).

### Added

- **A slice of an enum whose variants carry only numbers is a slice of numbers** (AGORA-1343, for AGORA-1187). A2 takes such an enum for a number, its tag, when it has no destructor (`__num_el`, C.Elab's `numElB`). So `[Op`, `{ %Op*, i64 }`, is translated as a slice of numbers is: a literal is an owned buffer, a parameter the function only reads by length and index is a view, and an element read into a binding of the enum is a number. Before, the program was unsupported ("type %{ %Op*, i64 }"). C.Elab threads the program's type table into its slice checks (`numSliceB`, `sliceParamOkB`, `viewParamB`, `sliceArgOk`, `sliceBind`, `sliceElTy`), and `elab_parity` reports 0 differences. The new test, `tests/slice_of_an_enum_of_numbers.nu`, has every function proved, the kernel's own term. chaotic-aggressor stays unsupported: its `vm_run` also takes a slice of closures that may hold views, which A2's `Ty.ok` refuses (`.slice` of a view-holding type).
- **`string_get` is a proved library row** (AGORA-1327, for AGORA-1187). `B.string_get_refines` models it as `vec_get` of the string's buffer: the byte inside the length, else 0, never going wrong, every read inside the buffer's block, memory unchanged. The translator and C.Elab take it as an intrinsic, like `nurl_str_get`: the index read, then the string's length read (checked live), then a number. Before, `string_get` was raw (its `__sbuf` makes a `Vec` of the String's handle), so a program calling it was conditional. The new test, `tests/string_bytes_read_by_index.nu`, has every function proved.
- **`rand_hex_str` is an assumed library row over the C runtime's CSPRNG**: a fresh String or the panic where the CSPRNG fails. It reads nothing of the program's memory and keeps nothing (`nurl_rand_fill`, `stdlib/caps.tsv`: random). The translator and C.Elab lower it as `string_with_cap` is lowered.

### Changed

- **uuidgen is proved with no function assumed** (AGORA-1327): M.safe, M.leak and N.cap proved, the kernel's own term. The premises left are two library summaries, which the M claims still trust as they trust every summary not proved: `rand_hex_str`'s assumed row over the C runtime's CSPRNG, and `nurl_realtime_ns`'s, the clock `uuid_v7` reads through `now_ms`. Its library functions' bodies are now read whole: `uuid_parse` is safe code (see NURL's changelog), and `string_get` and `rand_hex_str` have their rows. The suite checks it.

## [0.10.0] — 2026-12-18

Requires NURL 0.104.0: its nurlc writes a guarded match arm's guard as an `if` around the arm's body and marks an arm a literal payload decides (`arm <variant> =`), which this version reads; its `formal/` holds C.Elab's rules below.

### Added

- **Match arms that more than the variant decides are translated** (AGORA-1339, for AGORA-1187). These are an or-pattern (`Sub | Mul →`), a guarded arm (`Rect n ? > n 10 →`) and an arm with a literal payload (`Rect 3 →`), on an enum of numbers or on a data enum.
  - Each variant's arms are taken in order, up to the first that nothing more decides; arms after it never run for that variant.
  - A marked arm is a choice between it and the arms after it (`.ite .any`). The model does not track the literal or the guard's value, so it keeps both paths.
  - A guarded arm's lines before its `if` may only read: a `line`, a number computed (`eval scalar`), a payload bound where it is a number. Where the guard is false those lines changed nothing, so the arm is those lines and the `if`'s body, walked as a `scope`.
  - C.Elab mirrors the rule (`armPats`, `armsOK`, `candsOf`, `guardBody`, `candChain`), and `elab_parity` reports 0 differences.
  - The refusal "a match arm with a guard, a literal pattern or more than one pattern" is gone from the examples.

### Changed

- **A match's default arm runs in place, where a variant's arms may all fail** (AGORA-1339).
  - **Before.** The default ran after the chain of tests, where a flag the chain set said so. The checker saw a path past the match on which the flag said no arm ran. A function that ended in such a match, with every arm returning, had no result on that path, and `fnOK2B`'s `resEndB` refused it.
  - **Now.** The default is walked again at each place it runs, with no flag, and the function keeps its result on every path.
  - On an enum of numbers, whose tag the model does not track, the match is a choice among the arms some variant may run, each walked once (`reachArms`), with the default once where a variant's arms may all fail. An or-pattern's body is walked once too.
  - On a data enum, the tag tests need each variant's arms in place. There, a default that holds a match of its own and runs in several places still runs once after the chain behind the flag (`dfltInPlace`), and an or-pattern of several variants whose body holds a match is refused. Walking those once per variant would walk the matches inside them once per variant too, level by level.
  - The new test, `tests/match_arms_guarded_literal_or_and_default.nu`, has every function proved, a data enum owning a `String` among them.
  - `translate` costs the same as before over h3_server, dchannel and mcp_echo_server_http (within 2,000 instructions of 10⁹), and its output is identical on 41 examples but one: jira_manager, which is unsupported either way and now names another reason.
- **The interpreter takes `=` after an arm's patterns as it takes `?`**: an arm it does not run (AGORA-1339).

## [0.9.0] — 2026-12-18

Requires NURL 0.104.0: its `formal/` (A2's `lent` closures and `Rhs.dup`, `B.nurl_str_get_refines`, C.Elab's rules below) and its nurlc (a closure a combinator hands back, `retclom`, AGORA-1334) are what this version's terms are checked against.

### Added

- **A closure kept by a combinator is translated** (AGORA-1319 part 2, chaotic-showcase's parser combinators).
  - The closure types the program copies, whose literals capture only numbers or such closures, are of A2's class `lent`, each with an interface of its own (`lent:`).
  - A literal capturing one packs a copy (`Rhs.dup`, nurlc's `nurl_closure_clone`).
  - A parameter the result keeps (`retclo`) is taken `sink`, and each call hands it a copy, so the result is owned.
  - C.Elab mirrors every rule.
  - Test: `tests/closure_kept_by_a_combinator.nu`.
- **`nurl_str_get` is a proved library row** (AGORA-1337), `B.nurl_str_get_refines`: a bounded `strnlen` (`scanCap`), then one read inside the text. Its raw reads no longer keep the program's library calls stubs, so chaotic-showcase assumes nothing and all 35 of its functions are proved. Test: `tests/byte_of_a_text_by_index.nu`.
- **C.Elab builds chaotic-showcase's term itself** (AGORA-1338). It now reads, as the translator does:
  - a closure type with an option result or a `Vec` of an enum argument;
  - a `vec_at` of an enum of numbers that nurlc lends in place;
  - a `lent` interface's codes' union.
  The bundle's term is `Cert.elab`, with no `translation` row. Test: `tests/closure_over_an_arena_of_enums.nu`.

### Fixed

- **A closure of class `lent` handed to a library function that runs it** (`vec_each`) no longer gets a stub that hides the call: the stub is refused, as C.Elab refuses it, and the caller is assumed instead. Test: `tests/lent_closure_handed_to_a_library_callback.nu`.
- **A closure code's hold pairs taken from its calls** name its parameters by position: its captures are numbered first.

### Changed

- **The core reader sizes each word once** (AGORA-1333). Reading a core IR, `core_split_words` and `__cr_split_tabs` made every word an empty `String` and grew it byte by byte. Each word is now made at its size. `translate` costs 3.46 % fewer instructions over 44 core IRs (the four transport examples and 40 programs of the certify corpus), than before AGORA-1326, and its output is identical on each. AGORA-1326's payload check in `__payload_taken` keeps no list of the statements it reads.

### Changed

- **A payload lent and then handed to a `sink` is taken out of its enum** (AGORA-1326). A match's payload that calls read (lent, whole) and that the last statement naming it hands whole, once, to a parameter taken over is A2's match by value (`.taker`), not a lend. The verified checker refused such a function before: the move looked like a copy of a borrowed owner. This is the shape of a relay client handed to `transport_open_relay` after `relay_register` and `relay_set_timeout`. The translator's `__payload_taken` agrees with `C.Elab`'s `payloadTakenB`, and `elab_parity` reports 0 differences. The new test, `tests/payload_to_a_sink.nu`, has every function proved.

### Added

- **`fmodel` proves the equation of a recursive function that binds a literal** (AGORA-1296). The induction's statement already carried the store's block premises (`hsb`, `hids`), but the proof never introduced them, and its own call went through `call_step`. It now introduces them, and a call of a function whose equation takes them is taken by `call_step_s`, the function's own included. The refusal "its own call in a body whose equation takes its store's blocks" is gone.

### Added

- **`fmodel` proves the equation of a function that pushes to a `Vec` beside a literal** (AGORA-1296). It took Lean 560 s and 28.6 GB, refused; now 9.2 s and 1.9 GB. The shared simp set reads a `Vec` through `F.ownVec` and `F.takeVal`, and computes a drop's element check by `List.all_cons` and `List.all_nil` instead of turning it into a `∀` (`-List.all_eq_true`). The whole `fmodel` corpus runs in 1,403 s, against 1,519 s.

### Added

- **`fmodel` proves the equation of a function that binds a literal inside a loop's body** (AGORA-1296). The loop's relation states the store's block premises, which each round keeps (`F.BlkNone`, `F.BlkBelow`; the `rnd_hsb` and `rnd_hids` tactics). The refusal "a literal bound inside a loop" is gone.

### Fixed

- **`fmodel` proves the equation of a function whose loop has a constant bound, and of one that binds a literal beside a loop** (AGORA-1296). A loop's rounds read their slots through `A2.upd_same` and `A2.upd_ne` instead of unfolding `upd`, which nested one more `if` per slot each round. The wrapper from `main` keeps the function's term opaque (`attribute [local irreducible] vfnN`), so `whnf` no longer runs the function's loop itself. The "a loop in a body whose equation takes its store's blocks" refusal is gone.

### Fixed

- **`fmodel` proves the equation of a function whose loop is bounded by a parameter** (AGORA-1296): a loop's relation states the function's frame of variables (`b + nvars ≤ nv`), and the rounds' proof decides their bound checks (`F.ite_lt_pos`, `omega`) with the body's simp budget. Before, the rounds' proof of such a loop did not check.

### Added

- **`fmodel` proves the equation of a function that calls a literal-binding function beside its own literal** (AGORA-1296 step 6): `call_step_s` proves the callee's block premises over the store after the caller's literal, case by case on the literal's block.

### Added

- **`fmodel` proves the equation of a function that calls another beside a literal** (AGORA-1296 step 5): `F.Frame` states a run's blocks (`F.BlkFrom`), proved for every body by the new `blk_frame` tactic, and a literal's sweep after a call reads the callee's (`F.BlkSplit.of_from`).

### Added

- **`fmodel` proves the equation of a function that makes an empty `Vec` beside a literal** (AGORA-1296 step 4), with the new `view_alloc_step` tactic. A push or a fresh text beside a literal is refused with its reason.

### Added

- **`fmodel` proves the equation of a function that copies a literal's binding** (AGORA-1296 step 3): `F.Val.isView` is in the simp set of a literal-binding body, and the copy refusal is gone.

### Added

- **`fmodel` proves the equation of a function whose body binds two or more literals** (AGORA-1296 step 2). The frame of such a body is proved by the `sweep_frame` tactic, with `F.sweepL_view_alloc` and `F.BlkSplit`.

### Fixed

- **`fmodel`'s equation for a function that calls another is proved** (AGORA-1296). After the call the caller's next step needed `F.ite_lt_pos`, now in the simp sets. A caller of a literal-binding function takes the store's blocks as premises and hands them on (`call_step_s`).

### Added

- **`fmodel` proves the equation for every argument of a function whose straight-line body binds one literal** (AGORA-1283). The `«f.body»` lemma takes the store's blocks as premises (`hsb`, `hids`), and `model_f_eq` discharges them with `call_step_s`. A text's length (`nurl_str_len`, read in place as `.slen`) no longer counts as a call with no equation. Refused with their reasons, for now: a loop, a push or a fresh text beside a literal (a second literal, a copy of the binding, an empty `Vec` and a call are covered by the entries above).

## [0.8.0] — 2026-12-15

### Changed

- **Carry raw-text nullness across edges, joins, and loop back-edges** (AGORA-1212, AGORA-1213): `TvMeta` now carries `raw_null` (intersected on CFG join), `raw_unk` (unioned on CFG join), and `reg_null` (intersected on CFG join), replacing the function-wide `raw_init`/`raw_init_used`/`raw_ld_null` approximations. Pre-store `__nurl_rawstr_release` calls in loops validate when entry and back-edge both prove the slot null; loads right after a slot's own release get a proven-null register identity (`reg_null`) rather than failing as a read of a released slot; and storing a proven-null register into a raw slot propagates the null fact (while refusing overwrites of live owners).
- **Worklist the AGORA-1206 whole-function closures and scope bare `ret_owned=str` to declared runtime callees** (AGORA-1218): `tv.nu` builds one integer def-use graph in a single pass and propagates `raw_alias`, `jf_regs`, `raw_owncp`, and `raw_mem_ld` by O(N + E) worklists instead of quadratic rescan loops; `llvm_ir.nu` tracks module `def_fns` and `decl_fns` so bare-symbol `ret_owned=str` summaries in `tv_core.nu` match only declared external/runtime callees (not functions defined in the module).

### Added

- **Drops.lean places calls through a closure package (`SK.callc`)** (AGORA-1248): `tv_embed.nu` reads `.callc x c j σ zs s` as `D.Tie.SK.callc`, its hand-overs and `callsHlB` keyed on the interface `σ`'s parameters after the receiver (`__te_psig`); `.callcE` (the environment handed over) stays unread. Six closure certify programs now embed (`Cert.drops_embedded`): the mains of `clo_called_in_a_loop`, `clo_changes_a_captured_vec`, `clo_no_captures_two_arguments`, `clo_number_capture_called`, `clo_string_captured_and_read_after`, and `clo_two_captures_passed_to_a_function`'s `twice`.
- **Drops.lean places destructor-bearing bindings (`letdMake`, `letdVar`, `scopeD`)** (AGORA-1245): `tv_embed.nu` reads `.letd x f r s` (with `.pair`, `.pack`, `.inl`, `.inr`, or `.var` right-hand sides) as `D.Tie.SK.letdMake` / `D.Tie.SK.letdVar` wrapping `D.Tie.SK.scopeD`, mirroring `dvarOps` and `SK.callsHlB`. `tools/ncore/certify/destructor_reads_a_view_of_a_live_source.nu` (`2/2`, `_nurl_main`) and `tools/ncore/certify/destructor_frame_left_by_an_early_return.nu` (`3/3`, `__nurl_fn.pick`) now embed (`Cert.drops_embedded`).
- **Drops.lean places channel creation, send, receive, and close (`letChanNew`, `letChanSend`, `letChanRecv`, `letChanClose`)** (AGORA-1242): `tv_embed.nu` reads `chan_new`'s 4-`letv` desugaring (`.new` / `.lit 0` / `.pair` / `.lockNew`) as `D.Tie.SK.letChanNew` and `.chanSend`/`.chanRecv`/`.chanClose` as `D.Tie.SK.letChanSend`/`letChanRecv`/`letChanClose`, mirrors `D.Tie.SK.callsHlB` for heapless-element channels, steps empty diamonds in `__te_succ_on`, and aligns branch-arm endpoints when an arm's binding/scope stays at the join point. `tolean.nu` folds `chan_new`'s temporary move via `__new_s` (matching `C.Elab.letvS`). `tools/ncore/certify/chan_int_sent_and_received.nu`'s `_nurl_main` now embeds (`1/1`, `Cert.drops_embedded`).
- **Translation validation models run-time raw-text hand-overs (`select` on `nurl_ret_owned_get`)** (AGORA-1209): `tv.nu` ties `nurl_ret_owned_get()` and its `icmp ne/eq 0` to the immediately preceding raw-pointer call in the same block (invalidated by any intervening call or block boundary), allocates one virtual slot per hand-over keyed on the call result so repeated `select`s share one owner, and tracks non-escaping local shuttle `alloca i8*` slots in `TvMeta` (intersected on CFG join, cleared on non-hand-over stores) so every load aliases the same owner. `raw_strings_held_in_a_vec`'s `main` now validates as `proved-path-model` (certify-gate unsupported own functions: 13 -> 12).
- **Drops.lean places a `vec_free`** (AGORA-1196): `tv_embed.nu` reads `.free x` as `D.Tie.SK.free x r`, the hand-over of the slot's block through the register `r` the graph loads it into, and records the register in the function's `fregs`. A function that frees a `Vec` it owns embeds; it was refused with "SK.ofStmt does not read its body: a statement (.free …)".
- **Drops.lean places a call given a `Vec` after a borrow of it** (AGORA-1196): a chunk stops short of a later hand-over's load (`read s; copy r s` with `r` sunk after it), which it used to take, so the call's chunk could not shadow its `sink`.
- **Drops.lean places heapless `.pair`, `.pack`, `.inl` and `.inr` bindings** (AGORA-1194): `tv_embed.nu` reads `.letv x (.pair y z)`, `.pack … y …`, `.inl y …` and `.inr … y` as `D.Tie.SK.letMake` (`put x`, `own = false` on the result and operands), mirrors `D.Tie.SK.callsB` on `sink` and in-frame `inout` call arguments, and mirrors `D.Tie.startB`'s allowance of heapless owned return slots (`resOwn = true`, `own = false`). Over the certify corpus, embedded functions rise from 36 to 43 (`struct_fields_read`'s `main`, `struct_raw_text_field_viewing_a_string`'s `main`, `struct_raw_text_field_handed_to_a_reader`'s `main`, `string_grown_by_a_field_byte`'s `main`, `clo_two_captures_passed_to_a_function`'s `main`, `clo_returned_with_a_number_capture`'s `mk_add`, and `option_built_and_matched`'s `pick` now embed).
- **Drops.lean places a match arm that lends its enum's payload** (AGORA-1196): `tv_embed.nu` reads `.letv x (.getl y)` and `.letv x (.getr y)` as `D.Tie.SK.letLend`, as `D.Tie.SK.ofStmt` now does. A function that matches a result parameter embeds; it was refused with "SK.ofStmt does not read its body: a binding of .getl".

## [0.7.0] — 2026-12-11

Requires NURL 0.101.0: a raw runtime text's binding is now released through `__nurl_rawstr_release` (AGORA-1206), which this version's translation validation reads.

### Added

- **A2 has recursive enums and structs, and the certificate translates data enums** (AGORA-1187): `mus` / `mup` / `rv` and `fold`, variants' payloads as nested sums. The toolchain's 0.101.0 changelog has the details.
- **Library calls the translator has no body for are assumed stubs**, named in the ledger, so a program that calls one translates its own functions instead of failing as a whole (AGORA-1187).
- **A Slice nurlc marks lent is a lent result**, in the translator and in C.Elab (AGORA-1193).
- **Translation validation reads a raw text's release** (`__nurl_rawstr_release`, AGORA-1206) and refuses the shapes it does not model.
- **The host's canvas and audio calls are constructs** (AGORA-1187), in the translator (`__intrinsic_`: `__host_num`, `__host_vec_read`) and in `C.Elab.intrP` (`intrHostP`):
  - `canvas_sleep`, `canvas_should_close`, `canvas_close`, `canvas_mouse_x`, `canvas_mouse_y`, `canvas_mouse_btn`, and the audio reads and `audio_out_open`: the reads of their numbers, then a number the model does not track;
  - `canvas_open`: a panic or nothing, then a fresh `Vec`;
  - `canvas_present` and `audio_out_push`: the read of the `Vec` they are lent.

  A call with another operand count is refused. Each call has an `assumed` row in `B.summaryTable`. A program that opens a window, sleeps and presents now translates `main` whole: over `examples/`, proved own functions went from 40 to 89, and seven canvas and audio programs have every function proved.

### Known issues

- `nurl-cert certify examples/find_clone.nu` ends in a verdict error ("LLVM drop validation failed … unconditional drop of released, sunk, or borrowed slot" in `scan_lines`) where 0.6.2 called it unsupported (AGORA-1206 follow-up).

## [0.6.2] — 2026-12-10

### Added

- **Drops.lean places each validated function's body in its graph** (AGORA-1127, formal/D/EmbCert.lean). `tv_embed.nu` reads each function's body off Program.lean's term as `D.Tie.SK.ofStmt` does. It then searches the graph, read through the function's slot map, for the positions `D.Tie.embBX` takes. A chunk's emitted operations are the fewest on the straight line from its start that shadow its ideal ones (`shadowB`), plus the quiet ones after. A branch starts at a block with two successors, and its arms end where they join. A loop's promise is grown to a fixpoint. A block's end is where its body ends and every exit lands. The whole body must end at a returning block's end (`retAtB`: a block with no successor whose `isRet` is set, as `D.PathIn.ret` ends a path; `FnEmb.Holds` states it as `D.Tie.RetAt`). The record (`D.Tie.FnEmb`) is checked by mirrors of `shadowB`, `wk` and `embBX` that evaluate as the kernel does, with the kernel's work counted. Drops.lean states only a record that passes within the bound (`TE_COST`) and whose text is at most 4 KB (`TE_REC_MAX`: Lean elaborates a record at about 60 ms a kilobyte). A body that nests statements more than 456 deep gets no record (`TE_DEPTH_MAX`: each level is at least 9 bytes of positions, so its record could not fit in 4 KB). A record writes a set of numbers below n as a mask of n / 4 hex digits (`__te_mask`), and a number in Program.lean has no bound of its own, so two guards run before any mask is made. Once the body is read, a term whose `nvars` is 4 × `TE_REC_MAX` or more gets no record (`its record is too long to state`), nor does a body that names a variable at or past `nvars` (`variable N of its body is past the term's nvars`). The variables checked are those the record keeps: the bound variable of each binding, scope and assignment (`x` of `.letv x (.view y)` too), the source of a `.var` binding or assignment, and a call's arguments. The `y` of `.letv x (.view y)`, which the record does not keep, is not checked. Once the graph's slots and the entry's set are listed (as numbers, before any mask), a slot numbered 4 × `TE_REC_MAX` or past gets no record either (`its record is too long to state`). A binder of 10^12 in a bundle's Program.lean, its hash updated, made verify reserve 2.5e11 entries for one mask and abort; it is now refused at Drops.lean in well under a second (nurl-cert_test.sh). That depth is measured by a walk with its own stack before any part of the search recurses, so the selftest's functions of 3000 and 2000 statements certify as before. A body with more than `TE_REC_MAX` / 5 statements (`.seq`, `.letv`, `.letcall`, `.assign`), or one whose SK read has more than that many nodes, gets no record either, since each node is at least 5 bytes of positions; the statements are counted before the body is read, and the nodes before the search runs. The body is read in place: a node is the byte its text starts at, and one pass over the body checks its brackets and records where each group closes. A part is found when it is asked for, so a body `SK.ofStmt` stops in early costs that pass and the prefix read. Each stated record gets one `decide +kernel` under the default profile (kernel), and `Cert.drops_embedded` is their conjunction through `FnEmb.ok_sound`. Under the fast profile a record gets `native_decide`, which trusts compiled code: `Cert.drops_embedded` then rests on `Lean.ofReduceBool` too, as the verdict does there. verify names the bundle's profile (the manifest's `profile`) on its `the profile is kernel or fast:` line, with what decides the verdict and the records. A function with none is listed as `-- not embedded: <name>: <reason>`, a graph with no slot map too (`its graph has no slot map`): the others still embed, Drops.lean gives that graph a map with no slot, which no record reads, and states no `drops_lowered`. Certify prints `embedded: k/n` over the validated LLVM graphs, as the records are (a function and its `.ctl` body are two), and names `Cert.drops_embedded` only when k > 0. `tv_slot_maps` now also gives each function's index in A2's `Prog` (`TvMaps`). When a function embeds, Drops.lean imports `Program` and `D.EmbCert`, and lean.nu accepts that template; otherwise the template stays `import D.Rename`. `cert_drops_proved` also asks `Cert.drops_embedded`'s axioms. Coverage: 295 of 2078 validated functions over the five corpora, 295 of the 1633 that are not stubs. The skip reasons are listed in changes/unreleased/t1127-embedding-in-drops.md. Its cost is under Performance below.
- **The search goes on past a panic branch** (AGORA-1127). A division's checks (by zero, and the least value by -1) branch into blocks that panic, as other checks do, and the body's straight line never takes them. The search used to stop at any block with two successors, so a function with such a check was searched in full and then given no record: its body did not end where the function returns. It now goes on into the one successor from which a returning block is reachable (`__te_succ_on`, over each function's live blocks, found once before the search). The walk `D.Tie.wk` takes any successor, so the kernel checks the record as before. Over the five corpora 289 of 2026 validated functions embedded with it, up from 278: examples/ 9 to 11 (gcd.nu embeds all four of its functions) and compiler/tests/ 173 to 182. Lean accepts every record stated, and the verdict tables are unchanged.
- **A view binding is read, and a function that cannot embed is ruled out before its body is read** (AGORA-1127). `tv_embed.nu` reads `.letv x (.view y)` as `D.Tie.SK.letView`, a binding that owns nothing and makes no emitted operation. Before a body is read, one pass over its text with nothing built rules out a function that cannot embed. That is a function the translation assumed: its term is a stub (`.seq .skip .panic`), not its body. It is also a statement or right-hand side `SK.ofStmt` has no form for, and a binding to a new value of a variable no slot of the graph is tied to. An ideal `new x` is matched only by an emitted `new x`, which the graph read through the map names only for a slot tied to `x`, so no search can place it. Last, it is a body whose positions alone outgrow `TE_REC_MAX`: each `.seq`, `.letv`, `.letcall` and `.assign` adds at least 20, 50, 70 and 12 bytes of positions (`TE_LB_*`, a little under the shortest text written for them). The pass reports the first of these it meets, in the order the read would. The signatures are read only once a function is past the pass. Where each function's definition starts, and whether it is assumed, are read once with the slot maps' counts (`cert_fn_nvars`, carried in `TvMaps`), not by a second scan of Program.lean. The reasons read `variable N is bound to a new value no slot of the graph makes` and `its term is a stub (def assumed)`. A function ruled out costs that pass and its reason line: on ecdsa_p256_wycheproof, Drops.lean's embedding part costs about 0.07 % of certify's and of verify's instructions (measured by running it ten times over), against about 0.7 % before.

### Performance

- **An embedding costs Lean 60 % less, and its check builds none of D's modules about A2's steps** (AGORA-1127). On gcd's bundle (4 functions embedded), the embedding part cost Lean 2.36 G instructions over main's 5.93 G: 1.36 G to elaborate and compile the records, 0.98 G for the four `decide +kernel`, and the import of D.EmbCert +40 MB of RSS; the check's `lake build` walked all of D's simulation (+0.15 G a run), and nurl-cert's search and emission were 22 M. Outside the fast profile the records, `dropCFGs` and `dropMaps` are `noncomputable` (the kernel reads them; only `native_decide` runs code), and a record writes each position's promise as two masks (`(nat_lit 0x…, nat_lit 0x…)`, `D.Tie.SM`) and the entry's and end's sets as `D.Tie.ofMask` of one, where a list elaborated at about 1 M instructions a slot: 0.27 G. The kernel checks with the masks as they are (`D.Tie.shadowM`, `D.Tie.SM.leB`): 0.62 G for the four decides. D.EmbCert exports only the definitions its check reaches (`D.EmbDefs`) and imports only the theorems `ok_sound` rests on (`D.EmbCheck`): +2 to +4 MB of RSS, and the check's `lake build` +7 M. The search copies its sets with `vec_clone`, updates the shadow's sets in place and finds the shadow over every prefix of a chunk's straight line in one walk, a tail over the ideal operations per prefix (a walk per prefix was quadratic in the line's length), and no prefix keeps sets: a prefix's tail changes the walk's sets in place and puts them back (`__te_undo`), answering only whether it shadows, its steps and, where the end and its promise are given, whether its sets keep the promise; the one prefix the search takes is walked again for its sets. A copy of the sets per prefix held memory quadratic in the line's length (N prefixes of a line that touches N slots): 13 M. Against main's binary (under `setarch -R`; the whole run counts Lean too): over the 86 programs of the certify corpus, certify and verify together run 1.4 G fewer instructions (-0.18 %) with the sum of their max RSS unchanged; a bundle that embeds nothing runs fewer, its graphs no longer compiled (vec_push_len -0.8 %, joins_each_freeing_a_different_vec -2.9 %, math_basic -2.2 % and verify -4.5 %, ecdsa_p256_wycheproof -0.2 %, with its own process within +0.12 %), and one that embeds about 0.1 G a run per function. Medians of 3: gcd's certify +12.6 % (+2.8 % in nurl-cert's own process), +0.2 s and +1 MB; gcd with 20 more functions like its `lcm`, all embedded, +16.3 % (0.13 G a function, where one more such function costs main 0.74 G); gcd with main's loop three times over, its `main` now embedded too, +14.6 %; while_loop_summing +4.7 %; http_binary_body (one function embedded) +0.2 % certify and +0.7 % verify. Records whose text no longer exceeds 4 KB embed 4 more functions.

### Fixed

- **Two certify runs no longer build formal/ at once** (AGORA-1127). Before Lean reads a bundle's imports, certify and verify run `lake build` of them in formal/, and Lake does not build one workspace from two processes at once. Two runs that found the same module not built (one an earlier build had not made, as `D.EmbCert` in a CI cache from before it) both built it, and one's build could fail on the other's files half-written: that run checked its Drops.lean's imports as not its sources', checked the rest again without Drops.lean, and so gave its functions `unsupported` (the certify CI job counted 14 unsupported own functions over the certify corpus where main counts 12; certifying six programs that embed at once with D.EmbCert's build removed lost one Drops.lean in 3 of 9 rounds). A run now holds `formal/.lake/nurl-cert-build.lock` (`pfile_try_hold`) through its `lake build`, waiting for it, so a later run finds the module made (0 of 6 rounds). Lake holds it too (`pfile_keep_in_children`): a run killed while lake builds leaves it with lake, and the next run starts no lake until that one has ended. On POSIX the hold is flock(2) on the open file. On Windows, where a LockFileEx lock goes with the process that took it, it is the lock file opened sharing nothing, whose handle lake inherits; lake also runs tied to the run there (`process_run_tied`: a job object killed when the run ends), so a killed run's build stops rather than goes on alone. `tools/tests/test_windows_process.py` kills the first of two such runners (the probe standing in for lake) while its build runs: the second build starts only once the first is gone, and with a hold lake does not inherit (the control) it starts beside it. A lock file the run may only read is held as it is. A run that cannot have the lock builds nothing: lake runs with `--no-build`, so a build that is the tree's is checked as before, and a stale one fails closed with the reason (`cannot lock formal/.lake/nurl-cert-build.lock … without it nothing is built`). Before, a run whose lock file could not be made ran lake unlocked, taking that for a workspace lake cannot write either; but a `.lake/` that takes no new file may still let lake write `.lake/build/`, and two runs there built at once. nurl-cert_test.sh certifies against such a formal/ with D.EmbCert's build removed: the module is not built, and the run checks the rest without Drops.lean. The kernel lets go of the lock when its last holder ends, killed or not. certify.yml and certify-coverage.yml also build `D.EmbCert` with the checker's other modules.
- **`interp` and `fmodel` refuse an operator whose operands are not of the type it computes at**. Both read a binary operator's operands at the first operand's type, so an IR that left one operand of another integer type unconverted computed what the binary does not: nurlc's values IR did so for a field (`== . x a . x b` on an `i8` -1 and a `u8` 255, true in the binary, false in `interp`) and stated a bitwise operator's result unsigned over signed operands. nurlc converts both now. `interp` checks each function's binary computations once, before its first run: two number operands of different types, or an operator whose stated type is not theirs (a comparison states its `i1`), refuse the run, naming the operator, the types, the function and the line (`interp-unsupported: operands of another type than the operator's: eq i1 of i8 and u8, in main at p.nu:5`). The values translation behind `fmodel` refuses the same computation with its operands' names. Over compiler/tests/, examples/ and the certify programs no IR of the current nurlc is refused: `tools/ncore/interp.sh` still has 190 programs that agree and none that disagree. `nurl-cert_test.sh` checks the refusal on an IR with the conversion taken out.
- **Drops.lean's slot maps name A2's variables as Program.lean numbers them** (AGORA-1127). `tv_slot_maps` took a slot's core-IR variable id for its A2 variable, but the translation numbers a function's variables differently: a parameter keeps its id, the result is variable `np`, any other variable is its id + 1, and a closure's code is numbered afresh (`vmap`). Each map's count was the core IR's, below the term's `nvars`, so a slot tied to no variable could get the number of one of the term's temporaries. `tv_slot_maps` now numbers each function as the translation does (`tolean_num`, an `A2Num`: the translation's module of the core IR and its `__fn_sig_init`, no term built), with the term's own `nvars` read off Program.lean (`cert_fn_nvars`: the definitions in order, none past the first that is not the next, so the work never follows an index), and maps through that. A map counts the term's `nvars`, and a slot tied to no variable gets a number past it. An assumed function's stub has `nvars := 0`, so each of its slots gets a number of its own. A function with a cursor the translation may split (`__split_ok` at any `assign` of the body; `ren_k`: one core variable, two A2 variables) gets no map, and a bundle with such a function states `drops_safe` without `drops_lowered`. It states no `dropMaps` either unless another graph embeds: then `dropMaps` is written, with an empty map (no slot) for that graph, which no record reads. `verify` makes the same maps from the bundle's Program.core and Program.lean, with no second translation; a Program.lean swapped for a term with other counts, its hash updated, now fails a plain verify at Drops.lean (before, only `--rebuild` saw it).

## [0.6.1] — 2026-12-07

### Fixed

- **A store `tv` cannot place no longer counts as a store into no slot** (AGORA-1141). 0.5.1 made a load out of a field of a local slot read as that slot's value: outside the frame when every store into the slot's memory, whole or into a field, stores a value from outside. It found those stores by following each store's address back through `getelementptr` and `bitcast`, for at most 32 steps. An address it could not follow, past those steps or through a `phi` or `select`, counted as an address outside every slot, so a store of a local pointer into the field went unseen. The load then read as outside the frame, and an owning store through it validated as a hand-off (CodeRabbit on github#2615). An address is now followed as far as the function's definitions reach, and one that ends in a `phi`, a `select`, a definition of any other kind or a line it cannot read may be into any slot: a slot with such a store is not outside. A global, a parameter, a load, an `extractvalue` and a call's result are still no slot's address, the premise the whole-slot rule always had.

## [0.6.0] — 2026-12-06

Reads the core IR of a nurlc with AGORA-1108's `ty` and `arm` lines (an unsigned type keeps its name; `arm <variant> ?`). With an older nurlc's IR, `tv` reads as before, but `interp` and `fmodel` again take a `u64` field for signed and a guarded arm for one taken on its variant.

### Added

- **`interp` runs aggregates, Vecs, Strings and closures** (AGORA-1108). It now runs struct, enum and option literals, payloads, `/field` places and `match`, and closures with their captures (a capture by pointer is refused). It also runs `Vec` and `String` at their library calls, modelled as `stdlib/core/vec.nu` and `string.nu` define them (B/Summaries.lean's rows): new, push, pop, get, at, set, len, clear, push_str, clone, eq and the raw-text concatenations. The values-IR harness (`tools/ncore/interp.sh`) over compiler/tests/ and examples/ went from 18 to 189 programs that agree with the binary, with 0 that disagree. Eight examples agree: collatz, digits, fizzbuzz, gcd, greetings, points, primes and recursion. The harness now names them.
- What `interp` does not model it refuses (`interp-unsupported`), never guesses: a drop hook of the program's own (`% Drop T`, `T_drop`, an instance of a generic `G_drop [A]`) or a copy or share hook, whose calls the IR leaves implicit; an arm taken on a literal payload or a guard; a slice literal; a run that holds more than 16 M heap entries, items and bytes, raw texts included, with a join of texts refused before it is made (as one past 50 M statements already was); a `strcmp` of texts that differ, whose value C fixes only in sign. `nurl_str_eq` and `nurl_str_cmp`, which use only that sign, run at their API. `tools/ncore/interp.sh` checks the generic drop hook's, the growing text's and `strcmp`'s refusals.

### Performance

- **`tv` runs 0.8% fewer instructions on nurlc's own IR** than 0.5.1: 68.14 G against 68.70 G (callgrind), wall time 6.73 s against 6.76 s (the mean of eight interleaved runs each), peak heap 145.82 MB against 145.84 MB (massif). The arm regions mark each branch's reach with a generation in two arrays made once per function. Before, they made and cleared two arrays the size of the function for every `then_` / `else_` branch, and read every block back. An LLVM word is told from a constant by its first byte before any comparison, where a type met six. A call's line is parsed for a lent result only when its callee lends whole.

### Fixed

- **A binding of a call that lends its argument back whole is a view** (AGORA-1126). `tv` took the result of `fwd` (`@ fwd String x → String { ^ x }`, tolean.nu's `__lends_whole`, with a result of an owning type) for a fresh block of the caller's own. It refused the caller that binds it with no drop flag, which is what nurlc emits: `string_lent_back_by_a_forwarder`'s `main` is now proved-path-model, and Phase D's unsupported count is back to 12. Worse, it validated a caller that released both the owner and the view, a double free. The bound result is now the lent argument's slot, with no drop flag on any path (formal/D `XInv.end_flag_down`). Releasing it is a mismatch, storing it into a slot that releases is refused, and a lending callee that hands back anything but the block it lends is refused. A lending callee that returns a constant is refused too. A view is of one argument's block, and a read through it after a branch validates (`across`). A borrowed slot that two paths give views of different blocks holds a view of either (`bor_val` -2, with each candidate). A read of it reads every candidate, and a return of it must lend every one (`ppick`, a summary lending only `a`: refused), where before the join kept whichever path it met first. The selftest has sixteen new tamper cases. Over the certify programs, compiler/tests/ and examples/, tv validates 5 functions more and refuses 5 fewer, with the same 7 mismatches. On nurlc's own IR the counts are unchanged (4104 validated, 10 unsupported).
- **A read of a result lent back from either of several arguments reads each of them** (AGORA-1126). `tv` tracked no block for the result of `pick a b` (lends whole, both arguments), so a read of it validated even after both `a` and `b` were released, as on 0.5.1. A read now reads every argument the result may be a view of (each argument's slot, kept for the function in `TvPtrInfo`, never cloned per block), and is refused once any may be gone. A binding of it with no drop flag is a view of each (the call's arguments, or the candidates of a borrowed slot it is loaded from), so `string_lent_back_by_a_forwarder`'s `main`, which binds `pick`'s result, is proved-path-model. A view of several handed to a function that lends its one argument back (`fwd q`) gives a result that is a view of each too. Before, the result had no identity, and a read of it validated after both blocks were released. An argument with no slot the walk knows makes every read of the view refused. A loop that gives such a slot a view of one block joins drop states the model cannot join: it is refused (`loop_either`), where the probe of the join reported a false mismatch, and a loop header whose slot is already of either no longer counts as changed on every visit. Every read of a register that may be a view of several checks each candidate, also where a successor kept a direct slot from an earlier visit (once a block adds a candidate, every block lowered before is lowered again, not only its successors; a block already queued is not queued twice, and these lowerings do not count toward the bound on a loop's visits, so sixteen branches each binding `pick`'s result validate, `picks_in_turn`; a function with no view of several is lowered as before). A `__nurl_cloneif` that does not clone and a `select` whose choice is known pass the candidates on, a `select` between such views whose choice is not known is refused, and a load of such a view stored into a slot that releases is refused: on 0.5.1 a read through the no-clone or the `select` and a release of a slot given the view validated, a use after free and a double free. A phi of such a result is refused like a phi of any tracked value.
- **`interp` copies a `vec_get` element only when it is held by reference**: a number equal to a heap handle was copied as if it were one (AGORA-1108). Its String models read the bytes in place, where they cloned them on every call.
- **`interp` keeps a copy at `vec_push`, `vec_set` and `vec_put`** (a store keeps a copy of the element, docs/MEMORY.md), and **compares a number pattern at the scrutinee's width** (255 is an `i8`'s -1) (AGORA-1108). A String read out of one Vec and pushed into another was shared, so growing it through the first changed the second. compiler/tests/vec_keeps_a_copy_of_a_borrowed_string.nu and match_pattern_compared_at_the_scrutinee_width.nu check them.
- **`interp` stores an item of a struct or enum literal as its field's or payload's type**: 257 in a `u` field read back through `# i` was 257 where the binary gives 1 (AGORA-1108). compiler/tests/literal_items_narrowed_to_their_fields.nu checks it.
- **`interp` and `fmodel` read a `u64` field as unsigned**: the core IR's `ty` line now names it so (AGORA-1108).
- **`fmodel` refuses an option's arm taken on a guard**, which it read as taken on `T` alone (AGORA-1108).

## [0.5.1] — 2026-12-05

### Fixed

- **`tv` follows a field read out of a local slot by its own load** (AGORA-1141). nurlc now reads a field of a struct binding in place, `getelementptr` and a load of the field, instead of loading the whole struct and taking the field out with `extractvalue`. The pointer-root analysis knew only the whole load: a pointer read out of a parameter's spilled slot (`. h ctl` of an `Rc`) was untraced, and `rc_set`'s store through it was `unsupported`. An address that `getelementptr` / `bitcast` lead back to an alloca is now read as that slot. Its loaded value is from outside the frame exactly when every store into the slot's memory, whole or into a field, stores a value from outside.
- **A load of a whole slot counts the stores into its fields** (AGORA-1141). It counted only the stores of the whole slot, so a pointer stored into one field of a slot that otherwise held a parameter read as the parameter's.
- On nurlc's own IR, `tv` validates 4103 functions with 10 unsupported (4102 and 11 on the IR nurlc emitted before). nurllama's counts are the same on either IR. The selftest's `a_struct_field_put_in_a_literal_beside_a_tracked_clone` mutant takes the Pair's field from its field load.

## [0.5.0] — 2026-12-03

Requires NURL 0.98.0 (`nurlc --emit-core=values` and core IR version 3).

### Added

- **F.model: the functional model** (AGORA-1022, AGORA-1111). `nurl-cert fmodel <prog.core>` writes a program's model from its values IR. The model holds a readable `Model.<f>` for each function, `model_main_eq` (main's run ends as `Model.main` says), and an equation for every argument of each numeric function. `certify --model` adds the claim F.model to a bundle (Model.core and Model.lean, proved by Lean), and `verify` makes Model.lean again and proves it again.
- **`nurl-cert panics`: the places a program can stop with an error** (AGORA-1023). It lists every division, shift, cast, inline check and runtime call that can panic in a function reached from `main`, each with its call chain from `main`. A runtime call counts as non-panicking only when `nurlc --may-panic=` says so.
- **`nurl-cert interp`**: an interpreter of the values IR, a test device (AGORA-1021).
- **A struct of the program's own with a raw-text field certifies**, its field read as a view (AGORA-1101).
- **The kernel builds the term of a function whose owning result lends a parameter** (AGORA-1116).

### Changed

- **Certificate schema `nurl-cert/3`**: F.model follows N.cap among the claims, and `hashes.model_core` and `hashes.model_lean` are added (AGORA-1022).
- Reads core IR version 3, where a literal `vec_at` index is the operand `c<n>` (AGORA-1120).

### Fixed

- **A lent result read after its source's drop is refused** (AGORA-1129). Before, the certificate covered it.
- **`panics` lists a cast stored into a struct field** (#2583).

### Performance

- **`nurl-cert tv` is about twice as fast**: drop validation's register liveness was quadratic (AGORA-1128).

## [0.4.0] — 2026-12-02

Requires NURL 0.97.0.

### Fixed

- **The coverage table's separator has a cell for every status column, and `coverage.sh` runs in CI.** When `conditional` was added as a column, the `own functions` table kept seven separator cells for eight columns, so it rendered broken. The separator is now made from the column list. `tests/coverage.sh` was committed without its executable bit, so certify.yml's coverage step and the nightly certify-coverage.yml never ran it. Both read green: the container's `sh` has no pipefail, and the `tee` after it succeeded. Both steps now run under bash with pipefail.
- **A re-certify replaces its bundle whole, never file by file** (AGORA-1089). certify deleted the old bundle's files in `--out`, then wrote the new ones. A certify that stopped in between (nurlc refused, Lean was missing, the disk filled, the run was killed) left neither bundle. It now writes the new bundle into `<out>.new` beside it, and only when its manifest is there, the last file it writes, renames the old bundle to `<out>.old`, the new one to `<out>`, and removes the old one. So `--out` holds the previous bundle or the new one, whole, except between the two renames. There `--out` is briefly absent: a `verify` at that moment finds no bundle. A run stopped in that gap leaves the old bundle at `<out>.old` until the next certify puts it back. A refused program still replaces the bundle with its own, whose manifest says refused.
  - A certify that finds `<out>.old` and no `<out>`, left by a run stopped between the two renames, puts the old bundle back first.
  - One certify per bundle at a time. A run holds an exclusive lock on `<out>.lock` throughout, so a second run naming the same `--out` stops at once (`another certify is writing this bundle`) and touches nothing. The lock is the kernel's (flock, LockFileEx on Windows): it goes when the process ends, killed or not, so no stale lock is left. The `<out>.lock` file stays beside the bundle; it is never deleted. The nurlc and Lean a certify starts do not inherit the lock (the descriptor is close-on-exec, std/pfile), so a killed certify's children never keep the next run out. `--out`'s missing parent directories are made before the lock is taken, as before.
  - Certify replaces or removes a directory only when it holds nothing but the files a bundle has. That applies to `--out`, including one with a manifest, and to `<out>.new` and `<out>.old`. Otherwise it stops with an error naming the first other file. Before, only the bundle's own files in `--out` were deleted and other files stayed. Move such a file out, or point `--out` at a directory of its own.
  - The new bundle takes `--out`'s place only when its manifest was written whole. A file of that name being there is not enough.
  - A run whose Lean could not start (verdict `error`, "Lean did not check the claims") keeps the previous bundle. Its error is about the environment, not the program. With no previous bundle (no `--out`, or one with no manifest), it is written as before.
  - A file put into `--out` while certify ran sends the previous bundle back into place, and nothing is removed. One limit remains: a process that still has the old `--out` open, as its working directory say, and creates a file in it after that last check and before `<out>.old` is removed, loses that file with the old bundle.
  - A certify that fails before its manifest no longer leaves an empty bundle directory.
  - Test: `nurl-cert_test.sh` section 3j. A file beside a bundle and a foreign `<out>.new` are left alone. A certify whose nurlc fails leaves the previous bundle, and it verifies. A finished one leaves no `.new` or `.old` directory and no file of the bundle before. A refused program's bundle has no `Claims.lean` left beside its manifest. A second certify while one holds the lock (its nurlc held back) stops and leaves the bundle as it was; the first finishes and its bundle verifies. A certify killed while its nurlc runs leaves no lock behind. An `--out` under missing directories is certified.
- **A `vec_reserve`'s panic is in the certified term** (AGORA-1081). The runtime's `vec_reserve` checks the count it is asked for and the byte size the growth rounds it to (`alloc_count_add`, `alloc_size`), and panics when one does not fit, before it changes anything. The A2 form the translator wrote had no such run, so a `recover` around a reserve was checked on no panic path. The form is now `(.ite .any ⟨the regrow⟩ .panic)`, in the translator and in `C.Elab.elabIR`, and `B.vec_reserve_refines` is over the model with the checks (B8's `reserveZ`): a panicking reserve refines the panic arm, from the same store. `vec_shrink_to_fit`, a push and an append check nothing and keep their form (`B.growTo_bytes_fit`: their byte size cannot wrap). No verdict of the certify programs or the elab corpus changes; the translator and `elabIR` agree on all 4496 programs.
- **A loop that releases its element certifies** (AGORA-1060). A loop element released (`string_free`, `vec_free`) or handed to a declared `sink` is handed over with A2's `withElem`; after the release it is given an empty buffer, as nurlc's emptied slot reads, and the loop ends its container, which it takes over (AGORA-1073). Only where nothing on a path after the release names the element, so the stand-in is never read or written. `compiler/tests/loop_elem_free` and two hole probes that run clean go from refused to accepted; five new probes.
- **A function that keeps a raw-text parameter gets no stub** (AGORA-1091): its summary's `keeps=` is read as a `sink`, where the code keeps a view the caller's binding releases; a stub cannot say what it keeps. No verdict of the corpora changes.
- **A view handed to a function's raw-text parameter certifies** (AGORA-1074). A raw-text parameter the function only borrows is a view, `(.inp, (.slice .int))`, where it was a lent owner's buffer: a caller hands it its view, or a view of its owned text or of a literal's buffer. `` same v `abc` `` with `v` from `string_data` was refused; it is accepted with `Cert.elab`. Two new certify programs (one accepted, one refused twin). A function that gives a global anything but a number or a constant gets no stub (a conditional certificate accepted a caller of such a setter on an assumption the setter does not keep): its program is `unsupported`.
- **Two programs nurlc rejects are no longer proved safe** (AGORA-1076). A raw string captured by a closure is never moved into its environment (codegen copies its pointer; the binding's scope releases it), so a closure handed back over a local raw string is refused, as nurlc refuses it. A fresh raw string handed to a parameter its callee keeps (`vec_push [s]`, or a function whose summary says `keeps` / `escapes`) is `unsupported`: nothing releases it, which the model cannot say. `coverage.sh` fails when a hole probe nurlc rejects has `M.safe` or `M.leak` proved.
- **A loop that changes its element certifies** (AGORA-1009). Where the body changes the element, each round hands it over with A2's `withElem` and gives it back after the body, in place of a view the element could not be changed through. Nested loops work too: formal C's checker now takes a `withElem` body that holds a loop. Two more hole probes that run clean certify.
- **A cursor over a local owner handed to a function certifies** (AGORA-1009). Handed to a parameter its callee does not declare `inout`, the cursor is the owner handed on, since it shares the owner's handle. `C.Elab.elabIR` builds the same term. One more hole probe that runs clean certifies.
- **A cursor over a local owner stored by value certifies** (AGORA-1009). Its first store moves the owner through it (`.taker` for a match's payload), and a later store copies from where the value went. This is nurlc's hand-over; before, the checker refused the stored borrow. `C.Elab.elabIR` builds the same term. Three more hole probes that run clean certify.
- **A cursor given a value of its own certifies** (AGORA-1009). A `: ~` cursor of a `Vec` or a `String`, bound once and then given a fresh value by its only `=` in the same list, owns that value from there. The rest of its list now reads a fresh A2 variable bound to it, where before the owner was assigned to the cursor's borrow and the checker refused it. `C.Elab.elabIR` builds the same term. Two more hole probes that run clean certify.
- **A parameter, or a `: ~` cursor over one, stored into a literal the function keeps certifies as the copy nurlc makes** (AGORA-1009). nurlc copies a borrowed `Vec` or `String` named in a literal it does not hand back as it is (agora #824). The translation put the borrow itself into the owned struct, which the checker refused. It now gives the literal a fresh `Vec` that a loop fills from the source (`.new`, then `.at` and `.push` per element), bound around the statement, and `C.Elab.elabIR` builds the same term, so `Cert.elab` still covers it. Four hole probes that run clean now certify; no other verdict of the hole sweep or the certify programs changes. `elabIR` reads a variable's `v` line from a list kept last to first (`CoreFn.rvars`) instead of reversing the list each lookup, and compares a line's words as numbers where it looks for one variable, and the translator builds a function's copy tables once (`__ft_build`), so certifying the 62 certify programs takes 0.016 % fewer instructions than before (304.16 G against 304.21 G, `perf stat -e instructions:u`, program by program: 40 fewer, 22 more), with the same summed peak memory within the runs' noise; certifying nurlc itself takes 70.12 G against 70.16 G (−0.06 %), peak 285 MB both.
- **A package that has dependencies certifies, and a bundle holds no path of the machine it was made on** (AGORA-1032). certify ran nurlc from the standard library's root, from where a package's `deps/<name>/…` imports never resolve, so no package with dependencies got a bundle (21 of the 49 `packages/*/src/main.nu`). It now runs nurlc from the program's root, the directory it is started in or `--root DIR`, as the build does, with `--stdlib` handed to nurlc as `$NURL_STDLIB`. Every file in a bundle is named relative to that root: `src/main.nu`, `deps/<name>/…`, and `stdlib/…` for the library. Before, the names were absolute paths of the machine that made the bundle. So the same package certifies to the same bundle wherever it lies on a machine. Across Linux and Windows, Program.core, Program.lean and the other Lean files were byte-identical for the 40 packages compared, and the manifest was identical except `hashes.llvm_ir`, the host target's LLVM IR hash. A file outside the root certifies nothing, and verify fails a manifest naming a machine's path and reads the sources under its own `--root`. Coverage rows record their `lines`, so `nurl-cert coverage` reads no source file. Certify again any bundle made since the `nurl-cert/2` schema bump.
### Added

- **`string_push_char` and `slice_byte` are proved library rows** (AGORA-1015). A function that calls either was `unsupported` (`call of …, not in the program`): 342 functions of `packages/` and 6 of `examples/` for `string_push_char`, 433 of `packages/` for `slice_byte`. Each now has a Phase B model of its code and a refinement to the A2 form the translator writes, in the translator and in `C.Elab.elabIR` alike: `string_push_char` grows the String through a borrow by one byte, `c % 256` as the runtime's `# u c` casts it (`B.pushChar`: the fast path's two stores, or a push in place and the seal's one growth; `B.string_push_char_refines`), `slice_byte` reads the view, checked live, and answers the byte or 0 past its end, with no panic (`B.slice_byte_refines`). Each reads its number operand first, so a field's projection is emitted and checked live. Six new certify programs (three accepted, three refused twins, one a byte read from a field of a moved struct).

- **A function that prints, compares or converts text certifies** (AGORA-1059). The runtime's calls that only read are constructs of the model, in the translator and in `C.Elab.elabIR` (such a program gets `Cert.elab` when Lean proves it; otherwise its bundle keeps the translator's term and the `translation` ledger row): `nurl_print`, `nurl_eprint`, `nurl_eprintln` (the text's read, checked live), `nurl_print_int`, `nurl_eprint_int`, `nurl_eprintln_int` (a number's read), `nurl_str_eq`, `nurl_str_cmp`, `nurl_str_starts`, `nurl_str_ends`, `nurl_str_find`, `nurl_str_to_int` (each text's read, the answer a number the model does not track), `nurl_free_count`, `nurl_alloc_count` (such a number), and `nurl_str_int`, `nurl_str_cat3`, `nurl_str_cat4`, `nurl_strdup` (fresh text after their reads). Each is an `assumed` row of `formal/B/Summaries.lean` and a `lib-summary:<name>` ledger row of a bundle that uses it. Before, a function calling one was `unsupported` (`call of nurl_print, not in the program`).
  - A program that defines a function named like a library call (its own `string_len` or `nurl_str_to_int`, in a program that does not import the library's module) is `unsupported`, whole: `a function of the program named like the library call …`. The translator had read a call by its name alone as the library's; `elabIR` already refused such a program, so no bundle with `Cert.elab` was affected. Rename the function to certify the program.
  - Six new certify programs (three accepted, three refused twins). The cost and the coverage numbers are in the release notes' entry for AGORA-1059.

- **N.cap: what a program can do outside its memory** (AGORA-1013, formal C16). An accepted bundle whose N.cap check succeeds states which of the program's functions a run can enter, as a list in `Caps.lean` (`Cert.runs`), and proves it; when the check does not succeed (no capability table, or Lean does not prove the list), N.cap is `open`, the manifest gives the reason, and the bundle has no `Caps.lean` and no `capabilities`: the kernel checks that the list is closed under the program's names (`C.capsOKB`), and `Cert.n_cap` gives that any program with the same functions at those indices, whatever it has elsewhere, has exactly the same runs (A2), or the same interleavings (A3, a threaded program). What those functions do outside the program's memory is read off their calls in the core IR, through the library's bodies and `dyn` impls, down to the runtime's functions, each classed by the new capability table `stdlib/caps.tsv` (copied into the bundle as `caps.tsv`). The manifest's `capabilities` gives the list, each function's classes and one chain of calls per class; N.cap's sentence says what the program can do and what it never does, from fixed phrases (a program that reaches a runtime function the table does not class gets no "never": its effects outside its memory are not bounded). Three new ledger rows say what the classes rest on (`caps-table`, `caps-attribution`, `caps-binary`), and every `unsafe-<n>` row backs N.cap too. `verify` makes the list, the classes and the chains again from the bundle's own files, compares `Caps.lean` with the template byte for byte, and has Lean prove `Cert.n_cap` again. An unaccepted program's N.cap is `open`.
  - A conditional bundle (AGORA-1033) gets N.cap too, `assumed` on its assumed functions' rows when the check succeeds (`Cert.n_cap` is about the program with its stubs, which name the functions each real one calls); an assumed function's classes are read off its real calls, so a call the translation does not cover still shows (a `nurl_print`: `stdio.out`).
  - Of the 62 certify programs, the 36 the checker accepts prove N.cap; seeded programs get exactly their reachable calls' classes (a print in `main`, behind a closure, in a destructor and in a spawned thread is claimed; one in a function nothing calls is not).
  - Certify takes 64.56 s over the 62 certify programs against 65.10 s before (−0.8 %, best of 3 alternated runs against main 011e9589d; −1.7 % in a second run), and the sum of the peak RSS is the same within the runs' noise (−0.04 % and +0.02 %; threaded −0.66 % and −0.50 %). Lean's check of Caps.lean (about 20 ms a program) and the 5 MB its proof loads are paid back by nurlc's second compile on a thread beside Lean, Lean on two worker threads (`--threads=2`), one scan of the core IR, `formal/`'s commit read from git's files, and certificates' imports carrying no witness programs.
  - Schema: the manifest gains the optional `capabilities` and `hashes.caps_lean` / `hashes.caps_tsv`, and the claims list ends with `N.cap`: a bundle of this version does not verify with an older verify, and an older bundle (no N.cap) does not verify with this one. Certify it again.

- More bundles get `Elab.lean` (AGORA-1029 step 6): `C.Elab.elabIR` now covers closures over numbers and buffers of numbers. That is a closure's code, its literals (the captures by value packed into the environment, the others by name), calls through a closure value (`.callc` of its type's interface), closures handed to and back from functions, and `nurl_println_int`. Of the 62 certify programs, 45 are in the subset (32 before), all 13 closure programs among them, and the 26 the checker accepts get `Cert.elab` (18 before).
  - The skip before Lean (`ELAB_CTORS`) takes the new constructors (`.callc .pack .pair .fst .snd .prod .fn`). A term that holds one of `ELAB_CLO_CTORS` (`callc pack pair fst snd prod`) but no `.fn` is skipped too: `elabIR` never builds one (step 7 narrows the list to `callc pack`, below).
  - Certify takes 77.1 s over the 62 certify programs against 77.8 s before (−0.9 %; −4.6 % in an earlier run). The 13 closure programs new to the subset take +0.19 to +0.63 s each for their Elab.lean part (5 of them the checker refuses, and spend it too); the other 49 are 5.6 s faster in all, the 18 with Elab.lean among them 3.3 s, since the words are numbers now. The largest peak memory is about the same (2586 MiB against 2581 MiB); a new program's peak is +15 to +71 MiB, and the sum of the peaks is −1.1 %.

- More bundles get `Elab.lean` (AGORA-1029 step 7): `C.Elab.elabIR` now covers structs and options of the subset's types. That is a struct's literal (its fields nested in pairs), a field read through the pairs where an operand or a library call's argument names it, a number field's value, an option's literal (`.inl`/`.inr`), its match (`.isl`) and its payload (`.getr`), and a closure that takes a struct. No struct with a destructor. Of the 62 certify programs, 51 are in the subset (45 before), all 6 struct and option programs among them, and the 30 the checker accepts get `Cert.elab` (26 before). Outside stay the destructor, channel and thread programs.
  - The skip before Lean (`ELAB_CTORS`) takes the new constructors (`.inl .inr .getr .isl .sum`). `ELAB_CLO_CTORS` is `callc pack` now: `.pair .fst .snd .prod` are a struct's too, which `elabIR` builds. It is still exact.
  - `elabIR` costs the kernel less, most in a long function. A drop's check reads the lines after it as bits of one number (`maskAfter`), `retSplit` runs once a list rather than once a statement, the literals' temporaries are set aside and given back rather than counted and cut, and a variable's `v` line is found from the end: `joins_each_freeing_a_different_vec`'s certify takes 18.7 s against 19.9 s.
  - Certify takes 80.0 s over the 62 certify programs against 80.2 s before (−0.2 %; the sums of the per-program bests 77.7 s against 77.7 s). The 6 programs new to the subset take +0.11 to +0.39 s each for their Elab.lean part (2 of them the checker refuses, and spend it too); the other 56 are 1.55 s faster in all, most of it `joins…`. The largest peak memory is the same (2585 MiB); a new program's peak is +22 to +36 MiB, and the sum of the peaks is +0.2 %.

- More bundles get `Elab.lean` (AGORA-1029 step 8): `C.Elab.elabIR` now covers destructor frames, a struct with a `% Drop` of the program's own (A2's `.dtor f u`) whose fields are of the subset's types, a closure excepted. Its values are bound by `.letd` (a struct of one field padded with a number, raw text in a field a view), its destructor `drop__X` is a function of the program that reads its fields through the pairs, and a destructor value may be moved into another binding or lent to a read-only parameter. Not in the subset: a destructor value handed back, assigned, returned by a call, given to a `sink` or `inout` parameter, or held in another value. Of the 62 certify programs, 55 are in the subset (51 before), all 4 destructor programs among them, and the 32 the checker accepts get `Cert.elab` (30 before). Outside stay the channel and thread programs.
  - The skip before Lean (`ELAB_CTORS`) takes the new constructors (`.letd .dtor`). It is still exact.
  - The selftest's program outside the subset, and its tamper bundle, is `chan_int_sent_and_received` now (it was `destructor_frame_left_by_an_early_return`).
  - Certify takes 77.2 s over the 62 certify programs against 76.7 s before (+0.7 %, best of 3 alternated runs against step 7). The 4 destructor programs new to the subset take +0.20 to +0.45 s each for their Elab.lean part (2 of them the checker refuses, and spend it too); the other 58 are 0.8 s faster in all. A word's bytes are now read lazily (`wordGo` puts each byte at the head of a cons whose tail is not yet read), so a prefix test reads only the bytes it needs. The largest peak memory is the same (2588 MiB against 2587 MiB); a new program's peak is +23 to +47 MiB, and the sum of the peaks is +0.03 % (−0.3 % over the other 58).

- More bundles get `Elab.lean` (AGORA-1029 step 9): `C.Elab.elabIR` now covers channels of numbers, Strings and Vecs of numbers (A2's `.lk (.prod (.vec T) .int)`), in a program that spawns no thread. That is `chan_new` (`.lockNew` of a fresh queue and a 0 flag), `Channel_share` (`.lockClone`), `chan_send` (`.chanSend`, the value moves into the queue), `chan_recv` and `chan_try_recv` (`.chanRecv`, an owned option), and `chan_close` (`.chanClose`). A library type with a destructor (`%MutexImpl`, which `stdlib/std/channel.nu` brings) no longer keeps a program out; a value of one still does. Of the 62 certify programs, 58 are in the subset (55 before), all 3 channel programs among them, and the 34 the checker accepts get `Cert.elab` (32 before). Outside stay the 4 thread programs.
  - The skip before Lean (`ELAB_CTORS`) takes the new constructors (`.lockNew .lockClone .chanSend .chanRecv .chanClose .lk`). It is still exact.
  - The selftest's program outside the subset, and its tamper bundle, is `thread_spawned_with_a_number_capture` now.
  - Certify takes 76.5 s over the 62 certify programs against 76.8 s before (−0.3 %, best of 3 alternated runs against step 8, both formal/ trees built from scratch). The 3 channel programs new to the subset take +0.47 to +0.75 s each for their Elab.lean part (1 of them the checker refuses, and spends it too); the other 59 are 35 ms faster each, since Lean starts without `lake env` (below). `dOnlyOf` reads the `ty` lines in one pass. The largest peak memory is 2513 MiB against 2618 MiB, and the sum of the peaks is −12.8 %: `lake` no longer waits in every certify's process tree while Lean runs.

- More bundles get `Elab.lean` (AGORA-1029 step 10): programs that spawn threads. Their `Elab.lean` states `C.Elab.elabIR3 ir = some (P, spawns, entry)`: the kernel builds the program, its spawn wrappers and its entry from the core IR's words, A3's term. That is the spawn scan (each spawned closure followed back to its literal), a spawned closure of class `send` with an interface of its own, a spawn as a call of its code's wrapper whose result is the ok variant around a handle, a join, a result `{ i1, T, E }` as `.sum E T` with its error read by `.getl`, and a thread's handle and its error as numbers. Of the 62 certify programs, all 62 are in the subset (58 before), and the 36 the checker accepts get `Cert.elab` (34 before).
  - The skip before Lean (`ELAB_CTORS`) takes `.getl .send`. It is still exact.
  - Certify takes 80.9 s over the 62 certify programs against 76.5 s before (+5.7 %, best of 3 alternated runs against step 9): the 4 thread programs new to the subset take +0.85 to +1.41 s each for their Elab.lean part (2 of them the checker refuses, and spend it too), the other 58 the same (+0.34 s in all, within noise). The largest peak memory is 2487 MiB against 2513 MiB; a thread program's peak is +18 to +70 MiB. This is the price of the kernel building the 4 programs' terms: every certify bundle is out of the translator's trust now.

- **Coverage per function** (AGORA-1015, M2 part 1). The translation goes on past a function it does not cover, and `coverage.functions` gives each of the program's own functions its own status and reason (`unsupported`, `error`, or `open` for one that translates in a program that does not). The verdict and the claims are unchanged: the program is refused with the first unsupported function's reason. `nurl-cert coverage DIR` prints the Markdown table of the bundles `DIR/*.cert`; `tests/coverage.sh` runs it over the certify corpus, the hole sweep, `examples/`, the compiler tests and `packages/` (formal/README.md's table, and the nightly certify-coverage workflow). Of nurlc's own 3772 functions, 1268 translate.

### Performance

- **The drop-path check compares an edge's states on bit sets** (AGORA-1098). `D.checkCFGs` decides the same check (`D.subAbsF_eq`) with the pairing of the two states' groups as two numbers: a pair is one bit, and the one-to-one test is linear in the pairs, where it was their square. Lean's check of `Drops.lean` for `joins_each_freeing_a_different_vec`, the certify corpus's largest, takes 849 MB and 5.1 s where it took 1070 MB and 7.0 s; `ecdsa_verify_matrix` 622 MB where 670 MB; no program of the corpora takes more.
- **The drop-path check steps a block on a tree of slots** (AGORA-1082). `D.checkCFGs` decides the same check (`D.checkCFGF_eq`) with a read or a write of a slot at its number's bit length: Lean's check of `Drops.lean` takes 7.8 s and 0.90 GB for 320 pushes in one function where it took 42.5 s and 3.85 GB, and 4.9 s and 0.87 GB for `compiler/tests/ecdsa_verify_matrix` where it took 16.3 s and 2.02 GB. The numbers are in the release notes' entry for AGORA-1082.
- **A function of many calls certifies** (AGORA-1075). formal C's checker decides a call on the context's tree (`callB2T`), where it read the answer back into a table over every variable of the function at every call: 80 calls in one function take 4.0 s and 0.65 GB of Lean against 95 s and 6.6 GB, 1000 calls 58 s and 5.4 GB. `compiler/tests/ecdsa_p256_wycheproof`, `ecdsa_p256_wycheproof_der` and `ecdsa_p384_wycheproof_der`, whose check passed 13 GB and did not finish, get a bundle. The numbers are in the release notes' entry for AGORA-1075.
- **A function of many pushes certifies** (AGORA-1078). formal C's checker decides a push and a change through a borrow on the context's tree, walks the tree for its checks, and leaves the tree as it stands where a kill ends nothing: 80 `vec_push`es in one function take 5.0 s and 0.56 GB of Lean against 17.9 s and 1.83 GB, 80 `string_push_str`s 5.6 s and 0.57 GB against 34.4 s and 3.26 GB. The numbers are in the release notes' entry for AGORA-1078.
- The core IR reader splits a statement line only into its words, and keeps no second copy of the line: nurlc's core IR translates in 0.63 s against 0.94 s (peak 446 MB against 569 MB), and certifying nurlc, now through all its functions, takes as long as before with a peak of 512 MB against 629 MB.

### Fixed

- **A deep term, and a refusal Lean cannot explain** (AGORA-1034). Program.lean gives a deep term the elaborator bound it needs (`set_option maxRecDepth`, `cert_rec_depth`: 2 × the deepest nesting + 128, only past the default 512; the grammar check takes exactly that value). Where Lean's explanation of a failed `decide +kernel` fails too, certify proves the refusal (`certOK2B … = false`) in a run of its own, or the verdict stays `error`. `loop_nest_deep` is now accepted, and `option_payload_chain_forty_deep_compiles_fast` is refused with a proof.

- **Windows** (AGORA-1031): certify and verify run there. A path like `C:/…` or `\\host\share` is absolute (it was joined to the working directory), and a `--nurlc` or `--lean` path with a backslash is a path, not a command to look up. nurlc writes its records and core IR untranslated, so the bytes it lists are the file's bytes.

### Changed

- **A long `dropCFGs` literal carries the bound Lean's elaborator needs** (AGORA-1082): `set_option maxRecDepth <n> in` before it, n = 4 × the literal's commas + 512, when it has more than 2000 commas. A function of 1000 pushes stopped Lean's elaborator without it. Three bundles of the corpora get the line (`joins_each_freeing_a_different_vec`, `http_static_traversal`, `ecdsa_verify_matrix`); one made before this change does not verify with this `nurl-cert`, and the other way round: certify it again.
- **A deep term's `set_option maxRecDepth` is 8 × its nesting + 128, where it was 4 ×** (AGORA-1075). A body of 1000 calls needed 5 a level of Lean's elaborator. A bundle of a deep term made before this change has the old line and does not verify with this `nurl-cert`, and the other way round: certify it again.
- **The translator has no Python twin any more** (AGORA-1048). `tolean.nu` is the translation. The Python prototype it was held to byte for byte is retired, so translate_test drops its reference section. Over the certify corpus the term is compared with formal/C's elabIR (tools/ncore/elab_parity.sh). A bundle with `Elab.lean` has the kernel-built term (Cert.elab); only one without it rests on the translator. The `translation` ledger row names that check, not the parity script. The manifest changes only in that row's text, and that is a break: `verify` rebuilds the ledger and compares it exactly, so a bundle certified before this change no longer verifies. Certify it again; 0.4.0 already asks that for N.cap's schema, and no released bundle is affected.
- **Breaking: a bundle with `Elab.lean` has no `translation` ledger row** (AGORA-1029 step 11). In its place are `core-ir-words` (nurlc's core IR and its words) and one row per encoding of `C.Elab.elabIR`'s the term uses (`enc-numbers`, `enc-raw-text`, `enc-shapes`, `enc-destructors`, `enc-closures`, `enc-threads`, `enc-channels`, `enc-summaries`), each with its design note (docs/dev/TRANSLATION_TRUST.md, "The encodings"); each claim's premises name the same rows. Certify and verify read which rows off Program.lean's constructors. A bundle without `Elab.lean` keeps the `translation` row. Migration: a 0.4.0 bundle with `Elab.lean` made before this change does not verify (its ledger and premises are the old ones); certify the program again.
- **Breaking: `--lake PATH` / `$LAKE` is `--lean PATH` / `$LEAN`** (AGORA-1029 step 9). Certify and verify run `lean --json` inside `formal/` with `LEAN_PATH` set to `formal/`'s build (`env LEAN_PATH=<formal>/.lake/build/lib/lean lean …`), not `lake env lean`, which set the same path and cost ≈ 45 ms a run before Lean started. Run inside `formal/`, elan's `lean` picks `formal/`'s toolchain, as its `lake` did; an inherited `LEAN_PATH` is replaced, not used. Migration: pass `--lean` (a `lean` binary or a wrapper of one) where you passed `--lake`; with neither, nothing changes but the speed. In-repo, only the selftest passed `--lake` (its wrapper that kills Lean is a `lean` wrapper now).
- **`nurl-cert words` prints each word as a number**, not a string literal: `nat_lit 0x1`, then the word's bytes from the last to the first, two hex digits each. `C.Elab.wordOf` reads it back into the bytes (`wordOf_encB` proves it inverts the encoding), and `elabIR` compares the words with its keywords as numbers. In Lean 4.35 the kernel builds a string literal's bytes one `push` at a time, which is quadratic in the word's length: the file paths of the `fn` lines cost ≈ 130 ms each. The file is ASCII and needs no escaping, so a core IR that is not well-formed UTF-8 now has words too; one with a NUL byte still has none.
- **`nurl-cert words` leaves out a `sum` line outside every function whose name no other word holds.** `elabIR` looks a summary up only by a function's name, a callee's name, or the function a `let … call f` calls. A `sum` line inside a function is a statement of its body, which `elabIR` refuses, so it is kept. `tools/ncore/elab_parity.sh` checks that `elabIR` answers the same on the full words, selftest 2e checks both kinds of line, and translate_test 1c checks the rule against a Python reading of it.
- **Breaking:** Elab.lean's words are another text, so a 0.3.0 bundle with `Elab.lean` does not verify with 0.4.0 (`verify` makes Elab.lean again from `Program.core` and compares it byte for byte). Migration: certify the program again. A bundle without `Elab.lean` verifies as before.

## [0.3.0] — 2026-11-26

### Added

- More bundles get `Elab.lean` (AGORA-1029 step 4): `C.Elab.elabIR` now covers buffers of numbers too, raw text (`i8*`), `String`s and `Vec`s of numbers. Their moves, cursors, `drop`s and returns are covered, and so are `inout`, `sink` and read-only buffer parameters and the library calls `vec_new`, `vec_push`, `vec_len`, `vec_at` (a number element), `vec_free`, `string_from`, `string_len`, `string_free`, `nurl_str_cat` and `nurl_str_len`. Of the 62 certify programs, 19 are in the subset (3 before), and the 13 the checker accepts get `Cert.elab` (3 before). For those programs the translator is out of the trusted path.
  - The skip before Lean (`ELAB_CTORS`) takes the new constructors (`.push .free .new .borrow .at .len .vec .drop .realloc .dropIn`) and no longer skips a term for a `true`: `resOwn := true` is a Vec handed back.
- More bundles get `Elab.lean` (AGORA-1029 step 5): `C.Elab.elabIR` now covers views too. That is slices of `Vec`s of numbers, raw text viewed by `string_data`, and `Vec`s of raw strings. It also covers `foreach` over a `Vec` of numbers, and the library calls `string_data`, `slice_from_vec`, `slice_len`, `nurl_println`, `vec_clear`, `vec_truncate`, `vec_reserve`, `vec_shrink_to_fit` and `string_push_str`. Of the 62 certify programs, 32 are in the subset (19 before), and the 18 the checker accepts get `Cert.elab` (13 before).
  - The skip before Lean (`ELAB_CTORS`) takes the new constructors (`.edit .view .sat .slen .trunc .slice`).
  - certify takes 81.3 s over the 62 certify programs against 80.8 s for step 4 (+0.6 %): +0.3 to +0.8 s for each of the 13 programs new to the subset, the other 49 7.2 s faster in all, since the words now leave the library's functions out whole (docs/dev/TRANSLATION_TRUST.md, step 5).

### Changed

- **`nurl-cert words` leaves out the standard library's functions** whole, whenever Lean's reader would accept their `fn` and `v` lines. When it would not, those lines are printed, and the reader refuses the words as it refuses the whole core IR. Neither the translator nor `C.Elab.elabIR` reads anything else of a library function. `tools/ncore/elab_parity.sh` checks that `elabIR` answers the same either way over the corpus, and the selftest checks it over 11 core IRs, 8 of which the reader refuses. `Elab.lean` shrinks, and so does its check: `vec_push_len` has 55 lines of words (581 with every line, 157 with only the statement lines left out), `vec_cleared_then_pushed` 119 (407 with only the statement lines left out).
- **Breaking:** a 0.2.0 bundle that holds `Elab.lean` and whose core IR has functions of the standard library does not verify with 0.3.0: `verify` makes `Elab.lean` again from `Program.core`, and it is another file now. Migration: certify the program again. A bundle without `Elab.lean` verifies as before.
- **One Lean process per program.** certify and verify check a bundle in one Lean file, made in the work directory: Program.lean's definitions inside a `section`, then Claims.lean's body and Elab.lean's, with only the lines checked to be their exact imports left out. The bundle's three modules are unchanged and still check the module way. The selftest compares the two ways on three bundles. An error in the Elab.lean part means only that there is no Elab.lean. A run that dies (killed, out of memory) before its end, with no error in the claims' part, is run again once without the Elab.lean part: the claims still count, and there is no `Cert.elab`. certify prints why a candidate has none (`Cert.elab not proved: …`). No `Program.olean` passes from one Lean run to the next any more, and there is no second, concurrent Lean process.
- A refused `Cert.elab` (words whose term is not Program.lean's) fails in under a second: `C.Elab.elabIs` is irreducible to the elaborator, so `decide +kernel` no longer re-reduces it to explain the failure. That re-reduction had taken 111 s and 28 GB before the OOM killer stopped it.
- certify is 2 % faster over the 62 certify programs (82.1 s against 83.9 s). Peak memory per program is about the same outside the subset, and +78 to +110 MiB in it (docs/dev/TRANSLATION_TRUST.md, step 4).

## [0.2.0] — 2026-11-26

### Added

- The term checked by the kernel, for the programs `C.Elab.elabIR` covers (the scalar subset; AGORA-1029 step 3). A bundle can hold one more file, `Elab.lean`: Program.core's words (`nurl-cert words`) and the theorem `Cert.elab : C.Elab.elabIR ir = some (P, entry)`, by `decide +kernel`.
  - `certify` writes it for a program the checker accepts and keeps it only when Lean proves `Cert.elab` on the standard axioms. Lean runs on it beside the claims' check. A program whose translated term holds a constructor `elabIR` never builds cannot be in the subset, and gets no attempt. Of the 62 certify programs, 3 are in the subset.
  - With it, the `translation` ledger row says what is left: `nurlc --emit-core` and the split into words. `verify` makes Elab.lean again from Program.core and compares it byte for byte, then has Lean prove `Cert.elab` again. A swapped Program.lean, with its hash updated, now fails a plain `verify`.
  - The manifest records the case with `hashes.elab_lean`. The schema stays `nurl-cert/1`: bundles without it verify as before, with the translator's row.

### Changed

- `nurl-cert words` refuses a core IR that is not well-formed UTF-8 (exit 1): Lean would read such a byte as U+FFFD, another word.
- The bundle's format changed (one optional file and hash), hence 0.2.0. An older `verify` refuses a bundle that has it.

## [0.1.1] — 2026-11-26

### Fixed

- A certificate's claims cover every run, whatever the program's numbers (AGORA-1030): an untracked number is A2's `Expr.any`, not `.lit 0`, which made the model take every if's else arm. Certify 0.1.0 bundles again.

## [0.1.0] — 2026-11-25

### Changed

- The translation from the core IR to the Lean term is written in NURL
  (`src/tolean.nu`, on the core IR reader `src/coreir.nu`), and no Python
  runs between `Program.core` and the theorem: `python3` is no longer
  needed, and the `--tolean` option is gone. The translator prints exactly
  what the Python prototype `tools/ncore/tolean.py` prints, which stays its
  reference: `tools/ncore/tolean_parity.sh` compares the two over every
  certify program and every hole probe (AGORA-1020).
- The `translation` and `library-summaries` ledger rows name
  `packages/nurl-cert/src/tolean.nu`.

### Added

- `nurl-cert translate prog.core`: the Lean term of a core IR on stdout,
  or `unsupported: <why>` on stderr and exit 2 (exit 1 for a core IR it
  cannot read).
- `tests/translate_test.sh`: core IR edits the translator must refuse,
  and the translator against `tools/ncore/tolean.py` on every certify
  program.

### Added

- `nurl-cert certify prog.nu`: a certificate bundle (`prog.cert/`) whose
  `Claims.lean` proves `M.safe` and `M.leak` about the program's own term
  in `formal/A2`, the checker's verdict decided by the Lean kernel
  (profile `kernel`) or by compiled code (profile `fast`, claims
  `validated`); `manifest.json` with statuses, coverage, hashes, versions
  and the trust ledger (docs/dev/CERTIFICATE.md, schema `nurl-cert/1`).
- `nurl-cert verify prog.cert [--binary prog]`: the bundle checked again
  without nurlc; every disagreement printed and named.
- `tests/nurl-cert_test.sh`: the 58 certify programs, five tamper cases,
  the fast profile, and every manifest against the JSON Schema (AGORA-1019).
