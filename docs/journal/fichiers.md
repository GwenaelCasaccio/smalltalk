# File manager and asynchronous I/O manager (epic #573)

Work log of epic #573: a kernel **I/O manager** (long file operations as jobs, in the spirit of KDE's KIO and GNOME's GIO / Nautilus file operations) and a **file manager** application built on it. Rules to keep in mind are in [`AGENTS.md`](../../AGENTS.md). Index: [README.md](README.md).

## Step 0 (#561): inventory and decisions (2026-12-30)

### What exists

| Piece | Where | What it gives the I/O manager |
|---|---|---|
| `Fs`, `FileError` | `st/kernel/85-files.st` | every Sys op wrapped; errors are `FileError` with the errno as `code` |
| `Cp`, `Mv`, `Rm`, `Find`, `Du` | `85-files.st`, `86-files2.st` | today's semantics (refusing to copy a directory into itself, `Rm tree:` without following links). `Cp` reads and writes **a whole file at once**: one huge allocation, not interruptible |
| `READ_AT` (44) | `src/fs.rs` | positioned read, bounded to 16 MiB per call |
| `APPEND_FILE` (13), `TRUNCATE` (57), `FSYNC` (55), `RENAME` (10) | `src/fs.rs` | enough to write a copy in chunks and publish it atomically; `RENAME` fails with `EXDEV` across volumes |
| `WRITE_AT` (96) | `src/fs.rs` | **already exists** (added for the bare-metal epic #81), bounded to 4 GiB |
| `STAT_ALL` (72), `READDIR_STAT` (73) | `src/fs.rs` | one call per entry / per directory |
| `DISK` (29) | `src/fs.rs` | total and free bytes of a volume (`MemFs`: fixed 1 GB) |
| `Trash`, `TrashItem` | `86-trash.st` | freedesktop trash on Linux, `~/.Trash` on macOS, `EXDEV` copy fallback |
| `Fs openNative:`, `Platform`, clipboard | `88-open.st`, `88-platform.st`, `88-clipboard.st` | host-specific code already sits in `Platform` |
| `Job` | `88-jobs.st` | name taken (external programs); `ToolJob` too (desktop computations). New classes use the `Io` prefix |
| processes | `70-process.st` | `newProcess` copies the creator's environment (`#cwd`, `#capability`, `#fileAccess`) **and its vat**; priority 4 = computations (`userSchedulingPriority`), 5 applications, 6 compositor |
| desktop | `93-desktop*.st` | `Application>>post:` (never blocks the poster), `desktop notify:severity:ms:`, `ProgressDialog`, `FileDialog`, widgets of epic #504 |
| authority | `FileAccess` (`85-files.st`), light vats | a vat process's Sys calls go through its `#fileAccess` (roots, writable roots); the host is not restricted |
| `MemFs` | `src/fs.rs` | deterministic, `memfs-crash N` (power cut keeping synced data); **no** permission errors, disk full, volumes, nor huge files |

### KIO and GIO, and what we take

| | KIO (KDE) | GIO / Nautilus (GNOME) | Here |
|---|---|---|---|
| job object | `KJob` → `KIO::Job` → `CopyJob`, `DeleteJob`, `ListJob`, sub-jobs | `GTask` + `GCancellable`; Nautilus `NautilusFileOperations` | `IoJob` and subclasses; a tree operation is one job that runs per-item sub-operations (`IoCopyFile`) in its own process |
| totals | `CopyJob` stats the sources first (`totalSize`, `totalFiles`) | Nautilus "preparing" phase (`scan_sources`) | prescan phase in step 4, streamed and checkpointed |
| progress | `KJob::percent`, `processedAmount`, `speed` signals | progress callback `(current, total)` | `IoProgress`: bytes and items done/total, current item, speed over a 1 s window, remaining time |
| tracker / UI | `KJobTrackerInterface`, kuiserver over D-Bus | `NautilusProgressInfo` + progress panel | the `IoManager` reports to observers (step 3); the jobs panel (step 5) is one observer among others |
| conflicts | `AskUserActionInterface` (overwrite, skip, rename, apply to all) | `GFileCopyFlags` + conflict dialog | `IoQuestion` (step 3) answered asynchronously; policies when nobody watches |
| cancel | `KJob::kill` | `g_cancellable_cancel` checked between buffers | `IoJob>>cancel`, effective at the next checkpoint |
| pause | `KJob::suspend` | none in GIO (Nautilus 3.x pauses by blocking) | `IoJob>>pause`/`resume` at checkpoints |
| undo | `FileUndoManager` | `NautilusFileUndoManager` | `IoUndoManager` (step 4) fed by finished jobs |
| left out | D-Bus, KIO workers per protocol (`kio-slaves`) | GVfs mounts and backends | local files only (remote locations are out of scope) |

### Decisions

1. **Job model.** `IoJob` holds a state (`#queued #running #paused #cancelling #cancelled #failed #done`), an `IoProgress`, a result and its errors. Subclasses implement `run` and call `checkpoint` between chunks and items: the only place where pause and cancel take effect. A tree job (step 4) prescans, then runs per-item work. The tracker (the `IoManager` with its observers) is separate from the job, as in KIO.
2. **Where jobs run.** In processes of the same VM, at priority 4 like `ToolJob`. The work is I/O bound and every chunk is billed (`Vm::bill`), so a priority-4 copy leaves the applications (5) and the compositor (6) responsive. Child VMs are not used; only archive inflate (step 10) may need one, if a measurement shows it.
3. **Authority.** The worker process of a job is **created by the submitter's process** (`newProcess` in `IoManager>>submit:`) and only resumed later by the manager. It thus inherits the submitter's vat and environment (`#fileAccess`, `#capability`, `#cwd`): a job never has more authority than its submitter, and a job submitted by the host is not restricted by an application's access. A light-vat application reaches the manager of its domain through a facade granted at launch (step 3).
4. **Job ↔ UI protocol.** Events `#started #item #progress #paused #resumed #question #finished` (the final state says done, failed or cancelled). Observers registered by an application get them through its `post:`; progress is coalesced (latest wins, at most one delivery per 100 ms of virtual time per observer); `#finished` and `#question` are never dropped. A question waits on its own semaphore; no UI ever waits for a job. Without an observer that answers questions, the job's policy answers (`onConflict:`, `onError:`); `#ask` with nobody to ask fails the job with a clear error instead of hanging.
5. **Chunking and durability.** Chunks of **1 MiB** (measurements below). The copy is written to a hidden sibling **`.NAME.iopart`** (recognizable suffix for cleanup after a crash), then chmod to the source's mode, `FSYNC`, `RENAME` over the target (an existing file is replaced atomically), `FSYNC` of the directory. Cancellation and failure remove the part. Kept: mode; symlinks are copied as links (never followed). **Not kept: the modification time** (like `cp` without `-p`; there is no set-mtime op, and adding one is not needed for any step of this epic).
6. **Sys ops: none added.** `READ_AT` + `APPEND_FILE` + `FSYNC` + `RENAME` copy any size. `WRITE_AT` exists but is bounded to 4 GiB, and resuming a partial copy is not a goal: an interrupted item is copied again. Known limitation, recorded and not fixed here: `STAT_ALL` on `RealFs` reports FIFOs and devices as plain files (kind 0), so a copy of a FIFO would block in `READ_AT`; a fix would extend the kinds of `STAT_ALL`, an existing op shared with the shell and the file dialog.
7. **Test bed (step 1).** `MemFs` gets, through simulated programs run by `EXEC` like `memfs-crash` (no new Sys op): a quota with partial writes then `ENOSPC`, injected faults by op class, path prefix, count and bytes, read-only places, volumes (`EXDEV`), virtual pattern files of any size and sinks that keep only size and digest. A test-only Smalltalk facade `MemFsControl` drives them.
8. **Order.** Unchanged: 1 (test bed), 2 (job and chunked copy), 3 (manager), 4 (operations), 5 (panel, dialogs, shell), then the application (6-7), then 8, 9, 10 in any order, 11 last. Tray and notification-area integration belong to the window-manager epic; the jobs panel here is an ordinary application.

### Measurements

Throw-away harness programs (`MemFs`, virtual clock, booted kernel object), counting VM instructions with op 74 (it includes billed work). Copy loop = `Fs data: 44` (`READ_AT`) + `Fs append:with:` into a sink, 32 MiB per chunk size, after `Smalltalk gcAtOnce`:

| chunk | instructions per MiB | of which GC |
|---|---|---|
| 64 KiB | 1 385 926 | 10 373 |
| 128 KiB | 723 369 | 0 |
| 256 KiB | 394 329 | 28 |
| 512 KiB | 229 855 | 51 |
| 1 MiB | 148 054 | 128 |
| 4 MiB | 85 998 | 62 |

The cost is dominated by the fixed cost of a Sys call made from Smalltalk (tens of thousands of instructions: `Fs absolute:`, `Fs capability`, `Capability system`, the environment lookups); the billed bytes are 32 768 instructions per MiB (read + write at 64 bytes per instruction). 1 MiB keeps the fixed part small, keeps the cancellation latency under 2 ms of virtual time, and stays far below the 16 MiB bound of `READ_AT`. A first, unwarmed run gave several million instructions per MiB for the same loops (method JIT warm-up and an old-space collection after 64 MiB of large strings): the step 2 suite measures the heap over a 20 GB copy.

Listing 10 000 entries: `READDIR_STAT` itself costs 62 000 instructions, `READDIR` (names only) 11.5 million, but **decoding** the `READDIR_STAT` result entry by entry (`Fs statFieldsIn:at:named:`, primitive 251) costs **295 million** (29 500 per entry). The primitive searches each field's terminator with `Memory in:count:find:count:` over the whole rest of the buffer, and the search instruction bills the whole range given, not the bytes scanned: decoding is quadratic in billed time. Step 6 (huge folders) must decode in bounded pieces or get the search billed by the bytes it scanned (a VM change, checked against the JIT oracle); noted here, not changed in step 0.

## Step 1 (#562): `MemFs` test bed for long file operations (2026-12-30)

**What.** `src/fs/testbed.rs`, a `TestBed` held by `MemFs` (empty by default: nothing changes for existing tests, and nothing for `RealFs`). It is driven by simulated programs run through `EXEC`/`JOB_START`, like `memfs-crash`, so there is **no new Sys op**:

| Program | Effect |
|---|---|
| `memfs-testbed` / `memfs-testbed reset` | probe (prints `memfs`) / no quota, faults, read-only places, volumes nor sinks |
| `memfs-quota BYTES` / `none` | stored files and sinks may hold BYTES; a write past it writes what fits, then fails with `ENOSPC`; `DISK` reports the quota and what is left |
| `memfs-fault OP PREFIX ERRNO [after BYTES] [skip N] [times N]` / `clear` | `OP` (`read write mkdir unlink rmdir rename fsync chmod touch symlink readdir stat any`) on paths under `PREFIX` fails with `ERRNO`, after `skip` matching calls succeeded and once `after` bytes have been moved by matching calls, `times` times or forever |
| `memfs-readonly PATH` | writes, creations, renames (either side), removals, chmod, touch, symlinks under it fail with `EACCES`; `STAT_MODE` shows no write bits |
| `memfs-volume PATH` | a second volume: `RENAME` across volumes fails with `EXDEV` |
| `memfs-pattern PATH SIZE SEED` | a virtual file of up to 2^63 - 1 bytes, computed from (offset, seed) by splitmix64 words, read through `READ_AT` without being stored (`READ_FILE` above 16 MiB: `EFBIG`; writes: `EACCES`) |
| `memfs-sink PATH` | files written under it keep only their size and a running digest; `READ_*` gives `EINVAL` |
| `memfs-digest PATH` | `size hex` of a stored file, a pattern or a sink file; the digest does not depend on how the bytes were cut into writes, so a sink's digest equals the digest of the same bytes stored |

Patterns and sink files follow renames (also of their directory) and go with unlink; after `memfs-crash` only those whose file survived remain. Every argument is validated: missing, negative, non-decimal, overflowing values, unknown op names, relative paths, an errno outside 1-4095, `times 0`, more than 4096 entries: `EINVAL`, never a panic. Faults count calls and bytes, never time.

Smalltalk side: `MemFsControl` (`85-files.st`, class methods only), a test-only facade: `quota:`, `noQuota`, `fault:under:errno:[after:skip:times:]`, `clearFaults`, `readOnly:`, `volume:`, `pattern:size:seed:`, `sink:`, `digestOf:`, `reset`, `isAvailable` (false outside `MemFs`: every other message then raises an error). `FileError describe:` gained `EIO` 5, `EFBIG` 27, `ENOSPC` 28 and `EROFS` 30; `src/fs.rs` gained the constants `EACCES`, `EXDEV`, `ENOSPC`, `EROFS`.

**Pitfalls found.** A Sys status above `SmallInteger maxVal` (2^62 - 1) cannot reach Smalltalk: a pattern of 2^63 - 1 bytes is fine in Rust but `Fs size:` on it fails, so the Smalltalk test uses `SmallInteger maxVal`. In a test, `Rm new tree:` moves to the trash (`86-trash.st` redefines it): suites that clean up must remove with `Fs unlink:`/`rmdir:`, or the trash keeps sink files that count against the next quota.

**Ratchet.** `inventory`: `#serviceMethods` 831 → 833 (`MemFsControl absolute:` and `exec:` name `Fs`; the other methods go through them).

**Tests.** Rust (`cargo test --release --lib fs::testbed`, 8 tests): quota then `ENOSPC` with the partial write, fault after bytes / skip / times / clear, read-only places and `STAT_MODE`, volumes, a pattern of `i64::MAX` bytes read at offset 0, `SIZE-1` and past the end, the same bytes in any cut, digests of sinks equal to stored bytes, digest independent of the cut, crash with patterns and sinks, 25 malformed argument lists. Smalltalk: `tests/sunit/memfsfaults.st` (11 tests): the same through `MemFsControl`, including a 300 000-byte pattern copied in chunks into a sink with an equal digest. `kernelunits`, `inventory`, `kernelpackages`, the programs `50-fs`, `53-files2`, `86-trash` pass; `./bench/types.sh`: 7 problems, 0 new.

## Step 2 (#563): `IoJob`, progress and checkpoints; chunked copy of one file (2026-12-30)

**What.** New kernel file `st/kernel/86-iojob.st` (package Système, category Système-Fichiers):

- `IoCancelled` (an `Exception`, not an `Error`: a job's own `on: Error do:` does not stop a cancellation), `IoError` (errors of the manager itself).
- `IoProgress`: bytes and items done and in total, current item, `percent`, and over a sliding window of 1 s of virtual time the `speed` (bytes per second) and `remainingMs`, both `nil` until 100 ms have been measured; samples are kept at most every 10 ms, so the window holds about 100 of them whatever the chunk rate. A test can give it a clock block.
- `IoJob`: state (`#queued #running #paused #cancelling #cancelled #failed #done`), progress, result, errors, listeners (`when: [:event :job]`, an error in a listener never reaches the job), `pause`, `resume`, `cancel` from any process, `runHere`, and `checkpoint`, the only place where pause (wait on the job's own semaphore) and cancel (`IoCancelled`, unwinding through the job's `ensure:` blocks) take effect. A test hook (`checkpointHook: [:job :k]`) runs at the k-th checkpoint. `IoJob partFor:`/`isPartName:` name the hidden partial files `.NAME.iopart`.
- `IoCopyFile from:to:`: a symbolic link is copied as a link (`EEXIST` if the target exists: conflicts are step 4), a directory is an error (`EISDIR`); a file is read in chunks (`READ_AT`) appended to the part, with a checkpoint before the first chunk and after each one, then chmod to the source's mode, `FSYNC`, `RENAME` over the target, `FSYNC` of the directory. A cancellation or an error removes the part; a source that shrinks under the copy is an `EIO` error. `Cp` is unchanged (switched to jobs in step 5).

**Chunk size: 64 KiB, not 1 MiB.** Step 0 measured a few short loops after a collection; over a whole GiB the picture differs. Copying 256 MiB from a pattern into a sink with `IoCopyFile` (VM instructions per MiB, op 74, including billed work):

| chunk | instructions / MiB | of which GC |
|---|---|---|
| 64 KiB | 652 140 – 728 599 | 15 500 |
| 128 KiB | 4 962 917 | 4 590 688 |
| 256 KiB | 3 649 218 | 3 441 202 |
| 1 MiB | 4 105 388 | 4 012 806 |
| 4 MiB | 4 649 418 | 4 585 641 |
| 16 MiB | 13 288 638 | 13 231 972 |

A chunk larger than the GC's young-object limit (`young-max`, an eighth of the eden: 128 KiB with the 16 MiB heap of the harnesses, at most 256 KiB) is allocated in the old space; the old-space cycles it triggers mark the whole live kernel each time, about 3.5 instructions per byte copied, far more than the copy. At 64 KiB the chunk string dies young. Reusing one buffer would avoid the allocation, but the only way to fill an existing string is `FETCH` into it, which is not a capability-free op for light vats; not done.

**Per-call cost of `Fs sys:a:b:`.** Measured in steady state (2 000 calls): `Fs sys: 4` costs 30 000 VM instructions (the interpreter of the runtime counts), of which `Fs absolute:` 9 500, `Fs capability` 9 500 (a `Dictionary` lookup in the process environment, then `Capability system`), the primitive call itself 2 000. A job therefore reads its capability once when it starts and calls `Fs primSys:a:b:cap:` (or `Fs ambientSys:a:b:` in a light vat) on paths made absolute at creation (`IoJob>>sys:a:b:`, `call:a:b:`, `data:a:b:`): the copy went from about 1.4 to 0.7 million instructions per MiB. The same lookups cost every `Fs` call in the system; making `Fs capability` cheaper is a separate change.

**Not 20 GB.** In the harness the copy runs at about 150 million VM instructions per second of real time, so 20 GB at 0.7 million instructions per MiB would take about 100 s of real time per run (and 140 s of virtual time). The suite copies **4 GiB + 1 byte** (past 2^32, the bound of `WRITE_AT`), which shows the same property: digest equal and heap growth bounded (at most 8 MiB measured with `Smalltalk memoryReport` after `gcAtOnce` before and after).

**Tests.** `tests/sunit/iojob.st`, 41 tests: `IoProgress` speed and remaining time exact with a fake clock (parameterized: too short, steady, sliding window, stalled, done), percent; copies of 0, 1, 4096, 4097 and 12289 bytes with 4 KiB chunks (content, progress, checkpoint count), mode kept and target replaced, link copied as a link, directory refused, progress monotonic to the total, a failing listener; cancel at every checkpoint 1-5 with and without a previous target (source intact, previous target intact, no part left); pause at every checkpoint (no byte moves while paused while virtual time advances, then resume and equal content); cancel while paused; `EIO` on the 3rd read (job failed after 2 chunks, part removed), disk full mid-file (`ENOSPC`, part removed, quota intact), target directory read-only (`EACCES`); power cut at every checkpoint (`memfs-crash` then the job's process killed without unwinding): the previous synced target and the source survive, at most one part is left; 4 GiB + 1 into a sink.

Also run: the suite under `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` (41/41, 20 s) and `ST_GC_STEP=200 ST_GC_YOUNG=65536` (41/41, 14 s); `kernelunits`, `inventory` (`#serviceMethods` 833 → 843: the job's methods that name `Fs`), `kernelpackages`; `./bench/types.sh`: 7 problems, 0 new. `ST_GC_VERIFY=1` was not run on this suite locally (its heap walks make the 4 GiB copy far too long).

## Step 3 (#564): `IoManager`, a kernel service (2026-12-30)

**What.** New kernel file `st/kernel/86-iomanager.st` (package Système) and additions to `IoJob`:

- `IoManager default`: one manager per domain, held in a `DomainLocal` (the host and each light vat get their own). `submit:` (returns the job, queued), `run:` (submit and wait), `waitFor:`, `jobs`, `running`, `queued`, `history` (most recent first, bounded by `historyLimit:`, 50 by default), `concurrency:` (2 by default), `cancel:`, `pause:`, `resume:`, `moveToFront:`, `pauseAll`, `resumeAll`, `cancelAll`, `isIdle`.
- **Authority.** The worker process of a job is made by `submit:` **in the submitter's process** (`newProcess`), so it inherits the submitter's vat and environment (`#fileAccess`, `#capability`, `#cwd`), and the manager only resumes it when a slot is free (priority 4). The worker ends by removing its job from the running set and starting the next queued ones. A cancelled queued job's worker is resumed at once, outside the bound, and only records the cancellation. A paused queued job stays in the queue and is skipped until resumed.
- **Observers.** `IoJobObserver` protocol (`jobStarted:`, `jobProgress:`, `jobItem:`, `jobState:` for pause and resume, `jobQuestion:`, `jobFinished:`, `answersIoQuestions`), `IoBlockObserver on:`/`answering:` for scripts and tests. `observe: anObserver in: aPoster` on the manager (every job) or on one job; with a poster (an `Application`, anything that answers `post:`) events run in the poster's process, never in the job's. Each `IoObserverLink` coalesces `#progress` and `#item`: at most one waiting in the poster (it reads the latest progress when it runs) and at most one posted per 100 ms of virtual time; the other events are always delivered. An observer's error never reaches the job. Links are replaced, not mutated (`links := links , {l}`), so a job iterating them is never disturbed.
- **Questions.** `IoQuestion` (kind `#conflict` or `#error`, subject, choices; `answer:`/`answer:applyToAll:` from any process, first answer wins, a choice not offered is an `IoError`). `IoJob>>ask:` returns the job's policy for the kind (`onConflict:`, `onError:`) unless it is `#ask`; with `#ask` it sends `#question` to the observers and waits on the question's own semaphore, if an observer of the job or of its manager answers questions; otherwise the job **fails** with an `IoError` instead of hanging. `#cancel`, or a cancellation while waiting (the question is withdrawn), cancels the job; an answer with `applyToAll` becomes the policy for its kind.

**Pitfall: adding instance variables to `IoJob`.** The booted kernel object already had `IoCopyFile` as a subclass, and the runtime refuses to grow a class that has a subclass (`class-add-ivars!`), so the system did not even start to run `regen.sh` ("cannot add instance variables"). Transition used: one regeneration with `IoCopyFile` removed from the source, then the full source and two more regenerations to the fixed point. Recorded in `AGENTS.md`.

**Ratchets.** `inventory`: `#stateClassVariables` 22 → 23 (`IoManager.Default`, a `DomainLocal`: declared, so `#undeclaredClassVariables` does not move).

**Tests.** `tests/sunit/iomanager.st`, 21 tests (all with `Processor timeSlice: 0`, waits on semaphores): concurrency bound with 10 jobs (at most 2 running, started in submission order, history of 10), concurrency 1, `moveToFront:`, cancel of a queued job (ends at once, never started) while another runs, `pauseAll` (the running job pauses at its checkpoint, the queued one stays queued) then `resumeAll`, cancel of a paused job; an application that never runs (a poster that keeps the posted blocks) gets at most 3 posts for a 300-step job and the job takes at most 10 % more virtual time than with no observer; progress delivered at most once per 100 ms; a failing observer; a question answered 50 ms later (the job waits at its checkpoint), answered by policy, unanswerable (`#ask` and no answerer: failed with an `IoError`, within a 2 s timeout), apply to all, a choice not offered, cancel while asking, submitting twice, bounded history, one manager per domain (a light vat's `IoManager default` is not the host's). `IoAuthorityTest`: a job submitted from a light vat whose `FileAccess` has `/home/u` writable fails with `EPERM` copying to `/etc` (and `FileAccess refusalsDuring:` records the `/etc` path), succeeds inside `/home/u`; a job of the host is not restricted.

**Not done in this step.** The light-vat facade with strict E semantics (submission as an eventual send through a `LightRef`, events back as eventual sends) and its `tests/stl/` program: a vat's processes submit to their own domain's manager synchronously (tested above), which is enough for the shell and the desktop of steps 5-7 when they run on the host; an application in a light vat that must not wait will need the facade.

Checks after rebasing on master (f6032aaa) and remaking `st/boot` to a fixed point: `memfsfaults` 11/11, `iojob` 41/41, `iomanager` 21/21 (also 21/21 under `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` and under `ST_GC_STEP=200 ST_GC_YOUNG=65536`), `inventory`, `kernelunits`, `kernelpackages`, programs `50-fs`, `53-files2`, `86-trash`, `cargo test --lib fs::` (38), `./bench/types.sh` 7 problems, 0 new. No bench line was added or run: no existing bench exercises this code; copy and listing benches are step 11.

**Left for the next steps.** Step 4 (tree operations, conflicts, undo) builds directly on `IoJob>>ask:` and `IoCopyFile`; step 6 needs the quadratic billing of `READDIR_STAT` decoding (step 0) solved first.
