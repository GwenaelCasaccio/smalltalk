//! Tests du bureau Smalltalk plein écran (`Desktop open`) : des événements clavier/souris sont
//! injectés, la sortie ANSI est rejouée par un mini-émulateur de terminal et on examine l'écran
//! affiché juste avant la sortie de l'écran alternatif.
mod common;

use common::{Step, at};
use vm::term::*;

/// Fait ces étapes (après le noyau) avec ces événements sur un terminal cols x rows ; renvoie les
/// octets écrits.
fn run_with(entry: &[Step], keys: Vec<u64>, cols: u16, rows: u16) -> Vec<u8> {
    let mut vm = make_vm(entry, keys, cols, rows);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    vm.text()
}

fn make_vm(entry: &[Step], keys: Vec<u64>, cols: u16, rows: u16) -> vm::Vm {
    // runtime et image du noyau partagés par tous les tests (tests/common) ; 128 Mo : tas
    // Smalltalk, modèle des conteneurs et conteneur du bac à sable des plans
    // saisie strictement dans l'ordre (comme une interface qui traite les touches une à une) : les
    // raccourcis du bureau ne passent pas devant une application occupée, même longtemps (les tests
    // de la réactivité le règlent eux-mêmes)
    let mut steps = vec![Step::Load("Eval [ Desktop unresponsiveMicros: 1000000000000000 ]".into())];
    steps.extend(entry.iter().cloned());
    let mut vm = common::st_image(common::ST_HEAP_CELLS, || {
        Some(Box::new(vm::fs::MemFs::new().with_env("HOME", "/home")))
    })
    .vm(&steps);
    vm.set_fs(Box::new(vm::fs::MemFs::new().with_env("HOME", "/home")));
    vm.set_term_size(cols, rows);
    // horloge virtuelle : délai de grâce des do-it, Delay et touches programmées déterministes
    vm.set_virtual_clock();
    vm.feed_keys(keys);
    vm
}

/// Émulateur minimal : déplacement (`CSI r;c H`), effacement (`CSI 2J`), écran alternatif
/// (`CSI ?1049h/l`) ; les attributs (`m`) et les autres séquences sont ignorés.
struct Term {
    cols: usize,
    rows: usize,
    main: Vec<Vec<char>>,
    alt: Vec<Vec<char>>,
    in_alt: bool,
    x: usize,
    y: usize,
    /// dernier contenu de l'écran alternatif avant d'en sortir
    last_alt: Option<Vec<String>>,
}

impl Term {
    fn new(cols: usize, rows: usize) -> Self {
        let blank = vec![vec![' '; cols]; rows];
        Term {
            cols,
            rows,
            main: blank.clone(),
            alt: blank,
            in_alt: false,
            x: 0,
            y: 0,
            last_alt: None,
        }
    }

    fn grid(&mut self) -> &mut Vec<Vec<char>> {
        if self.in_alt { &mut self.alt } else { &mut self.main }
    }

    fn text_of(g: &[Vec<char>]) -> Vec<String> {
        g.iter().map(|r| r.iter().collect::<String>().trim_end().to_string()).collect()
    }

    fn put(&mut self, c: char) {
        match c {
            '\n' => {
                self.x = 0;
                self.y = (self.y + 1).min(self.rows - 1);
            }
            '\r' => self.x = 0,
            c => {
                if self.x < self.cols && self.y < self.rows {
                    let (x, y) = (self.x, self.y);
                    self.grid()[y][x] = c;
                }
                self.x += 1;
            }
        }
    }

    fn csi(&mut self, params: &str, fin: char) {
        let nums: Vec<usize> = params.trim_start_matches('?').split(';').map(|p| p.parse().unwrap_or(0)).collect();
        match fin {
            'H' => {
                self.y = nums.first().copied().unwrap_or(1).max(1) - 1;
                self.x = nums.get(1).copied().unwrap_or(1).max(1) - 1;
            }
            'J' => {
                let (c, r) = (self.cols, self.rows);
                *self.grid() = vec![vec![' '; c]; r];
            }
            'h' | 'l' if params.starts_with('?') && nums.contains(&1049) => {
                if fin == 'h' {
                    self.in_alt = true;
                    self.alt = vec![vec![' '; self.cols]; self.rows];
                } else {
                    self.last_alt = Some(Self::text_of(&self.alt));
                    self.in_alt = false;
                }
            }
            _ => {}
        }
    }

    fn feed(&mut self, bytes: &[u8]) {
        let s = String::from_utf8_lossy(bytes).into_owned();
        let mut it = s.chars().peekable();
        while let Some(c) = it.next() {
            if c == '\x1b' && it.peek() == Some(&'[') {
                it.next();
                let mut params = String::new();
                for d in it.by_ref() {
                    if ('@'..='~').contains(&d) {
                        self.csi(&params, d);
                        break;
                    }
                    params.push(d);
                }
            } else {
                self.put(c);
            }
        }
    }
}

fn typed(s: &str) -> Vec<u64> {
    s.chars().map(|c| if c == '\n' { KEY_ENTER } else { c as u64 }).collect()
}

fn ctrl(c: char) -> u64 {
    c as u64 | CTRL
}

fn f(n: u64) -> u64 {
    KEY_F1 + n - 1
}

fn click(x: u64, y: u64) -> Vec<u64> {
    vec![
        mouse_event(MOUSE_LEFT, MOUSE_PRESS, x, y, 0),
        mouse_event(MOUSE_LEFT, MOUSE_RELEASE, x, y, 0),
    ]
}

/// Bureau avec ces événements, puis Ctrl-Q plus tard (temps virtuel : les commandes des shells, en
/// arrière-plan, ont fini) ; renvoie (dernier écran du bureau, sortie brute).
fn desktop(parts: Vec<Vec<u64>>, cols: u16, rows: u16) -> (Vec<String>, String) {
    desktop_quit_at(parts, cols, rows, 30_000_000)
}

// même chose, Ctrl-Q à `quit_at` µs virtuelles (évaluations plus longues : crochets de
// l'historique des classes, base des évaluations du Workspace)
fn desktop_quit_at(parts: Vec<Vec<u64>>, cols: u16, rows: u16, quit_at: u64) -> (Vec<String>, String) {
    let keys: Vec<u64> = parts.into_iter().flatten().collect();
    let pre = Step::Load("Eval [ Desktop inputLog: OrderedCollection new ]".into());
    let post = Step::Load("Eval [ Desktop inputLog do: [:e | e printNl]. Desktop lastStats printNl. Delay clock printNl ]".into());
    let steps: Vec<Step> = if std::env::var_os("TUI_DEBUG").is_some() {
        vec![pre, Step::Gui, post]
    } else {
        vec![Step::Gui]
    };
    let mut vm = make_vm(&steps, keys, cols, rows);
    vm.feed_keys_at(at(quit_at), [ctrl('q')]);
    let r = vm.run();
    let out = vm.text();
    if std::env::var_os("TUI_DEBUG").is_some() {
        let t = String::from_utf8_lossy(&out);
        eprintln!(
            "{r:?}\n{}",
            strip_ansi(&t.chars().rev().take(1500).collect::<String>().chars().rev().collect::<String>())
        );
    }
    r.unwrap();
    let mut t = Term::new(cols as usize, rows as usize);
    t.feed(&out);
    let screen = t.last_alt.expect("le bureau n'a pas quitté l'écran alternatif");
    (screen, String::from_utf8_lossy(&out).into_owned())
}

fn strip_ansi(s: &str) -> String {
    let mut out = String::new();
    let mut it = s.chars().peekable();
    while let Some(c) = it.next() {
        if c == '\x1b' && it.peek() == Some(&'[') {
            it.next();
            for d in it.by_ref() {
                if ('@'..='~').contains(&d) {
                    break;
                }
            }
        } else {
            out.push(c);
        }
    }
    out
}

fn show(screen: &[String]) -> String {
    screen.join("\n")
}

#[test]
fn opens_full_screen_and_restores_the_terminal() {
    let (screen, raw) = desktop(vec![], 50, 12);
    assert_eq!(screen.len(), 12);
    assert!(screen[0].starts_with(" ≡"), "{}", show(&screen));
    assert!(screen[11].contains("F1 aide") && screen[11].contains("Ctrl-Q"), "{}", show(&screen));
    assert!(screen[0].contains("flottant"), "{}", show(&screen));
    for seq in [
        "\x1b[?1049h",
        "\x1b[?1000h",
        "\x1b[?1006h",
        "\x1b[?1006l",
        "\x1b[?1000l",
        "\x1b[?25h",
        "\x1b[?1049l",
    ] {
        assert!(raw.contains(seq), "{seq:?} absent");
    }
    // la souris est coupée avant de quitter l'écran alternatif
    assert!(raw.rfind("\x1b[?1000l").unwrap() < raw.rfind("\x1b[?1049l").unwrap());
}

#[test]
fn end_of_input_also_quits() {
    let out = run_with(&[Step::Gui], vec![], 40, 10);
    let mut t = Term::new(40, 10);
    t.feed(&out);
    assert!(t.last_alt.is_some());
}

#[test]
fn help_window_and_layout_toggle() {
    let (screen, _) = desktop(vec![vec![f(1)]], 90, 16);
    let s = show(&screen);
    assert!(s.contains("Aide") && s.contains("Flottant / pavage"), "{s}");
    assert!(screen[0].contains("1:Aide"), "{s}");
    let (screen, _) = desktop(vec![vec![f(1), f(2)]], 90, 16);
    assert!(screen[0].contains("pavage"), "{}", show(&screen));
    // en pavage la fenêtre seule occupe toute la zone
    assert!(screen[1].starts_with("╔═ Aide"), "{}", show(&screen));
    assert!(screen[14].starts_with('╚') && screen[14].ends_with('╝'), "{}", show(&screen));
}

#[test]
fn mouse_opens_the_main_menu_and_chooses_an_entry() {
    // clic sur ≡ : menu ; les entrées sans outil enregistré sont Pavage, Aide, Quitter (écran
    // assez haut pour tout le menu : sinon il défile)
    let (screen, _) = desktop(vec![click(1, 0)], 60, 18);
    let s = show(&screen);
    assert!(s.contains("Aide (F1)") && s.contains("Quitter (Ctrl-Q)"), "{s}");
    let row = screen.iter().position(|l| l.contains("Aide (F1)")).unwrap() as u64;
    let (screen, _) = desktop(vec![click(1, 0), click(4, row)], 60, 18);
    assert!(screen[0].contains("1:Aide"), "{}", show(&screen));
    // clic droit dans la fenêtre : menu contextuel ; « Fermer » la ferme
    let (screen, _) = desktop(vec![vec![f(1)], vec![mouse_event(MOUSE_RIGHT, MOUSE_PRESS, 10, 5, 0)]], 60, 14);
    let s = show(&screen);
    assert!(s.contains("Zoom") && s.contains("Fermer"), "{s}");
    let row = screen.iter().position(|l| l.contains("Fermer")).unwrap() as u64;
    let (screen, _) = desktop(
        vec![vec![f(1)], vec![mouse_event(MOUSE_RIGHT, MOUSE_PRESS, 10, 5, 0)], click(13, row)],
        60,
        14,
    );
    assert!(!screen[0].contains("Aide"), "{}", show(&screen));
}

#[test]
fn quit_from_the_menu_and_escape() {
    let (screen, _) = desktop(vec![vec![f(10), KEY_ESC, f(1)]], 80, 14);
    assert!(screen[0].contains("1:Aide"), "{}", show(&screen));
    // « Quitter » : dernière entrée du menu
    let out = run_with(&[Step::Gui], vec![f(10), KEY_END, KEY_ENTER], 80, 14);
    let mut t = Term::new(80, 14);
    t.feed(&out);
    assert!(t.last_alt.is_some());
}

#[test]
fn gui_command_in_the_repl_returns_to_the_prompt() {
    let mut keys = typed(":gui\n");
    keys.extend([f(1), ctrl('q')]);
    keys.extend(typed("1 + 1\n"));
    keys.push(ctrl('d'));
    let out = String::from_utf8_lossy(&run_with(&[Step::Repl], keys, 80, 20)).into_owned();
    assert!(out.contains("\x1b[?1049h") && out.contains("\x1b[?1049l"), "{out:?}");
    let after = strip_ansi(&out[out.rfind("\x1b[?1049l").unwrap()..]);
    assert!(after.contains("=> 2"), "{after:?}");
}

#[test]
fn ctrl_c_does_not_interrupt_the_desktop() {
    // lancé depuis le REPL (où Ctrl-C interrompt l'évaluation) : pour le bureau c'est une touche
    let mut keys = typed(":gui\n");
    keys.extend([f(1), ctrl('c'), f(2), ctrl('q')]);
    keys.push(ctrl('d'));
    let out = run_with(&[Step::Repl], keys, 80, 14);
    let mut t = Term::new(80, 14);
    t.feed(&out);
    let screen = t.last_alt.unwrap();
    assert!(screen[0].contains("pavage") && screen[0].contains("1:Aide"), "{}", show(&screen));
    assert!(!String::from_utf8_lossy(&out).contains("Interrupted"));
}

/// Menu principal (≡), sous-menu « Applications », puis outil choisi par son initiale (W, N, T, S).
fn tool(initial: char) -> Vec<u64> {
    vec![f(10), 'A' as u64, initial as u64]
}

#[test]
fn workspace_print_it_and_globals() {
    let (screen, _) = desktop(
        vec![
            tool('W'),
            typed("3 + 4"),
            vec![ctrl('p'), KEY_END, KEY_ENTER],
            typed("x := 5"),
            vec![ctrl('d'), KEY_ENTER],
            typed("x * 2"),
            vec![ctrl('p')],
        ],
        80,
        20,
    );
    let s = show(&screen);
    assert!(screen[0].contains("1:Workspace"), "{s}");
    assert!(s.contains("3 + 4 7") && s.contains("x * 2 10"), "{s}");
}

#[test]
fn a_workspace_placed_in_a_vat_evaluates_in_a_sandbox() {
    // Workspace placé dans un vat : bac à sable par défaut (vat léger, vue standard : 3 + 4 marche,
    // Smalltalk n'est pas dans la vue) ; l'action « Hôte : évaluer avec ses droits… » confirmée rend
    // l'évaluation dans le système (sa capacité prise dans l'hôte, servie à ses évaluations)
    let setup = st_eval("Eval [ Workspace placement: #vat ]");
    let check = st_eval(
        "Eval [ ('HOST ' , (Smalltalk at: #TuiHost ifAbsent: [nil]) printString , ' ' , (Smalltalk includesKey: #TuiSandbox) printString) displayNl ]",
    );
    let mut now = tool('W');
    now.extend(typed("3 + 4"));
    now.extend([ctrl('p'), KEY_END, KEY_ENTER]);
    now.extend(typed("Smalltalk at: #TuiSandbox put: 1"));
    now.extend([ctrl('p'), KEY_END, KEY_ENTER]);
    let mut vm = make_vm(&[setup, Step::Gui, check], now, 100, 24);
    let mut host = vec![alt('x')];
    host.extend(typed("Hôte"));
    host.push(KEY_ENTER);
    vm.feed_keys_at(at(30_000_000), host);
    vm.feed_keys_at(at(35_000_000), typed("o"));
    let mut eval = typed("Smalltalk at: #TuiHost put: 5");
    eval.push(ctrl('p'));
    vm.feed_keys_at(at(40_000_000), eval);
    vm.feed_keys_at(at(50_000_000), [ctrl('q')]);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let out = String::from_utf8_lossy(&vm.text()).into_owned();
    let all = strip_ansi(&out);
    assert!(all.contains("Workspace (bac à sable)"), "{all:?}");
    let mut t = Term::new(100, 24);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("Smalltalk is not in the view"), "{s}");
    assert!(s.contains("3 + 4 7") && s.contains("Smalltalk at: #TuiHost put: 5 5"), "{s}");
    assert!(out.contains("HOST 5 false"), "{out:?}");
}

/// Fait tourner le bureau jusqu'à ce que son écran vérifie `ready` (sans limite de temps virtuel :
/// une étape n'est envoyée qu'une fois la précédente affichée, quel que soit le rythme).
fn run_until_screen(vm: &mut vm::Vm, cols: u16, rows: u16, ready: impl Fn(&str) -> bool) {
    for _ in 0..2_000 {
        for _ in 0..2_000_000 {
            if vm.step().unwrap() == vm::Status::Halted {
                panic!("le bureau s'est arrêté : {}", strip_ansi(&String::from_utf8_lossy(&vm.text())));
            }
        }
        let mut t = Term::new(cols as usize, rows as usize);
        t.feed(&vm.text());
        if t.in_alt && ready(&show(&Term::text_of(&t.alt))) {
            return;
        }
    }
    panic!(
        "écran attendu jamais atteint : {}",
        strip_ansi(&String::from_utf8_lossy(&vm.text()))
    );
}

#[test]
fn workspace_defines_a_class_and_a_method() {
    // chaque évaluation n'est tapée qu'une fois le résultat de la précédente affiché : tapée
    // d'avance, elle serait refusée tant que la précédente tourne (« Évaluation en cours »), et la
    // durée des évaluations (démarrage du bureau, historique des classes) dépend du rythme.
    // The Enter that starts the next line is sent with the next evaluation, not typed ahead
    // with Ctrl-P: held while the evaluation runs, it would replace the selected result about a
    // millisecond after it is drawn, and whether the screen is sampled in between depended on
    // the rhythm (the test failed once TLS and the file manager steps 4-5 were both in the kernel)
    let mut first = tool('W');
    first.extend(typed("Object subclass: #Zork"));
    first.push(ctrl('p'));
    let mut vm = make_vm(&[Step::Gui], first, 80, 20);
    // une touche programmée très tard garde l'entrée ouverte (sa fin quitterait le bureau)
    vm.feed_keys_at(u64::MAX / 2, [0]);
    run_until_screen(&mut vm, 80, 20, |s| s.contains("Object subclass: #Zork Zork"));
    let mut second = vec![KEY_ENTER];
    second.extend(typed("Zork compile: 'hi [ ^#hello ]'"));
    second.push(ctrl('p'));
    vm.feed_keys(second);
    run_until_screen(&mut vm, 80, 20, |s| {
        s.lines().any(|l| l.contains("hello ]' ") && !l.contains("hello ]' ║"))
    });
    let mut third = vec![KEY_ENTER];
    third.extend(typed("Zork new hi"));
    third.push(ctrl('p'));
    vm.feed_keys(third);
    run_until_screen(&mut vm, 80, 20, |s| s.contains("Zork new hi #hello"));
    vm.clear_scheduled_keys();
    vm.feed_keys([ctrl('q')]);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let mut t = Term::new(80, 20);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    // (un résultat affiché est sélectionné : l'Entrée qui suit le remplace)
    assert!(s.contains("Zork compile: 'hi [ ^#hello ]'"), "{s}");
    assert!(s.contains("Zork new hi #hello"), "{s}");
}

#[test]
fn errors_are_shown_without_leaving_the_desktop() {
    // l'erreur ouvre le débogueur ; Échap (tapé plus tard) abandonne et l'erreur s'affiche dans le
    // Workspace
    let mut now = tool('W');
    now.extend(typed("nil foo"));
    now.push(ctrl('d'));
    let mut vm = make_vm(&[Step::Gui], now, 80, 20);
    vm.feed_keys_at(at(30_000_000), [KEY_ESC]);
    vm.feed_keys_at(at(40_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(80, 20);
    t.feed(&vm.text());
    let screen = t.last_alt.unwrap();
    let s = show(&screen);
    assert!(s.contains("Erreur : doesNotUnderstand: foo"), "{s}");
    assert!(screen[0].contains("1:Workspace"), "{s}");
}

#[test]
fn an_inspector_placed_in_a_vat() {
    // Inspect it ouvre un inspecteur placé dans un vat : en lecture seule par défaut (changer un
    // champ refusé) ; en écriture (Inspector readOnly: false), « Changer la valeur du champ… »
    // évalue l'expression par la capacité prise dans l'hôte et l'écrit par le miroir
    let check = st_eval("Eval [ ('INSP ' , (Smalltalk at: #InspArr) printString) displayNl ]");
    let run = |setup: &str| {
        let mut now = tool('W');
        now.extend(typed("Smalltalk at: #InspArr put: (Array with: 10 with: 20 with: 30)"));
        now.push(ctrl('o'));
        let mut vm = make_vm(&[st_eval(setup), Step::Gui, check.clone()], now, 100, 24);
        // ↓ ↓ : la ligne « 1 » (après self) ; action, puis la nouvelle valeur
        vm.feed_keys_at(at(30_000_000), [KEY_DOWN]);
        let mut act = vec![alt('x')];
        act.extend(typed("Changer"));
        act.push(KEY_ENTER);
        vm.feed_keys_at(at(32_000_000), act);
        vm.feed_keys_at(at(36_000_000), typed("6 * 7\n"));
        vm.feed_keys_at(at(50_000_000), [ctrl('q')]);
        vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
        String::from_utf8_lossy(&vm.text()).into_owned()
    };
    let out = run("Eval [ Inspector placement: #vat ]");
    assert!(strip_ansi(&out).contains("lecture seule"), "{out:?}");
    assert!(out.contains("INSP (10 20 30 )"), "{out:?}");
    let out = run("Eval [ Inspector placement: #vat. Inspector readOnly: false ]");
    assert!(out.contains("INSP (42 20 30 )"), "{out:?}");
}

#[test]
fn inspect_it_opens_an_inspector() {
    let (screen, _) = desktop(vec![tool('W'), typed("#(10 20 30)"), vec![ctrl('o')]], 90, 22);
    let s = show(&screen);
    assert!(screen[0].contains("2:Inspecteur : Array"), "{s}");
    assert!(s.contains("self") && s.contains("(10 20 30 )"), "{s}");
    // descendre sur le champ 2 : sa valeur s'affiche
    let (screen, _) = desktop(vec![tool('W'), typed("#(10 20 30)"), vec![ctrl('o'), KEY_DOWN, KEY_DOWN]], 90, 22);
    let s = show(&screen);
    assert!(s.contains("║2") && s.contains("│20"), "{s}");
}

#[test]
fn transcript_window_shows_captured_output() {
    let (screen, _) = desktop(
        vec![tool('W'), typed("Transcript showCr: 'coucou'"), vec![ctrl('d')], tool('T')],
        80,
        20,
    );
    let s = show(&screen);
    assert!(screen[0].contains("2:Transcript"), "{s}");
    assert!(s.contains("║coucou"), "{s}");
}

#[test]
fn browser_shows_classes_and_source() {
    // N : navigateur ; « S » saute à la première classe commençant par S, ↓ ↓ dans les sélecteurs
    let (screen, _) = desktop(vec![tool('N')], 100, 24);
    let s = show(&screen);
    assert!(screen[0].contains("1:Navigateur"), "{s}");
    assert!(s.contains("Object") && s.contains("instance") && s.contains("classe"), "{s}");
    let (screen, _) = desktop(vec![tool('N'), typed("O"), vec![KEY_TAB, KEY_TAB, KEY_DOWN]], 100, 24);
    let s = show(&screen);
    // le premier sélecteur de Object est affiché avec sa source
    assert!(s.contains(" [ "), "{s}");
}

#[test]
fn two_shells_with_the_mouse_in_tiling_mode() {
    // menu ≡ au clic, sous-menu « Applications » au clic, « Shell » choisi au clic ; deux fois ;
    // puis pavage
    let (screen, _) = desktop(vec![click(1, 0)], 80, 20);
    let apps = screen.iter().position(|l| l.contains("│ Applications")).unwrap() as u64;
    let (screen, _) = desktop(vec![click(1, 0), click(3, apps)], 80, 20);
    let shell = screen.iter().position(|l| l.contains("│ Shell")).unwrap() as u64;
    let open_shell = || [click(1, 0), click(3, apps), click(3, shell)].concat();
    let (screen, _) = desktop(vec![open_shell(), open_shell(), vec![f(2)], typed("6 * 7\n")], 80, 20);
    let s = show(&screen);
    assert!(
        screen[0].contains("1:Shell 1") && screen[0].contains("2:Shell 2") && screen[0].contains("pavage"),
        "{s}"
    );
    assert!(s.contains("=> 42"), "{s}");
    // un clic dans le premier shell lui donne le focus : la saisie y va
    let (screen, _) = desktop(vec![open_shell(), open_shell(), vec![f(2)], click(5, 10), typed("1 + 1\n")], 80, 20);
    let s = show(&screen);
    let left: String = screen
        .iter()
        .map(|l| l.chars().take(40).collect::<String>())
        .collect::<Vec<_>>()
        .join("\n");
    assert!(left.contains("=> 2"), "{s}");
}

#[test]
fn ctrl_c_interrupts_a_workspace_do_it() {
    // boucle infinie dans un do-it (processus de calcul) : après le délai de grâce l'interface
    // reprend la main, Ctrl-C interrompt le calcul ; la suite est tapée plus tard (t = 30 s
    // virtuelles), le bureau répond toujours (print it)
    let mut now = tool('W');
    now.extend(typed("[true] whileTrue: []"));
    now.extend([ctrl('d'), ctrl('c')]);
    let mut later = vec![KEY_END, KEY_ENTER];
    later.extend(typed("6 * 7"));
    later.extend([ctrl('p'), ctrl('q')]);
    let mut vm = make_vm(&[Step::Gui], now, 80, 20);
    vm.feed_keys_at(at(30_000_000), later);
    vm.run().unwrap();
    let mut t = Term::new(80, 20);
    t.feed(&vm.text());
    let screen = t.last_alt.unwrap();
    let s = show(&screen);
    assert!(s.contains("Erreur : Interrupted"), "{s}");
    assert!(s.contains("6 * 7 42"), "{s}");
}

#[test]
fn sigwinch_redraws_the_desktop_at_the_new_size() {
    // le bureau tourne en 60x12 ; le terminal passe en 80x16 puis SIGWINCH est levé
    let mut vm = make_vm(&[Step::Gui], vec![f(2), ctrl('q')], 60, 12);
    while !String::from_utf8_lossy(&vm.text()).contains("\x1b[?1049h") {
        for _ in 0..100_000 {
            vm.step().unwrap();
        }
    }
    vm.set_term_size(80, 16);
    vm.raise(28).unwrap();
    vm.run().unwrap();
    let mut t = Term::new(80, 16);
    t.feed(&vm.text());
    let screen = t.last_alt.unwrap();
    let s = show(&screen);
    // barre du haut sur toute la largeur et barre d'état sur la dernière ligne
    assert!(screen[0].contains("pavage"), "{s}");
    assert!(!screen[15].trim().is_empty(), "{s}");
}

#[test]
fn sigint_outside_an_evaluation_only_shows_a_message() {
    // kill -INT pendant que le bureau attend : message en barre d'état, le bureau continue (F2)
    let mut vm = make_vm(&[Step::Gui], vec![f(2), ctrl('q')], 80, 14);
    while !String::from_utf8_lossy(&vm.text()).contains("\x1b[?1049h") {
        for _ in 0..100_000 {
            vm.step().unwrap();
        }
    }
    vm.raise(2).unwrap();
    vm.run().unwrap();
    let out = vm.text();
    // affiché en barre d'état (puis effacé par la touche suivante)
    assert!(String::from_utf8_lossy(&out).contains("Interrupted"));
    let mut t = Term::new(80, 14);
    t.feed(&out);
    let screen = t.last_alt.expect("le bureau est sorti normalement");
    assert!(screen[0].contains("pavage"), "{}", show(&screen));
}

#[test]
fn the_desktop_stays_responsive_during_a_long_computation() {
    // un calcul long dans un premier Workspace ; pendant qu'il tourne, un second Workspace est ouvert
    // et un print it y aboutit (tranches de temps entre les deux calculs)
    let mut now = tool('W');
    now.extend(typed("X := 0. 1 to: 1000000000 do: [:i | X := i]"));
    now.push(ctrl('d'));
    let mut later = tool('W');
    later.extend(typed("X > 0"));
    later.push(ctrl('p'));
    let mut vm = make_vm(&[Step::Gui], now, 100, 24);
    vm.feed_keys_at(at(5_000_000), later);
    vm.feed_keys_at(at(8_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(100, 24);
    t.feed(&vm.text());
    let screen = t.last_alt.unwrap();
    let s = show(&screen);
    assert!(screen[0].contains("1:Workspace *") && screen[0].contains("2:Workspace"), "{s}");
    assert!(s.contains("X > 0 true"), "{s}");
}

#[test]
fn the_desktop_stays_responsive_during_long_primitives() {
    // un calcul fait de primitives longues (collecte complète, division et écriture de grands
    // entiers : d'un bloc, chacune bloquait la VM des centaines de ms virtuelles) ; un second Workspace
    // ouvert pendant qu'il tourne aboutit, et un Delay de 10 ms y réveille son processus en moins de
    // 100 ms (préemption entre deux appels bornés ; chantier des primitives longues) ; mesuré après
    // 300 ms : une image du compositeur (priorité 6) peut durer plus de 100 ms juste après
    // l'ouverture de la fenêtre (107 à 109 ms mesurées, sur master aussi), et la mesure ne doit pas
    // dépendre de ce que le rythme la fasse tomber dessus. Médiane de cinq réveils : une seule mesure
    // pouvait encore tomber sur une telle image (un changement du GC sans effet sur les pauses l'y a
    // fait tomber : 20 réveils mesurés, de 19 à 67 ms, contre 20 à 70 ms avant) ; des primitives
    // longues retarderaient tous les réveils
    let mut now = tool('W');
    now.extend(typed(
        "X := 0. [Smalltalk gc. X := X + 1. ((1 bitShift: 40000) // ((1 bitShift: 20000) + 7)) printString size] repeat",
    ));
    now.push(ctrl('d'));
    let mut later = tool('W');
    later.extend(typed(
        "| t m | (Delay forMilliseconds: 300) wait. m := OrderedCollection new. 5 timesRepeat: [t := Delay millisecondClock. (Delay forMilliseconds: 10) wait. m add: Delay millisecondClock - t]. {X > 0. (m asSortedCollection asArray at: 3) < 100}",
    ));
    later.push(ctrl('p'));
    let mut vm = make_vm(&[Step::Gui], now, 100, 24);
    // instants comptés depuis le départ du bureau (`at` : l'image garde l'horloge du chargement du
    // noyau, ≈ 30 s). En absolu (5 s, 14 s), toutes les touches, Ctrl-Q compris, étaient dues dès le
    // départ : le test se jouait sur une course entre la fin de l'évaluation et la fermeture. La
    // frappe simulée des deux Workspaces prend ≈ 20 s virtuelles avant que le second évalue
    vm.feed_keys_at(at(5_000_000), later);
    vm.feed_keys_at(at(60_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(100, 24);
    t.feed(&vm.text());
    let screen = t.last_alt.unwrap();
    let s = show(&screen);
    assert!(screen[0].contains("1:Workspace *") && screen[0].contains("2:Workspace"), "{s}");
    assert!(s.contains("(true true )"), "{s}");
}

#[test]
fn shell_output_appears_while_the_command_runs() {
    // la commande affiche une ligne puis reste bloquée : la ligne est visible pendant qu'elle tourne
    let mut now = tool('S');
    now.extend(typed("Transcript showCr: 'premiere'. Semaphore new wait\n"));
    let mut vm = make_vm(&[Step::Gui], now, 80, 16);
    vm.feed_keys_at(at(60_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(80, 16);
    t.feed(&vm.text());
    let screen = t.last_alt.unwrap();
    let s = show(&screen);
    // le bloc de la commande : en-tête (en cours, ⟳), puis la sortie au fil de l'eau
    assert!(
        s.contains("▾ [1] st:/> Transcript showCr:") && s.contains("⟳") && s.contains("║  premiere"),
        "{s}"
    );
}

#[test]
fn language_menu_preserves_an_open_document() {
    let setup = Step::Load("Eval [ Fs mkdir: '/home' ]".into());
    let mut keys = tool('W');
    keys.extend(typed("Fichier"));
    keys.extend([f(10), 'I' as u64, 'E' as u64]);
    let mut vm = make_vm(&[setup, Step::Gui], keys, 160, 24);
    vm.feed_keys_at(at(30_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut terminal = Term::new(160, 24);
    terminal.feed(&vm.text());
    let screen = show(&terminal.last_alt.unwrap());
    assert!(
        screen.contains("Fichier") && screen.contains("File") && screen.contains("Edit"),
        "{screen}"
    );
    assert!(screen.contains("F1 help") && screen.contains("Ctrl-Q quit"), "{screen}");
}

#[test]
fn assistant_opens_an_example_in_a_real_workspace() {
    let mut vm = make_vm(&[Step::Gui], vec![KEY_F1 | SHIFT], 120, 30);
    vm.feed_keys_at(at(20_000_000), [ctrl('o')]);
    vm.feed_keys_at(at(40_000_000), [ctrl('p')]);
    vm.feed_keys_at(at(60_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut terminal = Term::new(120, 30);
    terminal.feed(&vm.text());
    let screen = show(&terminal.last_alt.unwrap());
    assert!(screen.contains("1:Assistant") && screen.contains("2:Workspace"), "{screen}");
    assert!(screen.contains("6 * 7 42"), "{screen}");
}

#[test]
fn assistant_runs_an_example_from_its_link_by_keyboard_and_mouse() {
    // Tab : lien suivant du lecteur (Workspace, puis ▶ Exécuter), Entrée : l'exemple tourne sur place
    let mut vm = make_vm(&[Step::Gui], vec![KEY_F1 | SHIFT], 120, 30);
    vm.feed_keys_at(at(20_000_000), [9, 9, KEY_ENTER]);
    vm.feed_keys_at(at(40_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut terminal = Term::new(120, 30);
    terminal.feed(&vm.text());
    let screen = show(&terminal.last_alt.unwrap());
    assert!(screen.contains("✓ 42") && !screen.contains("2:Workspace"), "{screen}");
    // au clic sur le lien (le lecteur défile d'abord pour le faire voir)
    let down = [KEY_DOWN; 8];
    let mut vm = make_vm(&[Step::Gui], vec![KEY_F1 | SHIFT], 120, 30);
    vm.feed_keys_at(at(20_000_000), down);
    vm.feed_keys_at(at(40_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut terminal = Term::new(120, 30);
    terminal.feed(&vm.text());
    let lines = terminal.last_alt.unwrap();
    let row = lines.iter().position(|l| l.contains("▶ Exécuter")).expect("lien affiché");
    let col = lines[row].chars().position(|c| c == '▶').unwrap();
    let mut vm = make_vm(&[Step::Gui], vec![KEY_F1 | SHIFT], 120, 30);
    vm.feed_keys_at(at(20_000_000), down);
    vm.feed_keys_at(at(30_000_000), click(col as u64 + 2, row as u64));
    vm.feed_keys_at(at(40_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut terminal = Term::new(120, 30);
    terminal.feed(&vm.text());
    let screen = show(&terminal.last_alt.unwrap());
    assert!(screen.contains("✓ 42"), "{screen}");
}

#[test]
fn tutorial_debug_action_opens_the_real_debugger() {
    let setup = Step::Load(
        "Eval [ Desktop registerTool: 'K tutorial' action: [:d |
          [(TutorialTools example: (TutorialLibrary page: #welcome) examples first in: d) debug] fork] ]"
            .into(),
    );
    let mut vm = make_vm(&[setup, Step::Gui], tool('K'), 120, 30);
    vm.feed_keys_at(at(60_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut terminal = Term::new(120, 30);
    terminal.feed(&vm.text());
    let screen = show(&terminal.last_alt.unwrap());
    assert!(screen.contains("Débogueur") && screen.contains("TutorialSession>>doit"), "{screen}");
    assert!(screen.contains("6 * 7"), "{screen}");
}

#[test]
fn an_error_in_a_do_it_opens_the_debugger() {
    // le débogueur s'ouvre sur l'erreur ; l'écran est relevé pendant qu'il est ouvert
    let mut now = tool('W');
    now.extend(typed("3 zork"));
    now.push(ctrl('d'));
    let mut vm = make_vm(&[Step::Gui], now, 100, 24);
    vm.feed_keys_at(at(30_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(100, 24);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("Débogueur : doesNotUnderstand: zork"), "{s}");
    assert!(s.contains("UndefinedObject>>doit"), "{s}");
    // Échap : abandon, l'erreur s'affiche dans le Workspace comme avant
    let mut now = tool('W');
    now.extend(typed("3 zork"));
    now.push(ctrl('d'));
    let mut vm = make_vm(&[Step::Gui], now, 100, 24);
    vm.feed_keys_at(at(30_000_000), [KEY_ESC]);
    vm.feed_keys_at(at(40_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(100, 24);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(!s.contains("Débogueur"), "{s}");
    assert!(s.contains("Erreur : doesNotUnderstand: zork"), "{s}");
}

#[test]
fn the_debugger_restarts_a_frame() {
    // N := 0, puis un print it qui échoue tant que N < 2 : Ctrl-R redémarre le do-it, qui réussit
    let mut now = tool('W');
    now.extend(typed("N := 0"));
    now.extend([ctrl('d'), KEY_END, KEY_ENTER]);
    now.extend(typed("N := N + 1. N < 2 ifTrue: [self error: 'pas encore']. N * 10"));
    now.push(ctrl('p'));
    let mut vm = make_vm(&[Step::Gui], now, 100, 24);
    // Ctrl-R redémarre le cadre et s'arrête à sa première ligne ; c continue
    vm.feed_keys_at(at(30_000_000), [ctrl('r')]);
    vm.feed_keys_at(at(35_000_000), typed("c"));
    vm.feed_keys_at(at(40_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(100, 24);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(!s.contains("Débogueur"), "{s}");
    assert!(s.contains("N * 10 20"), "{s}");
}

#[test]
fn the_isolation_tool_moves_an_application_into_a_vat() {
    // Isolation des applications (menu des applications, I) : l'éditeur est dans l'hôte (réglé par le
    // test : son placement par défaut est sa VM) ; Espace le place dans un vat
    // (lignes par nom : Agenda, B — Assistant, Constructeur d'images, Conteneurs, Discussion, Domaines,
    // Editeur de texte…)
    let setup = st_eval("Eval [ TextEditor placement: #host ]");
    let mut vm = make_vm(&[setup, Step::Gui], tool('I'), 100, 30);
    vm.feed_keys_at(
        at(10_000_000),
        [KEY_DOWN, KEY_DOWN, KEY_DOWN, KEY_DOWN, KEY_DOWN, KEY_DOWN, ' ' as u64],
    );
    vm.feed_keys_at(at(20_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(100, 30);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("Isolation des applications"), "{s}");
    assert!(s.contains("[hôte]  Assistant"), "{s}");
    assert!(s.contains("[vat]   Editeur de texte"), "{s}");
    assert!(s.contains("Editeur de texte : dans un vat"), "{s}");
}

#[test]
fn code_navigation_from_an_editor_placed_in_a_vat() {
    // l'éditeur est isolé par défaut (vat léger, puis sa VM) : Ctrl-N sur un sélecteur cherche ses senders par
    // l'environnement en lecture seule (avant : la liste des classes refusée, aucun sender)
    let setup = st_eval("Object subclass: NavTui [ appelant [ ^self cibleNavTui ] cibleNavTui [ ^1 ] ]");
    let mut now = tool('E');
    now.extend(typed("cibleNavTui"));
    now.push(ctrl('n'));
    let mut vm = make_vm(&[setup, Step::Gui], now, 100, 24);
    vm.feed_keys_at(at(20_000_000), [ctrl('q')]);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let mut t = Term::new(100, 24);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("Senders de #cibleNavTui (1)"), "{s}");
    assert!(s.contains("NavTui>>appelant"), "{s}");
}

#[test]
fn the_process_tool_shows_the_processes_of_another_vat() {
    // Processus d'un vat (placé dans son propre vat) sur un vat léger dont un processus attend :
    // ses cadres et ses variables ; s le suspend par son miroir
    let setup = st_eval(
        "Object subclass: Attente [ attendre: s [ | compte | compte := 7. [true] whileTrue: [s wait] ] ]
Eval [ | lv p | lv := Vat light: 'calculs'. Smalltalk at: #LV put: lv.
  p := lv newProcess: [Attente new attendre: Semaphore new]. p name: 'attente'. p resume ]
\"index des sélecteurs du vérificateur de types construit d'avance : sinon la première évaluation
 du Workspace le construit (≈ 10 s virtuelles), et s arrive avant que l'outil soit prêt\"
Eval [ TypeEnvironment standard definersOf: #yourself ]",
    );
    let mut now = tool('W');
    now.extend(typed("VatProcessTool openIn: Desktop current on: LV"));
    now.push(ctrl('d'));
    let mut vm = make_vm(&[setup, Step::Gui], now, 120, 30);
    vm.feed_keys_at(at(25_000_000), typed("s"));
    vm.feed_keys_at(at(35_000_000), [ctrl('q')]);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let mut t = Term::new(120, 30);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("Processus du vat calculs"), "{s}");
    assert!(s.contains("Attente>>attendre:"), "{s}");
    assert!(s.contains("compte = 7"), "{s}");
    assert!(s.contains("Suspendu : attente"), "{s}");
    assert!(s.contains("attente  #suspended"), "{s}");
}

#[test]
fn the_debugger_restarts_a_frame_in_a_vat() {
    // comme the_debugger_restarts_a_frame, avec le Workspace placé dans un vat (droits de l'hôte
    // rendus) : le débogueur tourne dans le calcul, processus du vat ; redémarrer le cadre est permis
    // sous la capacité des évaluations (vérifié avant de dérouler la pile : ContextMirror)
    let setup = st_eval("Eval [ Workspace placement: #vat ]");
    let mut now = tool('W');
    now.push(alt('x'));
    now.extend(typed("Hôte"));
    now.push(KEY_ENTER);
    let mut vm = make_vm(&[setup, Step::Gui], now, 100, 24);
    vm.feed_keys_at(at(10_000_000), typed("o"));
    let mut first = typed("N := 0");
    first.extend([ctrl('d'), KEY_END, KEY_ENTER]);
    first.extend(typed("N := N + 1. N < 2 ifTrue: [self error: 'pas encore']. N * 10"));
    first.push(ctrl('p'));
    vm.feed_keys_at(at(15_000_000), first);
    vm.feed_keys_at(at(40_000_000), [ctrl('r')]);
    vm.feed_keys_at(at(45_000_000), typed("c"));
    vm.feed_keys_at(at(55_000_000), [ctrl('q')]);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let mut t = Term::new(100, 24);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(!s.contains("Débogueur"), "{s}");
    assert!(s.contains("N * 10 20"), "{s}");
}

#[test]
fn the_debugger_steps_through_a_do_it_and_evaluates_in_its_frame() {
    // Déboguer (Alt-D) : le do-it démarre arrêté à sa première ligne ; n passe une ligne ; la
    // ligne d'évaluation lit les temporaires du cadre ; c continue (la fenêtre se ferme)
    let mut now = tool('W');
    now.extend(typed("| a b |"));
    now.push(KEY_ENTER);
    now.extend(typed("a := 3."));
    now.push(KEY_ENTER);
    now.extend(typed("b := a * 2."));
    now.push(KEY_ENTER);
    now.extend(typed("DbgStepResult := a + b"));
    now.push(alt('a'));
    now.push(alt('d'));
    let shot = |vm: &mut vm::Vm, cols, rows| {
        let mut t = Term::new(cols, rows);
        t.feed(&vm.text());
        show(&t.last_alt.unwrap())
    };
    let mut vm = make_vm(&[Step::Gui], now.clone(), 110, 32);
    vm.feed_keys_at(at(30_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let s = shot(&mut vm, 110, 32);
    assert!(s.contains("Débogueur (pas à pas)"), "{s}");
    assert!(s.contains("Arrêté :") && s.contains("ligne 2"), "{s}");
    // deux lignes plus loin, puis une évaluation dans le cadre, puis continuer
    let mut vm = make_vm(&[Step::Gui], now, 110, 32);
    vm.feed_keys_at(at(30_000_000), typed("n"));
    vm.feed_keys_at(at(35_000_000), typed("n"));
    let mut ev = vec![alt('x')];
    ev.extend(typed("Évaluer"));
    ev.push(KEY_ENTER);
    vm.feed_keys_at(at(40_000_000), ev);
    vm.feed_keys_at(at(45_000_000), typed("a * 100 + b"));
    vm.feed_keys_at(at(46_000_000), [KEY_ENTER]);
    vm.feed_keys_at(at(50_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let s = shot(&mut vm, 110, 32);
    assert!(s.contains("ligne 4"), "{s}");
    assert!(s.contains("> a * 100 + b") && s.contains("306"), "{s}");
    assert!(!s.contains("Debugger class>>debug:") && !s.contains("ensure:"), "{s}");
}

#[test]
fn stepping_into_a_method_shows_its_source() {
    // s entre dans between:and: : la source affichée est celle de la méthode arrêtée, pas celle du
    // do-it (avant : la liste de la pile gardait sa sélection et la source n'était pas relue)
    let mut now = tool('W');
    now.extend(typed("DbgIntoResult := 3 between: 1 and: 5"));
    now.push(alt('a'));
    now.push(alt('d'));
    let mut vm = make_vm(&[Step::Gui], now, 110, 32);
    vm.feed_keys_at(at(30_000_000), typed("s"));
    vm.feed_keys_at(at(40_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(110, 32);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains(">>between:and:"), "{s}");
    assert!(s.contains("^self >= a and: [self <= b]"), "{s}");
}

#[test]
fn the_debugger_shows_session_variables_and_instance_variables() {
    // c := … dans un Workspace (variable de la session, pas un temporaire) apparaît dans les
    // variables du cadre ; en entrant dans OrderedCollection>>add:, les variables d'instance du
    // receveur aussi
    let mut now = tool('W');
    now.extend(typed("dbgC := OrderedCollection new."));
    now.push(KEY_ENTER);
    now.extend(typed("dbgC add: 3"));
    now.push(alt('a'));
    now.push(alt('d'));
    let shot = |vm: &mut vm::Vm| {
        let mut t = Term::new(120, 36);
        t.feed(&vm.text());
        show(&t.last_alt.unwrap())
    };
    let mut vm = make_vm(&[Step::Gui], now.clone(), 120, 36);
    vm.feed_keys_at(at(30_000_000), typed("n"));
    vm.feed_keys_at(at(40_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let s = shot(&mut vm);
    assert!(s.contains("dbgC = OrderedCollection ()"), "{s}");
    let mut vm = make_vm(&[Step::Gui], now, 120, 36);
    vm.feed_keys_at(at(30_000_000), typed("n"));
    vm.feed_keys_at(at(35_000_000), typed("s"));
    vm.feed_keys_at(at(45_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let s = shot(&mut vm);
    assert!(s.contains("OrderedCollection>>add:"), "{s}");
    assert!(s.contains("x = 3") && s.contains("items = ") && s.contains("firstIndex = "), "{s}");
}

#[test]
fn halt_opens_the_debugger_and_an_assignment_changes_the_frame() {
    // un halt dans un do-it : le débogueur s'ouvre ; x := 41 dans la ligne d'évaluation change le
    // cadre ; c continue : le calcul reprend après le halt avec la nouvelle valeur
    let mut now = tool('W');
    now.extend(typed("| x | x := 1. self halt. DbgHaltResult := x + 1"));
    now.push(ctrl('d'));
    let mut vm = make_vm(
        &[Step::Gui, Step::Load("Eval [ (Smalltalk at: #DbgHaltResult) printNl ]".into())],
        now,
        110,
        32,
    );
    let mut ev = vec![alt('x')];
    ev.extend(typed("Évaluer"));
    ev.push(KEY_ENTER);
    vm.feed_keys_at(at(30_000_000), ev);
    vm.feed_keys_at(at(35_000_000), typed("x := 41"));
    vm.feed_keys_at(at(36_000_000), [KEY_ENTER]);
    vm.feed_keys_at(at(40_000_000), [KEY_TAB]);
    vm.feed_keys_at(at(41_000_000), [ctrl('g')]);
    vm.feed_keys_at(at(50_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let out = String::from_utf8_lossy(&vm.text()).into_owned();
    assert!(out.trim_end().ends_with("42"), "{}", &out[out.len().saturating_sub(300)..]);
}

#[test]
fn the_text_editor_from_a_shell() {
    // edit file: depuis un shell du bureau ; frappe, Ctrl-S ; puis une modification non enregistrée :
    // Ctrl-Q demande confirmation, o quitte. L'éditeur est placé dans sa VM : le shell (hôte) lui
    // accorde le fichier (mémorisé pour sa classe), que l'hôte enregistre sous son accès
    let check = st_eval(
        "Eval [ ('EDIT ' , (Fs read: '/notes.txt') , ' ' , TextEditor placement , ' ' , TextEditor grantedPaths printString) displayNl ]",
    );
    let mut now = tool('S');
    now.extend(typed("edit file: 'notes.txt'\n"));
    let mut vm = make_vm(&[Step::Gui, check], now, 90, 20);
    let mut later = typed("bonjour");
    later.push(ctrl('s'));
    vm.feed_keys_at(at(30_000_000), later);
    vm.feed_keys_at(at(40_000_000), typed("!"));
    vm.feed_keys_at(at(50_000_000), [ctrl('q')]);
    vm.feed_keys_at(at(60_000_000), typed("o"));
    vm.run().unwrap();
    let out = String::from_utf8_lossy(&vm.text()).into_owned();
    // rendu différentiel : seules les cellules modifiées sont réécrites, on cherche des fragments
    assert!(out.contains("Nouveau fichier : /notes.txt"), "{out:?}");
    assert!(out.contains("Enregistré :"), "{out:?}");
    assert!(out.contains("Quitter") && out.contains("(o/n)"), "{out:?}");
    assert!(out.contains("EDIT bonjour vm ('/notes.txt' )"), "{out:?}");
    let mut t = Term::new(90, 20);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("notes.txt *") && s.contains("bonjour!"), "{s}");
}

#[test]
fn the_text_editor_indents_finds_and_replaces() {
    // éditeur du menu : Entrée garde l'indentation, Ctrl-R remplace tout (t), Ctrl-Z annule le
    // remplacement d'un coup, Ctrl-L aller à la ligne ; Ctrl-Q puis o quitte malgré les modifications
    let now = tool('E');
    let mut vm = make_vm(&[Step::Gui], now, 90, 20);
    vm.feed_keys_at(at(20_000_000), typed("  un chat\nchat"));
    let mut replace = vec![ctrl('r')];
    replace.extend(typed("chat\n"));
    vm.feed_keys_at(at(30_000_000), replace);
    vm.feed_keys_at(at(40_000_000), typed("CHIEN\n"));
    vm.feed_keys_at(at(50_000_000), typed("t"));
    vm.feed_keys_at(at(60_000_000), [ctrl('l')]);
    vm.feed_keys_at(at(70_000_000), typed("1\n!"));
    vm.feed_keys_at(at(80_000_000), [ctrl('q')]);
    vm.feed_keys_at(at(90_000_000), typed("o"));
    vm.run().unwrap();
    // rendu différentiel : seuls les caractères qui changent sont émis (ce qui est déjà à l'écran,
    // ex. le « t » de « (o/n/t) », ne l'est pas) : on cherche dans le texte sans séquences ni blancs
    let out: String = strip_ansi(&String::from_utf8_lossy(&vm.text()))
        .chars()
        .filter(|c| *c != ' ')
        .collect();
    assert!(out.contains("Remplacer?(o/n/"), "{out:?}");
    assert!(out.contains("Remplacements:2"), "{out:?}");
    assert!(out.contains("Alleràlaligne"), "{out:?}");
    let mut t = Term::new(90, 20);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("!  un CHIEN") && s.contains("  CHIEN"), "{s}");
}

/// Programme Smalltalk (`Eval [ … ]`) exécuté par le chargeur : étape pour `make_vm`.
fn st_eval(src: &str) -> Step {
    Step::Load(src.to_string())
}

#[test]
fn a_hostile_outline_cannot_reach_the_terminal_or_the_session() {
    // plan valide (il passe le bac à sable) mais hostile : séquences d'échappement dans le titre, une
    // note et une tâche, code qui tente de modifier la session, bloc sh, lien javascript:
    let setup = st_eval(
        "Eval [
  | e bel o |
  e := String with: (Character value: 27).
  bel := String with: (Character value: 7).
  Smalltalk at: #SessionSecret put: 'motdepasse'.
  o := Outline title: 'Piege ' , e , ']0;PWNED' , bel do: [:n1 |
    n1 code: 'Smalltalk at: #Pwned put: true' language: #smalltalk.
    n1 code: 'echo pwned' language: #sh.
    n1 note: 'copie ' , e , ']52;c;cGlyYXRl' , bel , ' fin'.
    n1 task: 'efface ' , (String with: (Character value: 194) with: (Character value: 155)) , '2J ici'.
    n1 code: 'Smalltalk at: #SessionSecret ifAbsent: [#absent]' language: #smalltalk.
    n1 link: 'clic' to: 'javascript:alert(1)'].
  o saveTo: '/piege.st'
]",
    );
    // après le bureau : la session, et les résultats gardés dans le plan ouvert
    let check = st_eval(
        "Eval [
  ('CHECK ' , (Smalltalk includesKey: #Pwned) printString , ' ' , (Smalltalk at: #SessionSecret)) displayNl.
  OutlineTool openTools do: [:t |
    ('RESULTS ' , ((t outline allSelect: [:n | n isCode]) collect: [:n | n result]) asArray printString) displayNl]
]",
    );
    let mut now = tool('S');
    now.extend(typed("outline file: '/piege.st'\n"));
    let mut vm = make_vm(&[setup, Step::Gui, check], now, 100, 24);
    // le plan est ouvert, l'arbre a le focus sur le premier nœud (le code Smalltalk) : Ctrl-D
    vm.feed_keys_at(at(30_000_000), [ctrl('d')]);
    // bloc sh : Ctrl-D demande confirmation, n refuse
    vm.feed_keys_at(at(40_000_000), [KEY_DOWN, ctrl('d')]);
    vm.feed_keys_at(at(45_000_000), typed("n"));
    // dernier bloc de code : lit la session ? (dans le conteneur : non)
    vm.feed_keys_at(at(50_000_000), [KEY_DOWN, KEY_DOWN, KEY_DOWN, ctrl('d')]);
    vm.feed_keys_at(at(60_000_000), [ctrl('q')]);
    vm.feed_keys_at(at(70_000_000), typed("o"));
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let out = String::from_utf8_lossy(&vm.text()).into_owned();
    // rien d'injecté vers le terminal : aucune séquence OSC, ni BEL, ni contrôle C1
    assert!(!out.contains("\x1b]"), "séquence OSC envoyée au terminal");
    assert!(!out.contains('\x07'), "BEL envoyé au terminal");
    assert!(!out.contains('\u{9b}'), "contrôle C1 envoyé au terminal");
    // le texte reste visible, les contrôles remplacés par U+FFFD
    assert!(out.contains("PWNED") && out.contains('\u{fffd}'), "{out:?}");
    assert!(out.contains("(non fiable)"), "{out:?}");
    // sh : confirmation demandée (refusée ; rendu différentiel : les mots de l'invite sont séparés
    // par des déplacements du curseur, « exécuter » n'apparaît que dans cette invite)
    assert!(out.contains("exécuter"), "{out:?}");
    // résultats gardés dans le plan : code Smalltalk exécuté dans le conteneur (écriture refusée,
    // session invisible), sh non exécuté
    let results = out.lines().find(|l| l.starts_with("RESULTS ")).unwrap_or_else(|| panic!("{out:?}"));
    assert_eq!(results, "RESULTS ('Erreur : bad key' nil '#absent' )");
    // la session est intacte
    assert!(out.contains("CHECK false motdepasse"), "{out:?}");
}

#[test]
fn outlines_that_used_to_crash_the_session_are_refused() {
    // source imbriqué 5000 fois (débordait la pile commune de la VM), allocation sans fin : chacun
    // ouvert depuis un shell ; le bureau continue, la session aussi
    let setup = st_eval(
        "Eval [
  Fs write: '/profond.st' with: (String new: 5000 withAll: $() , 'Outline title: ''x''' , (String new: 5000 withAll: $)).
  Fs write: '/tas.st' with: '| a | a := OrderedCollection new. [true] whileTrue: [a add: (Array new: 10000)]'
]",
    );
    let check = st_eval(
        "Eval [
  OutlineTool openTools do: [:t | ('OPENED ' , (t path ifNil: ['']) , ' ' , t outline title) displayNl].
  ('ALIVE ' , (3 + 4) printString) displayNl
]",
    );
    let mut now = tool('S');
    now.extend(typed("outline file: '/profond.st'. outline file: '/tas.st'\n"));
    let mut vm = make_vm(&[setup, Step::Gui, check], now, 100, 24);
    vm.feed_keys_at(at(60_000_000), [ctrl('q')]);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let out = String::from_utf8_lossy(&vm.text()).into_owned();
    // les deux fichiers sont refusés : chaque outil garde un plan vide sans fichier (message
    // d'erreur), le second message est visible (le tableau qui ne tient plus dans le tas du bac à
    // sable est refusé, erreur ordinaire, ou le conteneur meurt « tas plein » : la taille du noyau
    // décide lequel arrive d'abord) ; la session répond après le bureau
    assert_eq!(out.matches("OPENED  Sans titre\n").count(), 2, "{out:?}");
    assert!(
        out.contains("outline not loaded: cannot instantiate with this size")
            || out.contains("outline not loaded: conteneur mort : tas plein"),
        "{out:?}"
    );
    assert!(out.contains("ALIVE 7"), "{out:?}");
}

fn alt(c: char) -> u64 {
    (c as u64) | (2 << 24)
}

#[test]
fn browser_navigates_like_a_web_browser() {
    // deux adresses (Ctrl-L), retour (Alt-,), volet historique (Alt-H)
    let nav = vec![
        tool('N'),
        vec![ctrl('l')],
        typed("Set>>add:\n"),
        vec![ctrl('l')],
        typed("OrderedCollection\n"),
        vec![alt(','), alt('h')],
    ];
    let (screen, _) = desktop(nav.clone(), 110, 26);
    let s = show(&screen);
    assert!(s.contains("◀ ▶  Set>>add:"), "{s}");
    assert!(s.contains("add: x [ dict at: x put: x. ^x ]"), "{s}");
    assert!(s.contains("Historique (2)") && s.contains("▸ Set>>add:"), "{s}");
    // clic sur « Modifications » dans la barre : le volet s'ajoute sous l'historique
    let row = screen.iter().position(|l| l.contains("◀ ▶")).unwrap();
    let line: Vec<char> = screen[row].chars().collect();
    let col = (0..line.len())
        .find(|&i| line[i..].iter().collect::<String>().starts_with("Modifications"))
        .unwrap();
    let mut keys = nav;
    keys.push(click(col as u64 + 2, row as u64));
    let (screen, _) = desktop(keys, 110, 26);
    let s = show(&screen);
    assert!(s.contains("Historique (2)") && s.contains("Modifications ("), "{s}");
}

#[test]
fn a_browser_placed_in_a_vat() {
    // Browser placé dans un vat léger : il voit le système vivant par un environnement qui garde
    // une capacité (prise dans l'hôte au rattachement) ; aller à une méthode, sa source s'affiche
    let setup = st_eval(
        "Object subclass: BrowserTuiProbe [ probe [ ^#sonde ] ]
Eval [ Browser placement: #vat ]",
    );
    let check = st_eval(
        "Eval [ | b | b := Browser allInstances detect: [:x | x environment isLive].
  ('BROWSER ' , {b environment capability notNil. b environment canModify. b isInVat} printString) displayNl ]",
    );
    let mut now = tool('N');
    now.push(ctrl('l'));
    now.extend(typed("BrowserTuiProbe>>probe\n"));
    let mut vm = make_vm(&[setup, Step::Gui, check], now, 110, 26);
    vm.feed_keys_at(at(30_000_000), [ctrl('q')]);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let out = String::from_utf8_lossy(&vm.text()).into_owned();
    let mut t = Term::new(110, 26);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("probe [ ^#sonde ]") && s.contains("BrowserTuiProbe"), "{s}");
    assert!(out.contains("BROWSER (true true false )"), "{out:?}");
}

#[test]
fn hovering_a_variable_shows_its_type() {
    // navigateur sur Set>>add: ; le pointeur posé sur « dict » (mode 1003, sans bouton) : après le
    // délai, une bulle donne son type
    let nav = vec![tool('N'), vec![ctrl('l')], typed("Set>>add:\n")];
    let (screen, raw) = desktop(nav.clone(), 110, 26);
    assert!(raw.contains("\x1b[?1003h") && raw.contains("\x1b[?1003l"), "mode 1003 absent");
    let row = screen
        .iter()
        .position(|l| l.contains("add: x [ dict at:"))
        .unwrap_or_else(|| panic!("{}", show(&screen)));
    let col = screen[row]
        .chars()
        .collect::<Vec<_>>()
        .windows(4)
        .position(|w| w.iter().collect::<String>() == "dict")
        .unwrap();
    let mut keys = nav;
    keys.push(vec![mouse_event(MOUSE_NONE, MOUSE_DRAG, col as u64 + 1, row as u64, 0)]);
    let (screen, _) = desktop(keys, 110, 26);
    let s = show(&screen);
    // (type déclaré par les déclarations tirées des faits, st/kernel/84-typeskernelfacts.st)
    assert!(s.contains("dict : Dictionary | IdentityDictionary — variable d'instance"), "{s}");
}

#[test]
fn search_bars_are_at_the_top_of_their_window() {
    // éditeur : Ctrl-F ouvre la barre en haut de la fenêtre (pas l'invite du bas)
    let (screen, _) = desktop(vec![tool('E'), typed("un chat\nle chat"), vec![ctrl('f')], typed("chat")], 90, 20);
    let s = show(&screen);
    let bar = screen.iter().position(|l| l.contains("║Rechercher : chat")).expect(&s);
    let text = screen.iter().position(|l| l.contains("║un chat")).expect(&s);
    assert!(bar < text, "{s}");
    // navigateur : Ctrl-F, le champ du haut passe en mode recherche (⌕)
    let (screen, _) = desktop(vec![tool('N'), vec![ctrl('f')], typed("Pt")], 100, 22);
    let s = show(&screen);
    assert!(screen.iter().take(4).any(|l| l.contains("◀ ▶  ⌕ Pt")), "{s}");
}

/// Shell du bureau : un fichier dans /t, puis `ls of: '/t'` ; `extra` = événements programmés.
fn shell_with_listing(extra: Vec<(u64, Vec<u64>)>) -> Vec<String> {
    let mut now = tool('S');
    now.extend(typed("Fs mkdir: '/t'. Fs write: '/t/n.txt' with: 'hi'. 1\n"));
    let mut vm = make_vm(&[Step::Gui], now, 90, 20);
    vm.feed_keys_at(at(20_000_000), typed("ls of: '/t'\n"));
    for (t, k) in extra {
        vm.feed_keys_at(at(t), k);
    }
    vm.feed_keys_at(at(90_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(90, 20);
    t.feed(&vm.text());
    t.last_alt.unwrap()
}

#[test]
fn shell_results_are_clickable() {
    let screen = shell_with_listing(vec![]);
    let s = show(&screen);
    let row = screen.iter().position(|l| l.contains("1970") && l.contains("n.txt")).expect(&s);
    let line: Vec<char> = screen[row].chars().collect();
    let col = (0..line.len())
        .find(|&i| line[i..].iter().collect::<String>().starts_with("n.txt"))
        .unwrap() as u64;
    // un clic : le menu du fichier
    let screen = shell_with_listing(vec![(40_000_000, click(col + 1, row as u64))]);
    let s = show(&screen);
    assert!(s.contains("Ouvrir dans l'éditeur") && s.contains("Copier le chemin"), "{s}");
    // un double-clic : la première entrée (Ouvrir) ; un fichier texte s'ouvre dans l'éditeur
    let twice = vec![(40_000_000, click(col + 1, row as u64)), (45_000_000, click(col + 1, row as u64))];
    let screen = shell_with_listing(twice);
    let s = show(&screen);
    assert!(screen[0].contains("n.txt") && s.contains("║hi"), "{s}");
}

#[test]
fn shell_commands_run_in_the_background() {
    // une commande bloquée n'empêche pas d'en taper une autre : deux blocs, le second fini
    let mut now = tool('S');
    now.extend(typed("Semaphore new wait\n6 * 7\n"));
    let (screen, _) = desktop(vec![now], 80, 16);
    let s = show(&screen);
    let slow = screen.iter().find(|l| l.contains("[1] st:/> Semaphore new wait")).expect(&s);
    assert!(slow.contains("⟳"), "{s}");
    let fast = screen.iter().find(|l| l.contains("[2] st:/> 6 * 7")).expect(&s);
    assert!(fast.contains("✓"), "{s}");
    assert!(s.contains("=> 42"), "{s}");
}

#[test]
fn the_desktop_shell_completes_with_tab() {
    // Tab dans la saisie du shell : un message complété (la fenêtre ne prend pas Tab pour le focus),
    // puis plusieurs candidats (new, new:) : un menu au-dessus de la saisie, ↓ Entrée insère new:
    let mut now = tool('S');
    now.extend(typed("#(1 2 3) inj"));
    now.push(KEY_TAB);
    now.extend(typed("0 i"));
    now.push(KEY_TAB);
    now.extend(typed("[:a :b | a + b]\nDictionary new"));
    now.push(KEY_TAB);
    now.push(KEY_DOWN);
    now.push(KEY_ENTER);
    now.extend(typed("5\n"));
    let (screen, _) = desktop(vec![now], 90, 20);
    let s = show(&screen);
    assert!(s.contains("st:/> #(1 2 3) inject: 0 into: [:a :"), "{s}");
    assert!(s.contains("=> 6"), "{s}");
    assert!(s.contains("st:/> Dictionary new: 5"), "{s}");
    assert!(s.contains("=> a Dictionary") || s.contains("=> Dictionary"), "{s}");
}

#[test]
fn a_failing_shell_command_shows_its_error_without_the_debugger() {
    // cd vers un chemin absent, message incompris : l'erreur dans le bloc (✗), pas de débogueur
    let mut now = tool('S');
    now.extend(typed("cd to: '/nulle/part'\n3 zork\n6 * 7\n"));
    let (screen, _) = desktop(vec![now], 90, 18);
    let s = show(&screen);
    assert!(!s.contains("Débogueur"), "{s}");
    assert!(s.contains("Erreur : /nulle/part: No such file or directory"), "{s}");
    assert!(s.contains("Erreur : doesNotUnderstand: zork"), "{s}");
    let zork = screen.iter().find(|l| l.contains("[2] st:/> 3 zork")).expect(&s);
    assert!(zork.contains("✗"), "{s}");
    assert!(s.contains("=> 42"), "{s}");
}

#[test]
fn the_text_editor_has_multiple_cursors() {
    // éditeur : trois lignes, Ctrl-Maj-↑ deux fois (même colonne, bornée), frappe sur les trois
    // lignes ; la ligne d'état compte les curseurs
    let mut now = tool('E');
    now.extend(typed("un\ndeux\ntrois"));
    let ctrl_shift_up = KEY_UP | CTRL | SHIFT;
    now.extend([ctrl_shift_up, ctrl_shift_up]);
    now.extend(typed("#"));
    let (screen, _) = desktop(vec![now], 80, 16);
    let s = show(&screen);
    assert!(s.contains("║un#") && s.contains("║deux#") && s.contains("║trois#"), "{s}");
    assert!(s.contains("3 curseurs"), "{s}");
}

#[test]
fn ctrl_click_on_a_channel_reference_in_the_chat() {
    // un message qui cite #dev : Ctrl+clic sur #dev propose de rejoindre le canal (souris réelle
    // du terminal, modificateur Ctrl)
    let spki = vm::fs::MemFs::certificate_spki("/srv", "localhost,127.0.0.1");
    let mut now = tool('S');
    now.extend(typed(&format!(
        "(ChatServer new directory: '/srv'; port: 7800; iterations: 2; yourself) addAccount: 'alice' password: 'secret1'; startInBackground. ChatClient knownHosts remember: 'localhost:7800' pin: '{spki}'\n"
    )));
    let run = |extra: Option<(u64, u64)>| {
        let mut vm = make_vm(&[Step::Gui], now.clone(), 100, 24);
        vm.feed_keys_at(at(10_000_000), typed("chat\n"));
        vm.feed_keys_at(at(35_000_000), typed("\n7800\nalice\nsecret1\n"));
        vm.feed_keys_at(at(55_000_000), typed("rendez-vous dans #dev\n"));
        if let Some((x, y)) = extra {
            vm.feed_keys_at(
                at(65_000_000),
                [
                    mouse_event(MOUSE_LEFT, MOUSE_PRESS, x, y, vm::term::CTRL),
                    mouse_event(MOUSE_LEFT, MOUSE_RELEASE, x, y, vm::term::CTRL),
                ],
            );
        }
        vm.feed_keys_at(at(75_000_000), [ctrl('q')]);
        vm.run().unwrap();
        let mut t = Term::new(100, 24);
        t.feed(&vm.text());
        show(&t.last_alt.unwrap())
    };
    let s = run(None);
    let (y, line) = s
        .lines()
        .enumerate()
        .find(|(_, l)| l.contains("rendez-vous dans #dev"))
        .unwrap_or_else(|| panic!("{s}"));
    let x = line[..line.find("#dev").unwrap()].chars().count() + 1;
    let s = run(Some((x as u64, y as u64)));
    assert!(s.contains("Rejoindre #dev ?"), "{s}");
}

#[test]
fn chat_from_a_desktop_shell() {
    // un serveur lancé depuis un shell du bureau (réseau simulé), its key already known (la
    // question de confiance est testée dans tests/stl/83-chat-tool.st), puis `chat` : serveur, port,
    // pseudo, mot de passe (masqué) ; un message envoyé s'affiche
    let spki = vm::fs::MemFs::certificate_spki("/srv", "localhost,127.0.0.1");
    let mut now = tool('S');
    now.extend(typed(&format!(
        "(ChatServer new directory: '/srv'; port: 7800; iterations: 2; yourself) addAccount: 'alice' password: 'secret1'; startInBackground. ChatClient knownHosts remember: 'localhost:7800' pin: '{spki}'\n"
    )));
    let mut vm = make_vm(&[Step::Gui], now, 100, 24);
    // la frappe de la longue commande ci-dessus n'est finie que vers 20 s (temps virtuel) : les
    // réponses aux invites de `chat` viennent largement après, sinon elles partent dans le shell
    vm.feed_keys_at(at(10_000_000), typed("chat\n"));
    // serveur (proposé : localhost), port, pseudo, mot de passe
    vm.feed_keys_at(at(35_000_000), typed("\n7800\nalice\nsecret1\n"));
    vm.feed_keys_at(at(55_000_000), typed("bonjour le monde\n"));
    // un message de deux lignes : Alt-Entrée passe à la ligne, Entrée envoie
    let mut two = typed("ligne un");
    two.push(alt('\r'));
    two.extend(typed("ligne deux :)\n"));
    vm.feed_keys_at(at(65_000_000), two);
    // Ctrl-T : le fil du dernier message dans le volet de droite ; sa saisie répond
    vm.feed_keys_at(at(70_000_000), [ctrl('t')]);
    vm.feed_keys_at(at(72_000_000), typed("dans le fil\n"));
    vm.feed_keys_at(at(75_000_000), [ctrl('q')]);
    vm.run().unwrap();
    // invite du mot de passe, saisie masquée (rendu différentiel : texte sans séquences ni blancs)
    let out: String = strip_ansi(&String::from_utf8_lossy(&vm.text()))
        .chars()
        .filter(|c| *c != ' ')
        .collect();
    assert!(out.contains("pass") && out.contains("•••••••"), "{out:?}");
    let mut t = Term::new(100, 24);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("Discussion") && s.contains("▸ #general"), "{s}");
    // le premier message (sorti de la petite fenêtre depuis) a été affiché
    assert!(out.contains("bonjourlemonde"), "{out:?}");
    // le message de deux lignes : un seul message
    assert!(
        s.contains("alice") && s.contains("  ligne un") && s.contains("  ligne deux 🙂"),
        "{s}"
    );
    // le volet du fil : fil d'Ariane, réponse, et « ↳ 1 réponse » dans la conversation
    assert!(s.contains("#general ›") && s.contains("↳ 1 réponse") && s.contains("✕"), "{s}");
    assert!(s.contains("  dans le fil"), "{s}");
}

#[test]
fn the_chat_server_application_manages_users() {
    // Forum (serveur de discussion) depuis le menu (F) : n ouvre le formulaire d'un utilisateur
    // (login, mot de passe masqué, courriel), Entrée le crée ; Démarrer par le menu Serveur (F9)
    let mut vm = make_vm(&[Step::Gui], tool('F'), 110, 30);
    let mut keys = typed("n");
    keys.extend(typed("alice"));
    keys.push(KEY_TAB);
    keys.extend(typed("secret1"));
    keys.push(KEY_TAB);
    keys.extend(typed("alice@example.org"));
    keys.push(KEY_ENTER);
    vm.feed_keys_at(at(20_000_000), keys);
    let mut ev = vec![alt('x')];
    ev.extend(typed("Démarrer"));
    ev.push(KEY_ENTER);
    vm.feed_keys_at(at(30_000_000), ev);
    vm.feed_keys_at(at(40_000_000), [ctrl('q')]);
    vm.feed_keys_at(at(45_000_000), typed("o"));
    vm.feed_keys_at(at(46_000_000), [KEY_ENTER]);
    vm.run().unwrap();
    let mut t = Term::new(110, 30);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("Forum (serveur de discussion)"), "{s}");
    assert!(s.contains("alice") && s.contains("alice@example.org"), "{s}");
    assert!(s.contains("État : en marche"), "{s}");
    assert!(!String::from_utf8_lossy(&vm.text()).contains("secret1"), "mot de passe affiché");
}

#[test]
fn chat_without_a_server_does_not_freeze_the_desktop() {
    // la discussion lancée depuis le menu ≡ (rappels des invites dans le compositeur) ou depuis le
    // lanceur (qui se ferme aussitôt) : après le mot de passe la fenêtre s'ouvre, la connexion est
    // refusée (pas de serveur) et le bureau répond (avant : le compositeur attendait l'application,
    // qui attendait le compositeur pour ouvrir sa fenêtre)
    let mut launcher = vec![alt('l')];
    launcher.extend(typed("discu\n"));
    for start in [tool('D'), launcher] {
        let mut vm = make_vm(&[Step::Gui], start, 100, 24);
        vm.feed_keys_at(at(20_000_000), typed("\n7801\nalice\nsecret1\n"));
        vm.feed_keys_at(at(40_000_000), typed("x"));
        vm.feed_keys_at(at(50_000_000), [ctrl('q')]);
        vm.run().unwrap();
        let mut t = Term::new(100, 24);
        t.feed(&vm.text());
        let s = show(&t.last_alt.unwrap());
        assert!(s.contains("╔═ Discussion") && s.contains("reconnexion bientôt"), "{s}");
        assert!(s.contains("│x "), "{s}");
    }
}

#[test]
fn containers_from_the_main_menu() {
    // outil « Conteneurs » (C) : nouveau conteneur avec les réglages proposés, évaluation par la
    // ligne du bas (dans un processus à part), erreur signalée en barre d'état
    let mut now = tool('C');
    now.extend(typed("n\n\n\n"));
    let mut vm = make_vm(&[Step::Gui], now, 120, 30);
    vm.feed_keys_at(at(10_000_000), typed("\n6 * 7\n"));
    vm.feed_keys_at(at(20_000_000), typed("nil foo\n"));
    vm.feed_keys_at(at(30_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(120, 30);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("Conteneurs") && s.contains("conteneur 1"), "{s}");
    assert!(s.contains("=> 42") && s.contains("» nil foo"), "{s}");
    assert!(s.contains("doesNotUnderstand: foo"), "{s}");
}

#[test]
fn the_workspace_history_reopens_a_session() {
    // Workspace (W) : deux évaluations notées dans l'historique (session interactive) ; application
    // « Historique des évaluations » (H) : la liste les montre, la vue des sessions (Alt-3) aussi,
    // Entrée rouvre la session dans un Workspace avec son brouillon
    let mut now = tool('W');
    now.extend(typed("6 * 7"));
    now.push(ctrl('p'));
    let mut vm = make_vm(&[Step::Gui], now, 120, 30);
    vm.feed_keys_at(at(5_000_000), [KEY_END, KEY_ENTER]);
    vm.feed_keys_at(at(5_100_000), typed("20 factorial printString size"));
    vm.feed_keys_at(at(5_500_000), [ctrl('d')]);
    vm.feed_keys_at(at(10_000_000), tool('H'));
    vm.feed_keys_at(at(15_000_000), [alt('3')]);
    vm.feed_keys_at(at(16_000_000), [KEY_ENTER]);
    vm.feed_keys_at(at(25_000_000), [ctrl('q')]);
    vm.feed_keys_at(at(26_000_000), typed("n"));
    vm.run().unwrap();
    let mut t = Term::new(120, 30);
    t.feed(&vm.text());
    let raw = String::from_utf8_lossy(&vm.text()).to_string();
    let s = show(&t.last_alt.unwrap());
    assert!(raw.contains("Historique des"), "{s}");
    assert!(raw.contains("20 factorial printString size"), "{s}");
    assert!(raw.contains("Sessions : 1"), "{s}");
    // le Workspace rouvert a le brouillon de la session (les deux lignes)
    assert!(s.contains("6 * 7 42") && s.contains("20 factorial printString size"), "{s}");
}

#[test]
fn two_containers_evaluate_at_the_same_time() {
    // une boucle sans fin dans un conteneur, puis un second conteneur créé et évaluant la même
    // boucle pendant que le premier calcule : chacun son évaluation, toutes deux suspendues
    // (avant : une seule évaluation pour l'outil, celle du second était refusée et son code perdu)
    let load = Step::Load("Eval [ WorldSession maxMs: 3000 ]".into());
    let mut now = tool('C');
    now.extend(typed("n\n\n\n"));
    let mut vm = make_vm(&[load, Step::Gui], now, 120, 30);
    vm.feed_keys_at(at(10_000_000), typed("\n[ true ] whileTrue\n"));
    vm.feed_keys_at(at(11_000_000), [KEY_TAB]);
    vm.feed_keys_at(at(11_500_000), typed("n\n\n\n"));
    vm.feed_keys_at(at(20_000_000), typed("\n[ true ] whileTrue\n"));
    // ligne du conteneur 2 : son état ; puis le conteneur 1 choisi (clic dans la liste)
    vm.feed_keys_at(at(40_000_000), click(5, 3));
    vm.feed_keys_at(at(45_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(120, 30);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("conteneur 1 · copie de la session · suspended"), "{s}");
    // libellés de la liste relus (avant : « ready » et ⟳ restaient affichés)
    assert!(
        s.contains("conteneur 1  sus") && s.contains("conteneur 2  sus") && !s.contains('⟳'),
        "{s}"
    );
    assert!(s.contains("» [ true ] whileTrue") && s.contains("suspendu (budget)"), "{s}");
}

#[test]
fn the_tests_application_runs_tests_in_the_background() {
    // application « Recette (tests) » (F10, Applications, R) : Ctrl-R lance tout en arrière-plan ; l'arbre
    // marque les classes, la ligne d'état résume
    let load = Step::Load(
        "TestCase subclass: TuiGoodTest [ testOk [ (self expect: 6 * 7) to equal: 42 ] ]
         TestCase subclass: TuiBadTest [ testKo [ (self expect: 'a') to equal: 'b' ] ]"
            .into(),
    );
    let now = tool('R');
    let mut vm = make_vm(&[load, Step::Gui], now, 120, 30);
    vm.feed_keys_at(at(5_000_000), [ctrl('r')]);
    vm.feed_keys_at(at(40_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let mut t = Term::new(120, 30);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("✓ TuiGoodTest") && s.contains("✗ TuiBadTest"), "{s}");
    assert!(s.contains("2 tests, 1 réussi, 1 échec"), "{s}");
}

/// Vue lente (≈ 100 ms de calcul par touche et par dessin, en temps virtuel : plusieurs touches par
/// lot de 500 ms, avec de la marge) : ouverte par l'outil « 8lente ».
fn slow_view_setup() -> Step {
    Step::Load(
        "View subclass: SlowView [
           | n | n [ ^n ifNil: [0] ]
           work [ | x | x := 0. 1 to: 20000 do: [:i | x := x + (i \\\\ 7)]. ^x ]
           canFocus [ ^true ]
           handleKey: ev [ self work. n := self n + 1. ^true ]
           drawOn: c [ self work. c text: 'touches : ' , self n printString x: 0 y: 0 ]
         ]
         Eval [ Desktop registerTool: '8lente' action: [:d | d open: SlowView new title: 'Lente'] ]"
            .into(),
    )
}

#[test]
fn a_burst_of_keys_on_a_slow_view_is_measured() {
    // 20 flèches arrivées d'un coup sur une vue lente : nombre d'images dessinées, durées. Le
    // regroupement s'arrête après maxBatchMicros de traitement (500 ms) : sans JIT des méthodes
    // (ST_JIT_THRESHOLD=0), une touche de la vue lente en coûte ≈ 300 ; limite levée ici pour mesurer
    // le regroupement lui-même, pas la vitesse de l'interpréteur
    let mut now = tool('8');
    now.extend(std::iter::repeat_n(vm::term::KEY_DOWN, 20));
    let mut vm = make_vm(
        &[
            slow_view_setup(),
            st_eval("Eval [ Desktop maxBatchMicros: 20000000 ]"),
            Step::Gui,
            Step::Load("Eval [ Desktop lastStats printNl ]".into()),
        ],
        now,
        100,
        30,
    );
    vm.feed_keys_at(at(60_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    let stats = text
        .rfind("events ")
        .map(|i| text[i..].lines().next().unwrap_or("").to_string())
        .unwrap_or_default();
    eprintln!("rafale sur une vue lente : {stats}");
    let mut t = Term::new(100, 30);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("touches : 20"), "{s}");
    // répétitions d une même touche regroupées avant le dessin (avant : une image par événement, 24 pour 24)
    let num = |key: &str| -> u64 {
        stats
            .split(key)
            .nth(1)
            .and_then(|r| r.trim().split(' ').next())
            .and_then(|n| n.parse().ok())
            .unwrap_or(0)
    };
    assert!(num("frames") * 2 <= num("events "), "{stats}");
}

#[test]
fn a_process_forked_by_the_interface_does_not_compete_with_it() {
    // une action de l'interface lance une boucle sans fin par fork : elle naît à la priorité 4
    // (sous l'interface), la frappe reste servie
    let setup = Step::Load(
        "Eval [ Desktop registerTool: '9busy' action: [:d |
           Smalltalk at: #BusyProc put: [[true] whileTrue] fork.
           Smalltalk at: #BusyHover put: ([nil] forkAt: Processor userInterruptPriority) priority.
           d open: TextView new title: 'Busy'] ]"
            .into(),
    );
    let check = Step::Load(
        "Eval [ (Smalltalk at: #BusyProc) priority printNl. (Smalltalk at: #BusyHover) printNl. (Smalltalk at: #BusyProc) terminate ]"
            .into(),
    );
    let mut now = tool('9');
    now.extend(typed("bonjour"));
    let mut vm = make_vm(&[setup, Step::Gui, check], now, 100, 30);
    vm.feed_keys_at(at(20_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    let mut t = Term::new(100, 30);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("bonjour"), "{s}");
    let tail: Vec<&str> = text.rsplit("[?1049l").next().unwrap_or("").lines().collect();
    assert_eq!(tail, ["4", "5"], "{text}");
}

/// Application « Kboucle » : la touche L boucle sans fin ; « ne répond pas » au bout d'une seconde.
fn loop_app_setup() -> Step {
    Step::Load(
        "Application subclass: LoopApp [
           LoopApp class >> appName [ ^'Kboucle' ]
           start [ | v | v := TextView new. v text: 'boucle'. self open: v title: 'Boucle'.
             (self mainWindow) onKey: [:ev | (Key code: ev) = $L value ifTrue: [[true] whileTrue]. false] ]
         ]
         Eval [ Application register: LoopApp. Desktop unresponsiveMicros: 1000000 ]"
            .into(),
    )
}

fn loop_app_screen(later: Vec<(u64, Vec<u64>)>) -> String {
    let mut now = tool('K');
    now.push('L' as u64);
    let mut vm = make_vm(&[loop_app_setup(), Step::Gui], now, 90, 24);
    // échéances décalées : la mise en place prend déjà ≈ 13,5 s de temps virtuel (avec 15 s, la
    // boucle n'avait pas toujours dépassé le seuil d'une seconde plus un tour de la garde)
    for (t, keys) in later {
        vm.feed_keys_at(at(t + 5_000_000), keys);
    }
    vm.run().unwrap();
    let mut t = Term::new(90, 24);
    t.feed(&vm.text());
    show(&t.last_alt.unwrap())
}

#[test]
fn an_unresponsive_application_is_shown_interrupted_or_closed() {
    // le titre et la barre d'état le disent (Ctrl-Q passe devant)
    let s = loop_app_screen(vec![(15_000_000, vec![ctrl('q')])]);
    assert!(s.contains("Boucle (ne répond pas)") && s.contains("Kboucle ne répond pas"), "{s}");
    // Ctrl-C de secours : le bloc est abandonné, l'application répond de nouveau
    let s = loop_app_screen(vec![
        (15_000_000, vec![ctrl('c')]),
        (20_000_000, typed("x")),
        (30_000_000, vec![ctrl('q')]),
    ]);
    assert!(s.contains("xboucle") && !s.contains("ne répond pas"), "{s}");
    // clic droit : menu du bureau, « Fermer … de force » (F)
    let mut close = click(10, 5);
    close[0] = mouse_event(MOUSE_RIGHT, MOUSE_PRESS, 10, 5, 0);
    close.truncate(1);
    let s = loop_app_screen(vec![(15_000_000, close), (16_000_000, typed("F")), (30_000_000, vec![ctrl('q')])]);
    assert!(!s.contains("1:Boucle") && s.contains("fermée de force"), "{s}");
}

#[test]
fn a_busy_application_does_not_freeze_the_desktop() {
    // une application boucle sans fin : au bout d'une seconde sans réponse, le menu du bureau passe
    // devant elle ; un Workspace s'ouvre et calcule (l'application qui boucle est rétrogradée à la
    // priorité des calculs), l'autre tourne toujours
    let mut later = tool('W');
    later.extend(typed("3 + 4"));
    later.push(ctrl('p'));
    // 60 s : la première évaluation du Workspace, en partage avec la boucle, s'allonge avec les
    // déclarations de types (40 s suffisaient sans celles des widgets de l'épique #504, plus avec)
    let s = loop_app_screen(vec![(10_000_000, later), (60_000_000, vec![ctrl('q')])]);
    assert!(s.contains("3 + 4 7"), "{s}");
    assert!(
        s.contains("1:Boucle") && s.contains("2:Workspace") && s.contains("Boucle (ne répond pas)"),
        "{s}"
    );
}

#[test]
fn every_application_opens_in_its_own_process() {
    // chaque application ouverte depuis le menu (chacune a son processus quand le bureau tourne) :
    // aucune erreur, une fenêtre de plus à chaque fois, puis on tape dans la dernière
    let initials = ['N', 'E', 'P', 'G', 'R', 'L', 'M', 'C', 'T', 'W', 'S'];
    let mut now = Vec::new();
    for c in initials {
        now.extend(tool(c));
    }
    now.extend(typed("6 * 7\n"));
    let (screen, raw) = desktop(vec![now], 160, 40);
    let s = show(&screen);
    assert!(
        screen[0].contains("1:Navigateur") && screen[0].contains("8:Conteneurs") && s.contains("Shell 1 /"),
        "{s}"
    );
    assert!(s.contains("=> 42"), "{s}");
    let all: String = strip_ansi(&raw);
    assert!(!all.contains("Erreur") && !all.contains("doesNotUnderstand"), "{all}");
}

#[test]
fn a_task_added_in_an_outline_appears_in_the_agenda_live() {
    // plan d'une base et agenda des bases ouverts ensemble (chacun son processus, sa session de
    // la base) : une tâche ajoutée et datée dans le plan apparaît dans l'agenda sans le relire ;
    // Espace dans l'agenda change la tâche dans l'outil du plan
    let setup = st_eval(
        "Eval [
  | b |
  PlanBases path: '/reg/bases'.
  AgendaTool filterPath: '/reg/agenda'.
  b := PlanBases current create: 'travail' in: '/plans/travail'.
  b add: (Outline title: 'Projet' do: [:p | p task: 'existante' do: [:x | x due: Date today]])
]",
    );
    let check = st_eval(
        "Eval [
  ('AGENDA ' , ((AgendaTool allInstances detect: [:x | x isBasesMode]) list labels reject: [:l | l startsWith: '──']) asArray printString) displayNl.
  (PlanBases named: 'travail') db refresh.
  ('BASE ' , (((PlanBases named: 'travail') outlineAt: 1) tasks collect: [:x | x title , '=' , x state]) asArray printString) displayNl
]",
    );
    let mut now = tool('S');
    now.extend(typed("AgendaTool openIn: Desktop forCommands bases: nil\n"));
    let mut vm = make_vm(&[setup, Step::Gui, check], now, 120, 30);
    // l'agenda a le focus sur « existante » : Entrée ouvre le plan sur la tâche
    vm.feed_keys_at(at(25_000_000), [KEY_ENTER]);
    // dans le plan : une tâche (t, titre), son échéance (e)
    vm.feed_keys_at(at(35_000_000), typed("tnouvelle\n"));
    vm.feed_keys_at(at(45_000_000), typed("e2026-11-12\n"));
    // retour à l'agenda (fenêtre précédente) : Espace = état suivant de « existante »
    vm.feed_keys_at(at(55_000_000), [f(8) | SHIFT]);
    vm.feed_keys_at(at(60_000_000), [' ' as u64]);
    vm.feed_keys_at(at(75_000_000), [ctrl('q')]);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let out = String::from_utf8_lossy(&vm.text()).into_owned();
    // (la première ligne affichée après le bureau suit les séquences de sortie de l'écran)
    let line = |p: &str| {
        out.lines()
            .find_map(|l| l.find(p).map(|i| l[i..].to_string()))
            .unwrap_or_else(|| panic!("{p} : {out:?}"))
    };
    assert_eq!(
        line("AGENDA "),
        "AGENDA ('  [travail] [doing] existante <2026-11-11> — Projet' '  [travail] [todo] nouvelle <2026-11-12> — Projet' )"
    );
    assert_eq!(line("BASE "), "BASE ('existante=doing' 'nouvelle=todo' )");
}

#[test]
fn an_idle_desktop_does_not_redraw_for_a_quiet_timer() {
    // bureau au repos (un Workspace ouvert) : une minuterie discrète qui ne change rien ne fait
    // tourner ni la boucle du compositeur (aucun dessin, aucune composition) ni la garde, qui dort ;
    // une minuterie discrète qui marque une vue (invalidate) est redessinée à chaque tic
    let setup = Step::Load(
        "Eval [ [| d w t n0 n1 n2 ticks sleeping |
           [(d := Desktop current) notNil and: [d isRunning and: [d windows notEmpty]]] whileFalse: [(Delay forMilliseconds: 100) wait].
           (Delay forMilliseconds: 2000) wait.
           w := d windows first.
           ticks := 0.
           t := (d every: 100 do: [ticks := ticks + 1]) quiet; owner: w; yourself.
           (Delay forMilliseconds: 500) wait.
           n0 := d stats loops.
           (Delay forMilliseconds: 2000) wait.
           n1 := d stats loops.
           sleeping := d isWatchdogSleeping.
           t cancel.
           t := (d every: 100 do: [w content invalidate]) quiet; owner: w; yourself.
           (Delay forMilliseconds: 2000) wait.
           n2 := d stats loops.
           t cancel.
           Smalltalk at: #IdleResult put: {ticks >= 15. n1 - n0. sleeping. n2 - n1 >= 10}] fork ]"
            .into(),
    );
    let report = Step::Load("Eval [ Transcript showCr: 'idle=' , (Smalltalk at: #IdleResult ifAbsent: [nil]) printString ]".into());
    let mut vm = make_vm(&[setup, Step::Gui, report], tool('W'), 80, 24);
    vm.feed_keys_at(at(40_000_000), [ctrl('q')]);
    vm.run().unwrap();
    let out = String::from_utf8_lossy(&vm.text()).into_owned();
    assert!(
        out.contains("idle=(true 0 true true )"),
        "{}",
        &out[out.len().saturating_sub(400)..]
    );
}

/// Application de sonde placée dans un vat léger (plan des applications en vats légers, étape 2) :
/// `p` ajoute une ligne (dans un vat ? processus du vat ? lecture d'un fichier), `j` fait la lecture
/// dans un calcul (ToolJob) ; genres accordés : `kinds`. Rend l'écran et la sortie brute.
fn vat_app_screen(kinds: &str, keys: &str) -> (String, String) {
    let setup = Step::Load(format!(
        "Application subclass: VatProbeApp [
           | out |
           LastVat := nil. LastCap := nil.
           VatProbeApp class >> appName [ ^'Ksonde' ]
           VatProbeApp class >> vatKinds [ ^{kinds} ]
           VatProbeApp class >> lastVat [ ^LastVat ]
           VatProbeApp class >> lastCap [ ^LastCap ]
           VatProbeApp class >> defineActions: a [
             super defineActions: a.
             a name: #probe label: 'Sonder' do: [:app | app probe].
             a name: #job label: 'Calcul' do: [:app | app job].
             a name: #open label: 'Ouvrir' do: [:app | app openFile] ]
           VatProbeApp class >> defineKeys: k [ super defineKeys: k. k bind: 'p' to: #probe. k bind: 'j' to: #job. k bind: 'o' to: #open ]
           start [ super start. LastVat := self appVat. LastCap := self appCapability.
             out := TextView new. out text: 'sonde'. self open: out title: 'Sonde' ]
           add: aString [ out text: out text , ' ' , aString ]
           read [ ^[Fs read: '/sonde.txt'] on: Error do: [:e | 'refus'] ]
           probe [ self add: 'P' , {{self isInVat. Processor activeProcess vat notNil. self read}} printString ]
           job [ ToolJob run: [self read] in: desktop then: [:r | self add: 'J' , r] ]
           openFile [ desktop chooseFile: 'Ouvrir' in: '/' filter: nil then: [:p | self add: 'O' , self read] ]
         ]
         Eval [ Application register: VatProbeApp. VatProbeApp placement: #vat. Fs write: '/sonde.txt' with: 'lu' ]"
    ));
    let check = st_eval(
        "Eval [ ('VATDEAD ' , VatProbeApp lastVat isDead printString , ' ' , (VatProbeApp lastCap ifNil: [true] ifNotNil: [:c | c isRevoked]) printString) displayNl.
           ('GRANTED ' , VatProbeApp grantedPaths printString) displayNl ]",
    );
    let mut now = tool('K');
    now.extend(typed(keys));
    let mut vm = make_vm(&[setup, Step::Gui, check], now, 90, 24);
    vm.feed_keys_at(at(20_000_000), [ctrl('q')]);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let out = String::from_utf8_lossy(&vm.text()).into_owned();
    let mut t = Term::new(90, 24);
    t.feed(&vm.text());
    (show(&t.last_alt.unwrap()), out)
}

#[test]
fn an_application_placed_in_a_vat() {
    // sans genre accordé : son processus et ses calculs sont dans le vat, les fichiers refusés ; le
    // vat est arrêté quand le bureau quitte
    let (s, out) = vat_app_screen("#()", "pj");
    assert!(s.contains("P(true true 'refus' )") && s.contains("Jrefus"), "{s}");
    assert!(out.contains("VATDEAD true true"), "{out:?}");
    assert!(out.contains("GRANTED ()"), "{out:?}");
    // powerbox : le fichier choisi dans le dialogue (qui liste les répertoires lui-même) est
    // accordé à l'application, et mémorisé pour sa classe
    let (s, out) = vat_app_screen("#()", "osonde.txt\np");
    assert!(s.contains("Olu") && s.contains("P(true true 'lu' )"), "{s}");
    assert!(out.contains("GRANTED ('/sonde.txt' )"), "{out:?}");
    // appels système accordés : la lecture passe, dans la file comme dans un calcul ; capacité
    // révoquée à la fin
    let (s, out) = vat_app_screen("#(#system)", "pj");
    assert!(s.contains("P(true true 'lu' )") && s.contains("Jlu"), "{s}");
    assert!(out.contains("VATDEAD true true"), "{out:?}");
}

#[test]
fn the_desktop_shell_runs_external_commands() {
    // !…! dans le shell du bureau : sortie dans le bloc, ligne tapée dans l'en-tête ; un échec
    // arrête la ligne (✗, message du statut), sans débogueur
    let mut now = tool('S');
    now.extend(typed("!echo bonjour @{6 * 7}!\n!false!. 3\n"));
    let (screen, _) = desktop(vec![now], 90, 18);
    let s = show(&screen);
    assert!(s.contains("[1] st:/> !echo bonjour @{6 * 7}!"), "{s}");
    assert!(s.contains("bonjour 42"), "{s}");
    assert!(!s.contains("Débogueur"), "{s}");
    let failed = screen.iter().find(|l| l.contains("[2] st:/> !false!. 3")).expect(&s);
    assert!(failed.contains("✗"), "{s}");
    assert!(s.contains("Erreur : false : statut 1"), "{s}");
    assert!(!s.contains("=> 3"), "{s}");
}

#[test]
fn an_application_in_its_own_vm_on_the_real_desktop() {
    // plan des applications en VM séparée, étapes 1 et 2 : lancée depuis un Workspace, l'application
    // tourne dans une VM enfant ; le bureau n'en voit qu'une fenêtre distante (tampon rempli par les
    // rangées de l'enfant) ; les touches passent par le compositeur, le processus de l'application
    // distante et la VM enfant, sans que le compositeur l'attende. Bureau offert : les menus de
    // l'application sont dans la barre du haut, son raccourci (Alt-C) est traduit par l'hôte, son
    // invite s'ouvre dans la barre du bas de l'hôte et la réponse revient à l'enfant
    let setup = st_eval(
        "View subclass: SondeVue [ | n r | initView [ super initView. n := 0. r := '' ] canFocus [ ^true ]
  bump [ n := n + 1 ]
  handleKey: ev [ (Key code: ev) = $p value ifTrue: [self enclosingWindow desktop prompt: 'Nom ?' initial: '' then: [:t | r := t]. ^true].
    n := n + 1. ^true ]
  drawOn: c [ c fill: c bounds attr: 0. c text: 'touches=' , n printString , ' réponse=' , r x: 0 y: 0 attr: 0 ] ]
Application subclass: SondeVm [ | v | SondeVm class >> appName [ ^'Sonde VM' ]
  SondeVm class >> defineActions: a [ super defineActions: a.
    (a name: #compter label: 'Compter' do: [:app | app vue bump]) category: 'Sonde' ]
  SondeVm class >> defineKeys: k [ super defineKeys: k. k bind: 'Alt-C' to: #compter ]
  vue [ ^v ]
  start [ super start. v := SondeVue new. self open: v title: 'Sonde VM' ] ]",
    );
    let mut now = tool('W');
    now.extend(typed("RemoteApplication launch: #SondeVm in: Desktop current"));
    now.push(ctrl('d'));
    // la copie de la VM prend du temps virtuel (la fenêtre distante paraît vers 50 s) : les touches
    // après, sinon elles vont au Workspace
    let mut vm = make_vm(&[setup, Step::Gui], now, 90, 24);
    vm.feed_keys_at(at(80_000_000), typed("abc"));
    vm.feed_keys_at(at(85_000_000), [alt('c')]);
    vm.feed_keys_at(at(90_000_000), typed("p"));
    vm.feed_keys_at(at(95_000_000), typed("ok\n"));
    vm.feed_keys_at(at(110_000_000), [ctrl('q')]);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let mut t = Term::new(90, 24);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("Sonde VM"), "{s}");
    assert!(s.contains("Fichier  Édition  Sonde │"), "{s}");
    assert!(s.contains("touches=4 réponse=ok"), "{s}");
}

#[test]
fn an_application_whose_vm_dies_can_be_relaunched() {
    // plan des applications en VM séparée, étape 6 : une erreur fatale du runtime dans la VM de
    // l'application (trap 9, qui arrêterait toute la session dans l'hôte ou un vat léger) ; la VM
    // meurt, le bureau continue : la fenêtre dit « Application arrêtée » et la raison ; r relance
    // l'application dans une VM neuve, qui reçoit les touches
    let setup = st_eval(
        "View subclass: CrashVue [ | n | initView [ super initView. n := 0 ] canFocus [ ^true ]
  handleKey: ev [ (Key code: ev) = $x value ifTrue: [Lisp call: 'st-fatal!' with: 9]. n := n + 1. ^true ]
  drawOn: c [ c fill: c bounds attr: 0. c text: 'frappes=' , n printString x: 0 y: 0 attr: 0 ] ]
Application subclass: CrashVm [ CrashVm class >> appName [ ^'Fragile' ]
  CrashVm class >> defaultPlacement [ ^#vm ]
  start [ super start. self open: CrashVue new title: 'Fragile' ] ]",
    );
    let launch = || {
        let mut now = tool('W');
        now.extend(typed("CrashVm launchIn: Desktop current"));
        now.push(ctrl('d'));
        let mut vm = make_vm(&[setup.clone(), Step::Gui], now, 90, 24);
        vm.feed_keys_at(at(80_000_000), typed("a"));
        vm.feed_keys_at(at(85_000_000), typed("x"));
        vm
    };
    let screen = |mut vm: vm::Vm| {
        vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
        let mut t = Term::new(90, 24);
        t.feed(&vm.text());
        show(&t.last_alt.unwrap())
    };
    // la fenêtre arrêtée
    let mut vm = launch();
    vm.feed_keys_at(at(105_000_000), [ctrl('q')]);
    let s = screen(vm);
    assert!(s.contains("Fragile (arrêtée)") && s.contains("Application arrêtée"), "{s}");
    assert!(s.contains("erreur fatale") && s.contains("r : relancer"), "{s}");
    assert!(s.contains("Fragile arrêtée : erreur fatale"), "{s}");
    // relancée dans une VM neuve : elle repart de zéro et reçoit les touches
    let mut vm = launch();
    vm.feed_keys_at(at(110_000_000), typed("r"));
    vm.feed_keys_at(at(150_000_000), typed("bc"));
    vm.feed_keys_at(at(170_000_000), [ctrl('q')]);
    let s = screen(vm);
    assert!(s.contains("Fragile") && s.contains("frappes=2"), "{s}");
    assert!(!s.contains("arrêtée"), "{s}");
}

#[test]
fn the_text_editor_placed_in_its_own_vm() {
    // plan des applications en VM séparée, étape 4 : TextEditor placement: #vm ; ouvert sur un
    // fichier depuis un Workspace, l'éditeur tourne dans sa VM (fichier accordé à son accès) ; la
    // frappe et Ctrl-S (raccourci de l'application, traduit par l'hôte) enregistrent par l'hôte
    let setup = st_eval("Eval [ TextEditor placement: #vm. Fs write: '/note.txt' with: 'bonjour' ]");
    let mut now = tool('W');
    now.extend(typed("TextEditor openIn: Desktop current file: '/note.txt'"));
    now.push(ctrl('d'));
    let after = st_eval("Eval [ Transcript showCr: 'FICHIER=' , (Fs read: '/note.txt') ]");
    let mut vm = make_vm(&[setup, Step::Gui, after], now, 90, 24);
    vm.feed_keys_at(at(80_000_000), typed("ab"));
    vm.feed_keys_at(at(85_000_000), [ctrl('s')]);
    vm.feed_keys_at(at(100_000_000), [ctrl('q')]);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    let out = String::from_utf8_lossy(&vm.text()).into_owned();
    let mut t = Term::new(90, 24);
    t.feed(&vm.text());
    let s = show(&t.last_alt.unwrap());
    assert!(s.contains("note.txt"), "{s}");
    assert!(s.contains("abbonjour"), "{s}");
    assert!(out.contains("FICHIER=abbonjour"), "{s}\n{}", &out[out.len().saturating_sub(300)..]);
}
