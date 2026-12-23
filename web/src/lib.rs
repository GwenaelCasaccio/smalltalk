//! La VM et le Smalltalk dans une page web (plan WASM, étape 2). Réacteur wasm32-wasip1 (pas de
//! `main`) piloté par un Worker (`web/www/worker.js`) : le Worker démarre le système
//! (`web_boot`), le fait avancer par tranches (`web_run` : jamais bloquant, la VM est garée quand
//! elle attend une touche ou un délai), passe les octets tapés dans le terminal (`web_feed`, décodés
//! comme ceux d'un vrai terminal) et lit ce qu'il faut afficher (`web_output`).
//!
//! Le démarrage est celui de la CLI `st` (`src/bin/st.rs`) : runtime et noyau embarqués, pilote
//! `(st-cli-main!)`, éléments de démarrage (réglages puis noyau), système de fichiers en mémoire
//! (`MemFs`). Image en mémoire (`Vm::set_image_memory`) : le Worker passe à `web_boot` l'image
//! téléchargée (`st.img`, faite à la construction par `wasm/web-image.mjs`) ; sans elle, ou si elle
//! ne correspond pas à ce code, le noyau est chargé depuis ses sources et l'image écrite est lisible
//! par `web_saved_image`.

use std::cell::RefCell;
use std::collections::VecDeque;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use vm::fs::{Fs, MemFs, Notifier};
use vm::lang::{CompileOptions, compile_runtime};
use vm::term::{Io, KeyDecoder, Wake};
use vm::{Status, Vm};

include!(concat!(env!("OUT_DIR"), "/embedded.rs"));

mod net;

/// État partagé entre le terminal vu par la VM et les fonctions exportées.
#[derive(Default)]
struct Term {
    keys: VecDeque<u64>,
    out: Vec<u8>,
    size: (u16, u16),
    decoder: KeyDecoder,
}

/// Terminal de la page : touches mises en file par `web_feed`, sortie lue par `web_output`.
struct WebIo(Arc<Mutex<Term>>);

impl Io for WebIo {
    fn read_key(&mut self) -> Option<u64> {
        // appelée par la VM seulement quand `wait_event` a dit qu'une touche attend
        self.0.lock().unwrap().keys.pop_front()
    }
    fn put(&mut self, byte: u8) {
        self.0.lock().unwrap().out.push(byte);
    }
    fn flush(&mut self) {}
    fn size(&self) -> (u16, u16) {
        self.0.lock().unwrap().size
    }
    fn take_key(&mut self, key: u64) -> bool {
        let mut t = self.0.lock().unwrap();
        match t.keys.iter().position(|&k| k == key) {
            Some(i) => {
                t.keys.remove(i);
                true
            }
            None => false,
        }
    }
    fn wait_event(&mut self, _timeout: Option<Duration>) -> Wake {
        if self.0.lock().unwrap().keys.is_empty() {
            Wake::Timeout
        } else {
            Wake::Input
        }
    }
}

/// Système de fichiers de la VM, partagé avec les fonctions exportées (persistance : `web_files`,
/// `web_load_files`).
struct SharedFs(Arc<Mutex<MemFs>>);

impl Fs for SharedFs {
    fn call(&mut self, op: u64, a: &[u8], b: &[u8]) -> (i64, Vec<u8>) {
        // réseau par le relais (net.rs), aléa du navigateur ; le reste : MemFs
        let pa = String::from_utf8_lossy(a);
        if let Some(r) = net::NET.with(|n| vm::fs::net_call(&mut *n.borrow_mut(), op, &pa, b)) {
            return r;
        }
        if op == vm::fs::CRYPTO {
            return vm::net::crypto(&pa, b, &mut net::random);
        }
        self.0.lock().unwrap().call(op, a, b)
    }
    fn set_notifier(&mut self, n: Notifier) {
        net::NET.with(|net| net.borrow_mut().set_notifier(n.clone()));
        self.0.lock().unwrap().set_notifier(n);
    }
    fn busy(&self) -> bool {
        net::NET.with(|n| n.borrow().busy()) || self.0.lock().unwrap().busy()
    }
}

struct State {
    vm: Vm,
    fs: Arc<Mutex<MemFs>>,
    term: Arc<Mutex<Term>>,
    /// Image écrite par la VM, pas encore lue par le Worker.
    saved: Option<Vec<u8>>,
}

thread_local! {
    static STATE: RefCell<Option<State>> = const { RefCell::new(None) };
    /// Texte à rendre quand il n'y a pas (ou plus) de VM : erreur de démarrage, fin.
    static NOTES: RefCell<Vec<u8>> = const { RefCell::new(Vec::new()) };
}

fn note(s: &str) {
    NOTES.with(|n| n.borrow_mut().extend_from_slice(s.replace('\n', "\r\n").as_bytes()));
}

/// Chaîne Smalltalk littérale.
fn st_string(s: &str) -> String {
    format!("'{}'", s.replace('\'', "''"))
}

/// Mémoire pour un texte que le Worker écrit avant un appel (`web_feed`).
#[unsafe(no_mangle)]
pub extern "C" fn web_alloc(len: usize) -> *mut u8 {
    let mut v = Vec::<u8>::with_capacity(len.max(1));
    let p = v.as_mut_ptr();
    std::mem::forget(v);
    p
}

/// Rend la mémoire de `web_alloc`.
///
/// # Safety
/// `ptr` et `len` viennent d'un même appel de `web_alloc`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn web_free(ptr: *mut u8, len: usize) {
    // SAFETY: rendu tel qu'alloué par web_alloc (capacité len.max(1), longueur 0).
    drop(unsafe { Vec::from_raw_parts(ptr, 0, len.max(1)) });
}

/// Démarre le système : `mode` 1 = REPL, 2 = bureau ; `heap_mb` = tas Smalltalk (Mo) ; image
/// (`img`, `img_len` octets, mémoire de `web_alloc` ; 0 = aucune). Rend 0, ou -1 (message dans
/// `web_output`).
///
/// # Safety
/// `img` désigne `img_len` octets lisibles (ou `img_len` vaut 0).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn web_boot(cols: u32, rows: u32, mode: u32, heap_mb: u32, img: *const u8, img_len: usize) -> i32 {
    // SAFETY: le Worker a écrit img_len octets à img (web_alloc).
    let image = (img_len > 0).then(|| unsafe { std::slice::from_raw_parts(img, img_len) }.to_vec());
    match boot(cols, rows, mode, heap_mb, image) {
        Ok(s) => {
            STATE.with(|st| *st.borrow_mut() = Some(s));
            0
        }
        Err(e) => {
            note(&format!("erreur au démarrage : {e}\n"));
            -1
        }
    }
}

/// Le programme de la page (runtime, pilote), compilé pour un tas de `heap`
/// octets : le même dans le Worker de la page et dans ceux des conteneurs (un instantané ne se
/// reprend que dans le même programme).
fn compile_program(heap: u64) -> Result<vm::lang::Compiled, String> {
    let runtime: Vec<(String, &str)> = RUNTIME.iter().map(|(n, s)| (format!("st/{n}"), *s)).collect();
    let driver = "(st-cli-main!)\n";
    let mut srcs: Vec<(&str, &str)> = runtime.iter().map(|(n, s)| (n.as_str(), *s)).collect();
    srcs.push(("(pilote)", driver));
    // mémoire Lisp, en cellules : les deux blocs du tas Smalltalk (om-init!, réservés à la taille
    // maximale du tas, `heap_max_bytes`, comme la CLI avec --heap-max ; l'ancien tas part de `heap`
    // et grandit) et 32 Mo pour le reste (runtime, unités Lisp, piece tables de l'éditeur ; ≈ 8 Mo
    // après le démarrage). Sous wasm32, cette mémoire vient de memory.grow (vm::memory, `pages`) :
    // seules les pages écrites comptent, la réserve ne coûte rien.
    let opts = CompileOptions {
        heap_cells: (2 * heap_max_bytes(heap) + (32 << 20)) / 8,
        prelude: true,
        spare_globals: 1024,
    };
    compile_runtime(&srcs, &opts).map_err(|e| e.to_string())
}

fn heap_bytes(heap_mb: u32) -> u64 {
    u64::from(heap_mb.clamp(8, 256)) << 20
}

/// Taille maximale du tas pour un tas de départ de `heap` octets : 8 fois plus, 512 Mo au plus
/// (le tas de 64 Mo de la page peut grandir jusqu'à 512 Mo ; la mémoire wasm32 de la VM,
/// 2 × 512 + 32 Mo, tient sous les 4 Go, conteneurs à part : chacun dans son Worker).
fn heap_max_bytes(heap: u64) -> u64 {
    (heap * 8).min(512 << 20).max(heap)
}

fn boot(cols: u32, rows: u32, mode: u32, heap_mb: u32, image: Option<Vec<u8>>) -> Result<State, String> {
    let heap = heap_bytes(heap_mb);
    // après le noyau, comme la CLI : globales du système, puis extensions (aucune ici)
    let late = [
        format!(
            "Smalltalk at: #StExecutable put: {}.\nSmalltalk at: #KernelDirectory put: nil.\n",
            st_string("st-web")
        ),
        "Smalltalk at: #ExtensionFiles put: {}.\n".to_string(),
    ];
    // réglages (src/bin/st.rs) : tas, pas de modèle de conteneur, mode, taille du noyau, textes
    // d'après le noyau, compilateur Smalltalk après le démarrage (celui du runtime, écrit en Lisp,
    // n'est plus lié depuis l'étape 10h-6 de l'épique #299), pas de bootstrap, JIT des méthodes coupé (1 : sans JIT de
    // l'étage 1, sa traduction ne paierait pas), tas maximal (l'ancien tas grandit vers 4 fois ce qui
    // y vit : heap-grow!), pas d'image chaude du binaire, pas d'optimiseur, pas de mesures
    let heap_max = heap_max_bytes(heap);
    let mut boot: Vec<Vec<u8>> = vec![
        format!(
            "{heap} 0 {} {} {} 1 0 1 {heap_max} 0 0 0",
            mode.clamp(1, 2),
            KERNEL.len(),
            late.len()
        )
        .into_bytes(),
    ];
    for (name, src) in KERNEL {
        boot.push(name.as_bytes().to_vec());
        boot.push(src.as_bytes().to_vec());
    }
    for s in &late {
        boot.push(s.clone().into_bytes());
    }
    let compiled = compile_program(heap)?;
    let mut vm = compiled.vm(1 << 16).map_err(|e| e.to_string())?;
    // empreinte de l'image (comme la CLI st, sans le mode ni la taille du terminal : l'image est
    // prise avant) : code, réglages, noyau
    let code: Vec<u8> = compiled.code.iter().flat_map(|i| i.encode()).flat_map(u64::to_le_bytes).collect();
    let cfg = format!("web {} {} {heap} {heap_max} 0 0", env!("CARGO_PKG_VERSION"), compiled.memory_cells);
    let mut parts: Vec<&[u8]> = vec![&code, cfg.as_bytes()];
    for (n, s) in KERNEL {
        parts.push(n.as_bytes());
        parts.push(s.as_bytes());
    }
    vm.set_image_memory(vm::image::fingerprint(&parts), image);
    vm.set_boot_items(boot);
    if let Some(k) = vm::lang::bootobj::kernel_object() {
        vm.set_kernel_object(k);
    }
    let fs = Arc::new(Mutex::new(MemFs::default()));
    // heure de la page (MemFs a sinon une heure fixe, celle des tests)
    if let Ok(d) = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH) {
        fs.lock().unwrap().set_time(d.as_secs() as i64, 0);
    }
    // plateforme vue par le Smalltalk (88-platform.st : presse-papiers par la page…)
    fs.lock().unwrap().call(vm::fs::SETENV, b"ST_PLATFORM", b"web");
    vm.set_fs(Box::new(SharedFs(fs.clone())));
    let term = Arc::new(Mutex::new(Term {
        size: (cols.clamp(20, 1000) as u16, rows.clamp(5, 500) as u16),
        ..Term::default()
    }));
    vm.set_io(Box::new(WebIo(term.clone())));
    Ok(State { vm, fs, term, saved: None })
}

/// Fait avancer la VM d'au plus `budget` instructions : 0 = tranche finie (à rappeler), 1 = garée
/// (attend une touche ou `web_park_ms`), 2 = terminée, 3 = erreur (message dans `web_output`),
/// -1 = pas de VM.
#[unsafe(no_mangle)]
pub extern "C" fn web_run(budget: u32) -> i32 {
    STATE.with(|st| {
        let mut st = st.borrow_mut();
        let Some(s) = st.as_mut() else { return -1 };
        match s.vm.run_slice(u64::from(budget.max(1))) {
            Ok(Status::Halted) => {
                let text = s.vm.text();
                note(&String::from_utf8_lossy(&text));
                note("\n[fin du programme]\n");
                2
            }
            Ok(Status::Parked) => 1,
            Ok(_) => 0,
            Err(e) => {
                // pile d'appels du runtime d'après les métadonnées de la VM (diagnostic d'un trap)
                let frames = vm::lang::debug::DebugInfo::decode(&s.vm.current_debug_info())
                    .map(|i| {
                        i.frames(&s.vm)
                            .iter()
                            .take(12)
                            .map(|f| i.frame_line(f))
                            .collect::<Vec<_>>()
                            .join("\n  ")
                    })
                    .unwrap_or_default();
                note(&format!("\nerreur de la VM : {e}\n  {frames}\n"));
                3
            }
        }
    })
}

/// Délai (ms) avant lequel une VM garée n'a rien à faire sans touche ; -1 = sans délai (elle attend
/// une touche).
#[unsafe(no_mangle)]
pub extern "C" fn web_park_ms() -> i32 {
    STATE.with(|st| {
        st.borrow()
            .as_ref()
            .and_then(|s| s.vm.park_timeout())
            .map_or(-1, |d| d.as_millis().min(i32::MAX as u128) as i32)
    })
}

/// Octets tapés dans le terminal (`ptr`, `len` : mémoire de `web_alloc`).
///
/// # Safety
/// `ptr` désigne `len` octets lisibles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn web_feed(ptr: *const u8, len: usize) {
    // SAFETY: le Worker a écrit len octets à ptr (web_alloc).
    let bytes = unsafe { std::slice::from_raw_parts(ptr, len) };
    STATE.with(|st| {
        if let Some(s) = st.borrow().as_ref() {
            let mut t = s.term.lock().unwrap();
            let mut out = Vec::new();
            for &b in bytes {
                t.decoder.feed(b, &mut out);
            }
            t.keys.extend(out);
        }
    });
}

/// Plus rien n'est arrivé depuis un moment : un Échap seul en attente est la touche Échap.
#[unsafe(no_mangle)]
pub extern "C" fn web_key_timeout() {
    STATE.with(|st| {
        if let Some(s) = st.borrow().as_ref() {
            let mut t = s.term.lock().unwrap();
            if t.decoder.pending() {
                let mut out = Vec::new();
                t.decoder.timeout(&mut out);
                t.keys.extend(out);
            }
        }
    });
}

/// Taille du terminal changée : la VM reçoit SIGWINCH (le bureau se redessine).
#[unsafe(no_mangle)]
pub extern "C" fn web_resize(cols: u32, rows: u32) {
    STATE.with(|st| {
        if let Some(s) = st.borrow_mut().as_mut() {
            s.term.lock().unwrap().size = (cols.clamp(20, 1000) as u16, rows.clamp(5, 500) as u16);
            let _ = s.vm.raise(vm::signal::SIGWINCH);
        }
    });
}

/// Copie au plus `cap` octets à afficher dans `ptr` (mémoire de `web_alloc`) : rend leur nombre.
///
/// # Safety
/// `ptr` désigne `cap` octets inscriptibles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn web_output(ptr: *mut u8, cap: usize) -> usize {
    let mut data = NOTES.with(|n| std::mem::take(&mut *n.borrow_mut()));
    STATE.with(|st| {
        if let Some(s) = st.borrow().as_ref() {
            let mut t = s.term.lock().unwrap();
            let mut out = std::mem::take(&mut t.out);
            out.append(&mut data);
            data = out;
        }
    });
    let n = data.len().min(cap);
    // SAFETY: le Worker a réservé cap octets à ptr.
    unsafe { std::ptr::copy_nonoverlapping(data.as_ptr(), ptr, n) };
    if n < data.len() {
        // le reste attend l'appel suivant
        NOTES.with(|nb| {
            let mut v = data[n..].to_vec();
            v.extend(nb.borrow_mut().drain(..));
            *nb.borrow_mut() = v;
        });
    }
    n
}

/// Taille de la dernière image écrite par la VM (0 : aucune pour l'instant).
#[unsafe(no_mangle)]
pub extern "C" fn web_saved_image_len() -> usize {
    STATE.with(|st| {
        let mut st = st.borrow_mut();
        let Some(s) = st.as_mut() else { return 0 };
        if s.saved.is_none() {
            s.saved = s.vm.take_saved_image();
        }
        s.saved.as_ref().map_or(0, Vec::len)
    })
}

/// Copie l'image écrite (`web_saved_image_len` octets) dans `ptr`, et l'oublie.
///
/// # Safety
/// `ptr` désigne `web_saved_image_len()` octets inscriptibles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn web_saved_image(ptr: *mut u8) {
    STATE.with(|st| {
        if let Some(s) = st.borrow_mut().as_mut()
            && let Some(img) = s.saved.take()
        {
            // SAFETY: le Worker a réservé la taille rendue par web_saved_image_len.
            unsafe { std::ptr::copy_nonoverlapping(img.as_ptr(), ptr, img.len()) };
        }
    });
}

/// Notes de l'image (lue, écrite, ignorée et pourquoi), une par ligne, dans `web_output`.
#[unsafe(no_mangle)]
pub extern "C" fn web_image_notes() {
    STATE.with(|st| {
        if let Some(s) = st.borrow().as_ref() {
            for n in s.vm.image_notes() {
                eprintln!("image : {n}");
            }
        }
    });
}

/// Décalage du fuseau de la page (secondes à l'est de l'UTC), pour les dates locales.
#[unsafe(no_mangle)]
pub extern "C" fn web_set_timezone(offset_secs: i32) {
    STATE.with(|st| {
        if let Some(s) = st.borrow().as_ref()
            && let Ok(d) = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH)
        {
            s.fs.lock().unwrap().set_time(d.as_secs() as i64, i64::from(offset_secs));
        }
    });
}

thread_local! {
    static FILES: RefCell<Vec<u8>> = const { RefCell::new(Vec::new()) };
}

/// Enregistre les fichiers de la VM (`MemFs::save_files`) : rend leur taille, à lire par
/// `web_files`.
#[unsafe(no_mangle)]
pub extern "C" fn web_files_len() -> usize {
    let data = STATE.with(|st| st.borrow().as_ref().map(|s| s.fs.lock().unwrap().save_files()));
    let n = data.as_ref().map_or(0, Vec::len);
    FILES.with(|f| *f.borrow_mut() = data.unwrap_or_default());
    n
}

/// Copie l'enregistrement préparé par `web_files_len` dans `ptr`.
///
/// # Safety
/// `ptr` désigne `web_files_len()` octets inscriptibles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn web_files(ptr: *mut u8) {
    FILES.with(|f| {
        let data = std::mem::take(&mut *f.borrow_mut());
        // SAFETY: le Worker a réservé la taille rendue par web_files_len.
        unsafe { std::ptr::copy_nonoverlapping(data.as_ptr(), ptr, data.len()) };
    });
}

/// Recharge des fichiers enregistrés (à appeler après `web_boot`, avant `web_run`) : 0, ou -1 si
/// l'enregistrement est invalide.
///
/// # Safety
/// `ptr` désigne `len` octets lisibles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn web_load_files(ptr: *const u8, len: usize) -> i32 {
    // SAFETY: le Worker a écrit len octets à ptr (web_alloc).
    let data = unsafe { std::slice::from_raw_parts(ptr, len) };
    STATE.with(|st| match st.borrow().as_ref() {
        Some(s) if s.fs.lock().unwrap().load_files(data) => 0,
        _ => -1,
    })
}

// --- Conteneurs dans des Web Workers (plan WASM, étape 4 ; `vm::vm::remote`) -----------------

/// La page sait lancer des Workers (imports `vmworker`) : les conteneurs y vont (`worker.js`).
#[unsafe(no_mangle)]
pub extern "C" fn web_enable_workers(on: u32) {
    vm::vm::remote::enable(on != 0);
}

/// Ce que rend le Worker du conteneur `handle` (`kind` : `remote::EV_*`), pour la VM de ce module.
///
/// # Safety
/// `ptr` désigne `len` octets lisibles (mémoire de `web_alloc`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn web_deliver(handle: i32, kind: i32, ptr: *const u8, len: usize) {
    // SAFETY: écrit par le Worker avant l'appel.
    let data = if len == 0 {
        &[][..]
    } else {
        unsafe { std::slice::from_raw_parts(ptr, len) }
    };
    vm::vm::remote::deliver(handle, kind, data);
}

/// Dans le Worker d'un conteneur : reprend l'instantané (`snap`, `len` octets) de la VM copiée,
/// dans le programme compilé pour le même tas (`heap_mb`). Rend 0, ou -1 (message dans
/// `web_output`).
///
/// # Safety
/// `snap` désigne `len` octets lisibles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn web_boot_child(heap_mb: u32, snap: *const u8, len: usize) -> i32 {
    // SAFETY: écrit par le Worker avant l'appel.
    let data = unsafe { std::slice::from_raw_parts(snap, len) };
    let r = (|| -> Result<Vm, String> {
        let mut vm = match PREPARED.with(|p| p.borrow_mut().take()) {
            Some((h, vm)) if h == heap_mb => vm,
            _ => fresh_child(heap_mb)?,
        };
        vm.restore_snapshot(data)?;
        vm::vm::remote::child_link(&mut vm);
        Ok(vm)
    })();
    match r {
        Ok(vm) => {
            let state = State {
                vm,
                fs: Arc::new(Mutex::new(MemFs::default())),
                term: Arc::new(Mutex::new(Term::default())),
                saved: None,
            };
            STATE.with(|st| *st.borrow_mut() = Some(state));
            0
        }
        Err(e) => {
            note(&format!("conteneur : {e}\n"));
            -1
        }
    }
}

thread_local! {
    /// VM préparée d'avance (`web_prepare_child`) : programme compilé, en attente d'un instantané.
    static PREPARED: RefCell<Option<(u32, Vm)>> = const { RefCell::new(None) };
}

fn fresh_child(heap_mb: u32) -> Result<Vm, String> {
    let mut vm = compile_program(heap_bytes(heap_mb))?.vm(1 << 16).map_err(|e| e.to_string())?;
    // objet du noyau, comme pour la VM de la page : un conteneur démarré à vide (noyau réduit du bac
    // à sable) charge ses fichiers depuis lui (le runtime n'a plus de compilateur écrit en Lisp
    // depuis l'étape 10h-6 de l'épique #299)
    if let Some(k) = vm::lang::bootobj::kernel_object() {
        vm.set_kernel_object(k);
    }
    Ok(vm)
}

/// Dans un Worker de conteneur créé d'avance : compile le programme (le plus long d'un démarrage)
/// avant qu'un instantané n'arrive. Rend 0, ou -1.
#[unsafe(no_mangle)]
pub extern "C" fn web_prepare_child(heap_mb: u32) -> i32 {
    match fresh_child(heap_mb) {
        Ok(vm) => {
            PREPARED.with(|p| *p.borrow_mut() = Some((heap_mb, vm)));
            0
        }
        Err(_) => -1,
    }
}

/// Dans le Worker d'un conteneur : une tranche (`remote::child_run`) : 0 à rappeler, 1 garée, 2
/// finie, 3 morte, 4 en pause ; -1 pas de VM.
#[unsafe(no_mangle)]
pub extern "C" fn web_child_run(budget: u32) -> i32 {
    STATE.with(|st| match st.borrow_mut().as_mut() {
        Some(s) => vm::vm::remote::child_run(&mut s.vm, u64::from(budget.max(1))),
        None => -1,
    })
}

/// Dans le Worker d'un conteneur : ce que le parent envoie (`kind` : `remote::TO_CHILD_*`).
///
/// # Safety
/// `ptr` désigne `len` octets lisibles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn web_child_deliver(kind: i32, ptr: *const u8, len: usize) {
    // SAFETY: écrit par le Worker avant l'appel.
    let data = if len == 0 {
        &[][..]
    } else {
        unsafe { std::slice::from_raw_parts(ptr, len) }
    };
    STATE.with(|st| {
        if let Some(s) = st.borrow().as_ref() {
            vm::vm::remote::child_deliver(&s.vm, kind, data);
        }
    });
}

thread_local! {
    /// Instantané pris par `web_child_snapshot_len`, lu par `web_child_snapshot`.
    static SNAP: RefCell<Vec<u8>> = const { RefCell::new(Vec::new()) };
}

/// Dans le Worker d'un conteneur : instantané pour une copie (`VM_SPAWN from=`) ; sa taille, ou 0
/// s'il ne peut pas être copié (il n'attend pas).
#[unsafe(no_mangle)]
pub extern "C" fn web_child_snapshot_len() -> usize {
    let snap = STATE.with(|st| st.borrow().as_ref().and_then(|s| vm::vm::remote::child_snapshot(&s.vm)));
    let snap = snap.unwrap_or_default();
    let n = snap.len();
    SNAP.with(|s| *s.borrow_mut() = snap);
    n
}

/// Copie l'instantané de `web_child_snapshot_len` à `ptr`.
///
/// # Safety
/// `ptr` désigne autant d'octets écrivables.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn web_child_snapshot(ptr: *mut u8) {
    SNAP.with(|s| {
        let s = std::mem::take(&mut *s.borrow_mut());
        // SAFETY: le Worker a alloué s.len() octets à ptr.
        unsafe { std::ptr::copy_nonoverlapping(s.as_ptr(), ptr, s.len()) };
    });
}

/// Ce que rend la WebSocket de la socket `id` (`kind` : connectée (données = empreinte TLS),
/// données, fin, erreur (texte)) : la VM est réveillée.
///
/// # Safety
/// `ptr` désigne `len` octets lisibles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn web_net_event(id: u32, kind: i32, ptr: *const u8, len: usize) {
    // SAFETY: écrit par le Worker avant l'appel.
    let data = if len == 0 {
        &[][..]
    } else {
        unsafe { std::slice::from_raw_parts(ptr, len) }
    };
    net::NET.with(|n| n.borrow_mut().event(u64::from(id), kind, data));
}
