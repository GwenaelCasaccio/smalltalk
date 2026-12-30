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
