//! What the VM core needs from `std`, with a `core` + `alloc` version for targets without an
//! operating system (`target_os = "none"`: the bare-metal kernel of `os/`, epic #81).
//!
//! On every hosted target (Linux, macOS, wasm32) this module only re-exports `std`: nothing
//! changes for the host versions. Without `std`:
//! - `Mutex`, `Condvar`, `OnceLock` are spin-lock versions (no blocking: a condition wait sleeps
//!   a millisecond through the host's hook and returns); the kernel runs the VM on its first
//!   processor and, when it installs [`ThreadHooks`] (several processors, epic #81 step 8), the
//!   threads of the thread pool on the others; `thread_local!` keeps one value per thread then;
//! - `Instant`, `SystemTime` read clocks that the host installs with [`set_clocks`] (the kernel:
//!   timer ticks and the RTC); [`sleep`] waits through the host's hook (`hlt` until the next
//!   interrupt); see [`set_host_hooks`];
//! - `HashMap`, `HashSet` come from `hashbrown`;
//! - environment variables do not exist ([`env_var`] gives `None`).

pub use alloc::borrow::ToOwned;
pub use alloc::boxed::Box;
pub use alloc::format;
pub use alloc::string::{String, ToString};
pub use alloc::vec;
pub use alloc::vec::Vec;

#[cfg(not(target_os = "none"))]
pub use std::collections::{HashMap, HashSet, hash_map};
#[cfg(not(target_os = "none"))]
pub use std::path::{Path, PathBuf};
#[cfg(not(target_os = "none"))]
pub use std::sync::{Condvar, Mutex, MutexGuard, OnceLock};
#[cfg(not(target_os = "none"))]
pub use std::time::{Instant, SystemTime, UNIX_EPOCH};

#[cfg(target_os = "none")]
pub use hashbrown::{HashMap, HashSet, hash_map};
#[cfg(target_os = "none")]
pub use nostd::*;

/// The items every module of the crate uses from the `std` prelude, valid with and without `std`
/// (`use crate::sys::prelude::*;`).
pub mod prelude {
    pub use alloc::borrow::ToOwned;
    pub use alloc::boxed::Box;
    pub use alloc::format;
    pub use alloc::string::{String, ToString};
    pub use alloc::vec;
    pub use alloc::vec::Vec;
}

/// Environment variable of the process (`None` without an operating system).
pub fn env_var(name: &str) -> Option<String> {
    #[cfg(not(target_os = "none"))]
    return std::env::var(name).ok();
    #[cfg(target_os = "none")]
    {
        let _ = name;
        None
    }
}

/// Whether an environment variable is set (`false` without an operating system).
pub fn env_set(name: &str) -> bool {
    #[cfg(not(target_os = "none"))]
    return std::env::var_os(name).is_some();
    #[cfg(target_os = "none")]
    {
        let _ = name;
        false
    }
}

/// Sleeps the calling thread (without an operating system: the host's hook, see
/// [`set_host_hooks`]).
pub fn sleep(d: core::time::Duration) {
    #[cfg(not(target_os = "none"))]
    std::thread::sleep(d);
    #[cfg(target_os = "none")]
    nostd::sleep_for(d);
}

/// Number of CPUs to use for worker threads (without an operating system: the host's
/// [`ThreadHooks`], else 1).
pub fn available_parallelism() -> usize {
    #[cfg(not(target_os = "none"))]
    return std::thread::available_parallelism().map_or(4, |n| n.get());
    #[cfg(target_os = "none")]
    nostd::threads().map_or(1, |t| (t.parallelism)().max(1))
}

/// Starts a named thread; `false` when it cannot (without an operating system: unless the host
/// installed [`ThreadHooks`], the VM tree runs on one thread and child VMs use the deterministic
/// queue).
pub fn spawn_thread(name: String, f: impl FnOnce() + Send + 'static) -> bool {
    #[cfg(not(target_os = "none"))]
    return std::thread::Builder::new().name(name).spawn(f).is_ok();
    #[cfg(target_os = "none")]
    {
        let _ = name;
        // its per-thread values are dropped when it ends
        nostd::threads().is_some_and(|t| {
            (t.spawn)(Box::new(move || {
                f();
                nostd::thread_ended();
            }))
        })
    }
}

/// Whether threads can be started (always with an operating system; without one, once the host
/// installed [`ThreadHooks`]).
pub fn threads_available() -> bool {
    #[cfg(not(target_os = "none"))]
    return true;
    #[cfg(target_os = "none")]
    nostd::threads().is_some()
}

/// Threads of a host without an operating system (the kernel's processors, epic #81 step 8):
/// `spawn` runs a closure on a thread of its own (false if it cannot), `current` names the calling
/// thread (0 for the first one, the VM's; a number is never reused), `parallelism` is the number of
/// processors for the threads, `hold(true)` and `hold(false)` frame each holding of a [`Mutex`]
/// (the host preempts no thread that holds one: another thread of its processor would spin on it).
#[derive(Clone, Copy)]
pub struct ThreadHooks {
    pub spawn: fn(Box<dyn FnOnce() + Send>) -> bool,
    pub current: fn() -> u64,
    pub parallelism: fn() -> usize,
    pub hold: fn(bool),
}

/// Values of `thread_local!` kept now for threads other than the first, and dropped so far
/// because their thread ended (0 and 0 with an operating system, where `std` keeps them).
pub fn thread_values() -> (usize, usize) {
    #[cfg(target_os = "none")]
    return nostd::thread_values();
    #[cfg(not(target_os = "none"))]
    (0, 0)
}

/// Installs the host's threads (without an operating system, before the first thread-local value
/// is made; a no-op elsewhere).
pub fn set_thread_hooks(t: ThreadHooks) {
    #[cfg(target_os = "none")]
    nostd::install_threads(t);
    #[cfg(not(target_os = "none"))]
    let _ = t;
}

/// Runs `f`, turning a Rust panic into its message (without an operating system, a panic stops
/// the machine: `f` simply runs).
pub fn catch_panic<R>(f: impl FnOnce() -> R) -> Result<R, String> {
    #[cfg(not(target_os = "none"))]
    return std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)).map_err(|e| {
        e.downcast_ref::<&str>()
            .map(|m| m.to_string())
            .or_else(|| e.downcast_ref::<String>().cloned())
            .unwrap_or_else(|| "?".into())
    });
    #[cfg(target_os = "none")]
    Ok(f())
}

/// Identifier of the process (1 without an operating system).
pub fn process_id() -> u32 {
    #[cfg(not(target_os = "none"))]
    return std::process::id();
    #[cfg(target_os = "none")]
    1
}

/// What a host without an operating system gives the core: monotonic nanoseconds, wall-clock
/// nanoseconds since the Unix epoch, a sleep that returns at the latest after the duration (or
/// earlier, at the next interrupt), and a diagnostic log (standard error elsewhere).
#[derive(Clone, Copy)]
pub struct HostHooks {
    pub monotonic_ns: fn() -> u64,
    pub wall_ns: fn() -> u64,
    pub sleep: fn(core::time::Duration),
    pub log: fn(&str),
}

/// Diagnostic line for the operator (standard error; without an operating system, the host's
/// log hook).
pub fn log(line: &str) {
    #[cfg(not(target_os = "none"))]
    std::eprintln!("{line}");
    #[cfg(target_os = "none")]
    nostd::log_line(line);
}

/// Large memory of a host without an operating system (epic #81): `reserve` gives `n` bytes
/// (a multiple of 4 KiB) reading as zero, whose pages the host only takes when first written
/// (demand paging), or null; `release` gives back what `reserve` or `copy` gave; `copy(p, n, len)`
/// gives a copy of the `n` bytes at `p` (given by `reserve` or `copy`) whose bytes from `len` on
/// are zero, in copy on write (both sides share the pages until one writes), or null; `zero(p, n)`
/// sets `n` bytes of such memory to zero without taking the pages never written; `enter()` is
/// called before a VM's slice on a thread of the pool, where the VM may have run elsewhere just
/// before (the host drops translations other processors changed meanwhile). The VM
/// memories (hundreds of MiB reserved for the heap's maximum, mostly never touched) come from
/// there, like `mmap` on a host and `memory.grow` on wasm32; without these hooks they are ordinary
/// zeroed heap blocks, all taken.
#[derive(Clone, Copy)]
pub struct MemoryHooks {
    pub reserve: fn(usize) -> *mut u8,
    pub release: fn(*mut u8, usize),
    pub copy: fn(*mut u8, usize, usize) -> *mut u8,
    pub zero: fn(*mut u8, usize),
    pub enter: fn(),
}

/// Installs the host's large memory (without an operating system, before the first VM; a no-op
/// elsewhere).
pub fn set_memory_hooks(m: MemoryHooks) {
    #[cfg(target_os = "none")]
    nostd::install_memory(m);
    #[cfg(not(target_os = "none"))]
    let _ = m;
}

/// The host's large memory, if it installed [`MemoryHooks`] (never with an operating system).
pub fn memory_hooks() -> Option<MemoryHooks> {
    #[cfg(target_os = "none")]
    return nostd::memory().copied();
    #[cfg(not(target_os = "none"))]
    None
}

/// A VM's slice starts on a thread of the pool (`MemoryHooks::enter`; nothing with an OS).
pub fn memory_enter() {
    #[cfg(target_os = "none")]
    if let Some(m) = nostd::memory() {
        (m.enter)()
    }
}

/// Installs the host's hooks (without an operating system; a no-op elsewhere, where `std` gives
/// them).
pub fn set_host_hooks(c: HostHooks) {
    #[cfg(target_os = "none")]
    nostd::install(c);
    #[cfg(not(target_os = "none"))]
    let _ = c;
}

#[cfg(target_os = "none")]
mod nostd {
    use super::{HostHooks, MemoryHooks, ThreadHooks};
    use core::cell::UnsafeCell;
    use core::ops::{Add, AddAssign, Deref, DerefMut, Sub};
    use core::sync::atomic::{AtomicBool, AtomicPtr, AtomicU64, Ordering};
    use core::time::Duration;

    fn zero() -> u64 {
        0
    }
    fn no_sleep(_: Duration) {}
    fn no_log(_: &str) {}

    static DEFAULT: HostHooks = HostHooks {
        monotonic_ns: zero,
        wall_ns: zero,
        sleep: no_sleep,
        log: no_log,
    };
    static CLOCKS: AtomicPtr<HostHooks> = AtomicPtr::new(core::ptr::null_mut());

    pub(super) fn install(c: HostHooks) {
        let b = alloc::boxed::Box::leak(alloc::boxed::Box::new(c));
        CLOCKS.store(b, Ordering::Release);
    }

    fn clocks() -> &'static HostHooks {
        let p = CLOCKS.load(Ordering::Acquire);
        if p.is_null() {
            &DEFAULT
        } else {
            // SAFETY: set once from a leaked Box, never freed
            unsafe { &*p }
        }
    }

    static THREADS: AtomicPtr<ThreadHooks> = AtomicPtr::new(core::ptr::null_mut());

    pub(super) fn install_threads(t: ThreadHooks) {
        let b = alloc::boxed::Box::leak(alloc::boxed::Box::new(t));
        THREADS.store(b, Ordering::Release);
    }

    static MEMORY: AtomicPtr<MemoryHooks> = AtomicPtr::new(core::ptr::null_mut());

    pub(super) fn install_memory(m: MemoryHooks) {
        let b = alloc::boxed::Box::leak(alloc::boxed::Box::new(m));
        MEMORY.store(b, Ordering::Release);
    }

    pub(super) fn memory() -> Option<&'static MemoryHooks> {
        let p = MEMORY.load(Ordering::Acquire);
        // SAFETY: set once from a leaked Box, never freed
        (!p.is_null()).then(|| unsafe { &*p })
    }

    pub(super) fn threads() -> Option<&'static ThreadHooks> {
        let p = THREADS.load(Ordering::Acquire);
        // SAFETY: set once from a leaked Box, never freed
        (!p.is_null()).then(|| unsafe { &*p })
    }

    fn thread_id() -> u64 {
        threads().map_or(0, |t| (t.current)())
    }

    fn hold(on: bool) {
        if let Some(t) = threads() {
            (t.hold)(on)
        }
    }

    /// A `thread_local!` that holds values of threads other than the first: dropped at their end.
    trait PerThread: Sync {
        fn forget(&self, id: u64) -> bool;
    }

    /// The keys that made a value for another thread (each once).
    static KEYS: Mutex<alloc::vec::Vec<&'static dyn PerThread>> = Mutex::new(alloc::vec::Vec::new());
    static LIVE: AtomicU64 = AtomicU64::new(0);
    static DROPPED: AtomicU64 = AtomicU64::new(0);

    /// The calling thread ends: its values are dropped (`spawn_thread` calls it after the thread's
    /// closure, so nothing borrows them any more).
    pub(super) fn thread_ended() {
        let id = thread_id();
        if id == 0 {
            return;
        }
        let keys: alloc::vec::Vec<&'static dyn PerThread> = KEYS.lock().unwrap_or_else(|e| e.into_inner()).clone();
        for k in keys {
            if k.forget(id) {
                LIVE.fetch_sub(1, Ordering::Relaxed);
                DROPPED.fetch_add(1, Ordering::Relaxed);
            }
        }
    }

    pub(super) fn thread_values() -> (usize, usize) {
        (LIVE.load(Ordering::Relaxed) as usize, DROPPED.load(Ordering::Relaxed) as usize)
    }

    pub(super) fn sleep_for(d: Duration) {
        (clocks().sleep)(d)
    }

    pub(super) fn log_line(line: &str) {
        (clocks().log)(line)
    }

    /// Per-thread value (`thread_local!` without `std`): the first thread's in the static itself,
    /// the others' (threads of the host's [`ThreadHooks`]) in a table by thread number, made at
    /// their first use and dropped when their thread ends (`thread_ended`).
    pub struct LocalKey<T: 'static> {
        value: UnsafeCell<Option<T>>,
        others: Mutex<alloc::collections::BTreeMap<u64, usize>>,
        /// Registered in `KEYS`.
        known: AtomicBool,
        init: fn() -> T,
    }

    impl<T: 'static> PerThread for LocalKey<T> {
        fn forget(&self, id: u64) -> bool {
            let p = self.others.lock().unwrap_or_else(|e| e.into_inner()).remove(&id);
            match p {
                Some(p) => {
                    // SAFETY: the ended thread's value, leaked from a Box by `with`; its thread no
                    // longer runs, nothing else reaches it
                    drop(unsafe { alloc::boxed::Box::from_raw(p as *mut T) });
                    true
                }
                None => false,
            }
        }
    }

    // SAFETY: each thread reaches only its own value (the first thread's cell, or its entry of
    // `others`, under its lock); the values never move
    unsafe impl<T> Sync for LocalKey<T> {}

    impl<T: 'static> LocalKey<T> {
        pub const fn new(init: fn() -> T) -> Self {
            LocalKey {
                value: UnsafeCell::new(None),
                others: Mutex::new(alloc::collections::BTreeMap::new()),
                known: AtomicBool::new(false),
                init,
            }
        }
        pub fn with<R>(&'static self, f: impl FnOnce(&T) -> R) -> R {
            let id = thread_id();
            if id == 0 {
                // SAFETY: the first thread's value: only it reaches it, created once, never moved
                let v = unsafe { &mut *self.value.get() };
                if v.is_none() {
                    *v = Some((self.init)());
                }
                return f(v.as_ref().unwrap());
            }
            let p = {
                let mut m = self.others.lock().unwrap_or_else(|e| e.into_inner());
                *m.entry(id).or_insert_with(|| {
                    LIVE.fetch_add(1, Ordering::Relaxed);
                    alloc::boxed::Box::into_raw(alloc::boxed::Box::new((self.init)())) as usize
                })
            };
            if !self.known.swap(true, Ordering::AcqRel) {
                KEYS.lock().unwrap_or_else(|e| e.into_inner()).push(self);
            }
            // SAFETY: this thread's value, leaked from a Box, freed only when this thread ends
            f(unsafe { &*(p as *const T) })
        }
    }

    /// A path without a file system: only a name, for messages (`ImageConfig`).
    #[derive(Debug, Clone, PartialEq, Eq)]
    pub struct PathBuf(alloc::string::String);

    pub type Path = PathBuf;

    impl PathBuf {
        pub fn display(&self) -> &str {
            &self.0
        }
    }

    impl From<&str> for PathBuf {
        fn from(s: &str) -> Self {
            PathBuf(s.into())
        }
    }

    /// Poisoning does not exist here; the type keeps `std`'s `lock().unwrap()` shape.
    pub struct PoisonError<T>(T);

    impl<T> core::fmt::Debug for PoisonError<T> {
        fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
            f.write_str("PoisonError")
        }
    }

    impl<T> PoisonError<T> {
        pub fn into_inner(self) -> T {
            self.0
        }
    }

    pub type LockResult<T> = Result<T, PoisonError<T>>;

    /// Mutual exclusion by a spin flag. Threads of one processor only switch when they sleep, and
    /// nothing sleeps holding a lock (a condition wait releases it), so a holder always runs on;
    /// re-entrant locking (a bug) spins forever like `std` would deadlock.
    pub struct Mutex<T: ?Sized> {
        locked: AtomicBool,
        value: UnsafeCell<T>,
    }

    // SAFETY: access to `value` is serialized by `locked`
    unsafe impl<T: ?Sized + Send> Send for Mutex<T> {}
    // SAFETY: access to `value` is serialized by `locked`
    unsafe impl<T: ?Sized + Send> Sync for Mutex<T> {}

    impl<T> Mutex<T> {
        pub const fn new(value: T) -> Self {
            Mutex {
                locked: AtomicBool::new(false),
                value: UnsafeCell::new(value),
            }
        }
    }

    impl<T: ?Sized> Mutex<T> {
        pub fn lock(&self) -> LockResult<MutexGuard<'_, T>> {
            // not preempted from here to the guard's drop (`ThreadHooks::hold`)
            hold(true);
            while self
                .locked
                .compare_exchange_weak(false, true, Ordering::Acquire, Ordering::Relaxed)
                .is_err()
            {
                core::hint::spin_loop();
            }
            Ok(MutexGuard { m: self })
        }
    }

    impl<T: Default> Default for Mutex<T> {
        fn default() -> Self {
            Mutex::new(T::default())
        }
    }

    pub struct MutexGuard<'a, T: ?Sized> {
        m: &'a Mutex<T>,
    }

    impl<T: ?Sized> Deref for MutexGuard<'_, T> {
        type Target = T;
        fn deref(&self) -> &T {
            // SAFETY: the guard holds the lock
            unsafe { &*self.m.value.get() }
        }
    }

    impl<T: ?Sized> DerefMut for MutexGuard<'_, T> {
        fn deref_mut(&mut self) -> &mut T {
            // SAFETY: the guard holds the lock
            unsafe { &mut *self.m.value.get() }
        }
    }

    impl<T: ?Sized> Drop for MutexGuard<'_, T> {
        fn drop(&mut self) {
            self.m.locked.store(false, Ordering::Release);
            hold(false);
        }
    }

    /// Result of `Condvar::wait_timeout`.
    pub struct WaitTimeoutResult(bool);

    impl WaitTimeoutResult {
        pub fn timed_out(&self) -> bool {
            self.0
        }
    }

    /// Condition variable without blocking: a notification bumps a counter; a wait releases the
    /// lock and sleeps by steps of a millisecond (through the host's hook) until the counter moves
    /// or its time is up. `wait` returns after one step at most (a spurious wake-up, allowed as
    /// with `std`: callers re-check their condition in a loop), so a notification is seen within
    /// a millisecond and a timed wait ends early when notified.
    #[derive(Default)]
    pub struct Condvar {
        seq: AtomicU64,
    }

    impl Condvar {
        pub const fn new() -> Self {
            Condvar { seq: AtomicU64::new(0) }
        }
        pub fn notify_one(&self) {
            self.seq.fetch_add(1, Ordering::Release);
        }
        pub fn notify_all(&self) {
            self.seq.fetch_add(1, Ordering::Release);
        }
        pub fn wait<'a, T>(&self, g: MutexGuard<'a, T>) -> LockResult<MutexGuard<'a, T>> {
            let m = g.m;
            drop(g);
            sleep_for(Duration::from_millis(1));
            m.lock()
        }
        pub fn wait_timeout<'a, T>(&self, g: MutexGuard<'a, T>, d: Duration) -> LockResult<(MutexGuard<'a, T>, WaitTimeoutResult)> {
            let m = g.m;
            let seen = self.seq.load(Ordering::Acquire);
            drop(g);
            let end = (clocks().monotonic_ns)().saturating_add(d.as_nanos().min(u128::from(u64::MAX)) as u64);
            let mut timed_out = true;
            loop {
                let now = (clocks().monotonic_ns)();
                if now >= end {
                    break;
                }
                if self.seq.load(Ordering::Acquire) != seen {
                    timed_out = false;
                    break;
                }
                sleep_for(Duration::from_nanos((end - now).min(1_000_000)));
            }
            m.lock()
                .map(|g| (g, WaitTimeoutResult(timed_out)))
                .map_err(|e| PoisonError((e.0, WaitTimeoutResult(timed_out))))
        }
    }

    /// A cell written once (single-threaded: the first `get_or_init` wins).
    pub struct OnceLock<T> {
        init: AtomicBool,
        busy: AtomicBool,
        value: UnsafeCell<Option<T>>,
    }

    // SAFETY: written once under `busy`, read only after `init`
    unsafe impl<T: Send + Sync> Sync for OnceLock<T> {}
    // SAFETY: as above
    unsafe impl<T: Send> Send for OnceLock<T> {}

    impl<T> Default for OnceLock<T> {
        fn default() -> Self {
            Self::new()
        }
    }

    impl<T> OnceLock<T> {
        pub const fn new() -> Self {
            OnceLock {
                init: AtomicBool::new(false),
                busy: AtomicBool::new(false),
                value: UnsafeCell::new(None),
            }
        }
        pub fn get(&self) -> Option<&T> {
            if self.init.load(Ordering::Acquire) {
                // SAFETY: written before `init` was set, never again
                unsafe { (*self.value.get()).as_ref() }
            } else {
                None
            }
        }
        pub fn set(&self, v: T) -> Result<(), T> {
            let mut v = Some(v);
            self.get_or_init(|| v.take().unwrap());
            match v {
                Some(v) => Err(v),
                None => Ok(()),
            }
        }
        pub fn get_or_init(&self, f: impl FnOnce() -> T) -> &T {
            if let Some(v) = self.get() {
                return v;
            }
            while self
                .busy
                .compare_exchange_weak(false, true, Ordering::Acquire, Ordering::Relaxed)
                .is_err()
            {
                core::hint::spin_loop();
            }
            if !self.init.load(Ordering::Acquire) {
                let v = f();
                // SAFETY: under `busy`, before `init`: nobody reads it yet
                unsafe { *self.value.get() = Some(v) };
                self.init.store(true, Ordering::Release);
            }
            self.busy.store(false, Ordering::Release);
            self.get().unwrap()
        }
    }

    /// Monotonic instant, in nanoseconds of the host's clock.
    #[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
    pub struct Instant(u64);

    impl Instant {
        pub fn now() -> Instant {
            Instant((clocks().monotonic_ns)())
        }
        pub fn duration_since(&self, earlier: Instant) -> Duration {
            self.saturating_duration_since(earlier)
        }
        pub fn saturating_duration_since(&self, earlier: Instant) -> Duration {
            Duration::from_nanos(self.0.saturating_sub(earlier.0))
        }
        pub fn checked_duration_since(&self, earlier: Instant) -> Option<Duration> {
            self.0.checked_sub(earlier.0).map(Duration::from_nanos)
        }
        pub fn elapsed(&self) -> Duration {
            Instant::now().saturating_duration_since(*self)
        }
        pub fn checked_add(&self, d: Duration) -> Option<Instant> {
            u64::try_from(d.as_nanos()).ok().and_then(|n| self.0.checked_add(n)).map(Instant)
        }
        pub fn checked_sub(&self, d: Duration) -> Option<Instant> {
            u64::try_from(d.as_nanos()).ok().and_then(|n| self.0.checked_sub(n)).map(Instant)
        }
    }

    impl Add<Duration> for Instant {
        type Output = Instant;
        fn add(self, d: Duration) -> Instant {
            self.checked_add(d).expect("overflow when adding duration to instant")
        }
    }

    impl AddAssign<Duration> for Instant {
        fn add_assign(&mut self, d: Duration) {
            *self = *self + d;
        }
    }

    impl Sub<Duration> for Instant {
        type Output = Instant;
        fn sub(self, d: Duration) -> Instant {
            self.checked_sub(d).expect("overflow when subtracting duration from instant")
        }
    }

    impl Sub<Instant> for Instant {
        type Output = Duration;
        fn sub(self, other: Instant) -> Duration {
            self.saturating_duration_since(other)
        }
    }

    /// Wall-clock time, in nanoseconds since the Unix epoch.
    #[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
    pub struct SystemTime(u64);

    pub const UNIX_EPOCH: SystemTime = SystemTime(0);

    impl SystemTime {
        pub fn now() -> SystemTime {
            SystemTime((clocks().wall_ns)())
        }
        pub fn duration_since(&self, earlier: SystemTime) -> Result<Duration, Duration> {
            if self.0 >= earlier.0 {
                Ok(Duration::from_nanos(self.0 - earlier.0))
            } else {
                Err(Duration::from_nanos(earlier.0 - self.0))
            }
        }
    }
}

/// `thread_local!` without `std`: a `LocalKey` (one value per thread).
#[cfg(target_os = "none")]
#[macro_export]
macro_rules! thread_local {
    () => {};
    ($(#[$a:meta])* $v:vis static $n:ident : $t:ty = const { $e:expr } ; $($rest:tt)*) => {
        $(#[$a])* $v static $n: $crate::sys::LocalKey<$t> = $crate::sys::LocalKey::new(|| $e);
        $crate::thread_local!($($rest)*);
    };
    ($(#[$a:meta])* $v:vis static $n:ident : $t:ty = $e:expr ; $($rest:tt)*) => {
        $(#[$a])* $v static $n: $crate::sys::LocalKey<$t> = $crate::sys::LocalKey::new(|| $e);
        $crate::thread_local!($($rest)*);
    };
}
