//! Tests du shell Smalltalk : des événements clavier sont injectés (`feed_keys`) et le texte ANSI
//! produit est analysé après suppression des séquences d'échappement.
mod common;

use vm::term::*;

/// Runtime et image du noyau partagés par tous les tests du binaire (tests/common) ; 64 Mo de
/// mémoire Lisp.
fn image() -> &'static common::StImage {
    common::st_image(common::ST_HEAP_CELLS, || None)
}

/// VM du REPL, repartie de l'image du noyau.
fn repl_vm() -> vm::Vm {
    image().vm(&[common::Step::Repl])
}

fn shell_raw(keys: Vec<u64>) -> String {
    shell_with(keys, None)
}

/// Comme `shell_with` avec l'horloge virtuelle, remise à 0 une fois le prompt affiché (le
/// chargement du noyau consomme lui-même du temps virtuel) : `now` est tapé tout de suite, chaque
/// `(µs, touches)` arrive à cet instant ; `at_prompt` est appelé à ce moment-là.
fn shell_timed(now: Vec<u64>, later: Vec<(u64, Vec<u64>)>, at_prompt: impl FnOnce(&mut vm::Vm)) -> String {
    let mut vm = repl_vm();
    vm.set_fs(Box::new(home_fs(&[])));
    vm.set_virtual_clock();
    // jusqu'au premier prompt, avant que le REPL n'attende (une touche programmée très tard
    // empêche la fin de l'entrée)
    vm.feed_keys_at(u64::MAX / 2, [0]);
    let mut seen = 0;
    loop {
        vm.step().unwrap();
        let log = vm.log();
        if log.len() != seen {
            seen = log.len();
            if log.ends_with(&[vm::Out::Char(b'>'), vm::Out::Char(b' ')]) {
                break;
            }
        }
    }
    vm.clear_scheduled_keys();
    vm.set_virtual_clock();
    vm.feed_keys(now);
    for (t, keys) in later {
        vm.feed_keys_at(t, keys);
    }
    at_prompt(&mut vm);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    strip_ansi(&String::from_utf8_lossy(&vm.text()))
}

fn shell_with(keys: Vec<u64>, fs: Option<vm::fs::MemFs>) -> String {
    let mut vm = repl_vm();
    if let Some(fs) = fs {
        vm.set_fs(Box::new(fs));
    }
    vm.feed_keys(keys);
    vm.run().unwrap_or_else(|e| panic!("{e}: {}", String::from_utf8_lossy(&vm.text())));
    String::from_utf8_lossy(&vm.text()).into_owned()
}

/// Sortie sans ANSI ; le numéro de bloc des résultats (`[12] => `) est retiré (`=> `) : les tests
/// de la numérotation regardent la sortie brute.
fn strip_ansi(s: &str) -> String {
    unnumber(&strip_ansi_only(s))
}

fn unnumber(s: &str) -> String {
    let mut out = String::new();
    let mut rest = s;
    while let Some(i) = rest.find('[') {
        out.push_str(&rest[..i]);
        let after = &rest[i + 1..];
        let digits = after.chars().take_while(|c| c.is_ascii_digit()).count();
        if digits > 0 && after[digits..].starts_with("] => ") {
            out.push_str("=> ");
            rest = &after[digits + 5..];
        } else {
            out.push('[');
            rest = after;
        }
    }
    out.push_str(rest);
    out
}

fn strip_ansi_only(s: &str) -> String {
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
        } else if c == '\x1b' && it.peek() == Some(&']') {
            // OSC (liens OSC 8…) : jusqu'à BEL ou ESC \
            while let Some(d) = it.next() {
                if d == '\x07' {
                    break;
                }
                if d == '\x1b' {
                    it.next();
                    break;
                }
            }
        } else {
            out.push(c);
        }
    }
    out
}

fn typed(s: &str) -> Vec<u64> {
    s.chars().map(|c| if c == '\n' { KEY_ENTER } else { c as u64 }).collect()
}

fn ctrl(c: char) -> u64 {
    c as u64 | CTRL
}

fn alt(c: char) -> u64 {
    c as u64 | ALT
}

/// Lignes d'entrée saisies puis Ctrl-D ; renvoie le texte sans ANSI.
fn session(parts: Vec<Vec<u64>>) -> String {
    let mut keys: Vec<u64> = parts.into_iter().flatten().collect();
    keys.push(ctrl('d'));
    strip_ansi(&shell_raw(keys))
}

fn run(input: &str) -> String {
    session(vec![typed(input)])
}

#[test]
fn evaluates_and_prints_results() {
    let out = run("3 + 4\n'abc' size\n");
    assert!(out.contains("3 + 4\n=> 7\n"), "{out:?}");
    assert!(out.contains("=> 3\n"), "{out:?}");
}

#[test]
fn variables_and_underscore_persist() {
    let out = session(vec![typed("x := 5\n"), typed("x * 2\n"), typed("_ + 1\n")]);
    assert!(out.contains("=> 10\n") && out.contains("=> 11\n"), "{out:?}");
}

#[test]
fn errors_are_recoverable() {
    let out = session(vec![
        typed("nil foo\n"),
        typed("1 +\n"),
        typed("[:a | a] value\n"),
        typed("6 * 7\n"),
    ]);
    assert!(out.contains("doesNotUnderstand: UndefinedObject>>foo"), "{out:?}");
    let out = session(vec![typed("3 error: 'boom'\n"), typed("1\n")]);
    assert!(out.contains("Error: boom") && out.contains("=> 1\n"), "{out:?}");
    let out = session(vec![
        typed("nil foo\n"),
        typed("1 +\n"),
        typed("[:a | a] value\n"),
        typed("6 * 7\n"),
    ]);
    assert!(out.contains("error line"), "{out:?}");
    assert!(out.contains("=> 42\n"), "{out:?}");
}

#[test]
fn cursor_keys_and_editing() {
    let out = run("abc\n");
    assert!(out.contains("st> abc\n"), "{out:?}");
    let out = session(vec![typed("abc"), vec![KEY_LEFT, KEY_LEFT], typed("X\n")]);
    assert!(out.contains("st> aXbc\n"), "{out:?}");
    let out = session(vec![typed("bc"), vec![KEY_LEFT | SUPER], typed("a\n")]);
    assert!(out.contains("st> abc\n"), "{out:?}");
    let out = session(vec![
        typed("abcd"),
        vec![ctrl('a'), KEY_DELETE, KEY_END, KEY_BACKSPACE],
        typed("\n"),
    ]);
    assert!(out.contains("st> bc\n"), "{out:?}");
}

#[test]
fn words_kill_and_yank() {
    let out = session(vec![typed("one two three"), vec![ctrl('w')], typed("x\n")]);
    assert!(out.contains("st> one two x\n"), "{out:?}");
    let out = session(vec![
        typed("one two three"),
        vec![alt('b'), ctrl('k'), ctrl('a'), ctrl('y')],
        typed("\n"),
    ]);
    assert!(out.contains("st> threeone two \n"), "{out:?}");
    let out = session(vec![
        typed("aa bb cc"),
        vec![KEY_LEFT | ALT, KEY_LEFT | CTRL, alt('d')],
        typed("\n"),
    ]);
    assert!(out.contains("st> aa  cc\n"), "{out:?}");
    let out = session(vec![typed("ab"), vec![ctrl('t')], typed("\n")]);
    assert!(out.contains("st> ba\n"), "{out:?}");
}

#[test]
fn history_navigation() {
    let out = session(vec![typed("1 + 1\n"), typed("2 + 2\n"), vec![KEY_UP, KEY_UP, KEY_DOWN, KEY_ENTER]]);
    assert_eq!(out.matches("=> 4\n").count(), 2, "{out:?}");
    let out = session(vec![typed("7 + 1\n"), vec![ctrl('p'), KEY_ENTER]]);
    assert_eq!(out.matches("=> 8\n").count(), 2, "{out:?}");
}

#[test]
fn reverse_search() {
    let out = session(vec![
        typed("1 + 1\n"),
        typed("5 + 5\n"),
        vec![ctrl('r')],
        typed("1 +"),
        vec![KEY_ENTER, KEY_ENTER],
    ]);
    assert!(out.contains("(search)`1 +': 1 + 1"), "{out:?}");
    assert_eq!(out.matches("=> 2\n").count(), 2, "{out:?}");
}

#[test]
fn multi_line_input_and_paste() {
    let out = session(vec![typed("[:a | a +\n"), typed("1] value: 2\n")]);
    assert!(out.contains("..  1] value: 2\n=> 3\n"), "{out:?}");
    let mut paste = vec![KEY_PASTE_START];
    paste.extend(typed("1 +\n2"));
    paste.extend([KEY_PASTE_END, KEY_ENTER]);
    let out = session(vec![paste]);
    assert!(out.contains("=> 3\n"), "{out:?}");
}

#[test]
fn completion_of_global_names() {
    let out = session(vec![typed("Transc"), vec![KEY_TAB], typed("\n")]);
    assert!(out.contains("st> Transcript\n"), "{out:?}");
    let out = session(vec![typed("Ordered"), vec![KEY_TAB], typed(" new\n")]);
    assert!(out.contains("st> OrderedCollection new\n"), "{out:?}");
}

#[test]
fn completion_of_messages_and_paths() {
    // messages compris par le receveur, suite d'un message à mots-clés
    let out = session(vec![
        typed("#(1 2 3) inj"),
        vec![KEY_TAB],
        typed("0 i"),
        vec![KEY_TAB],
        typed("[:a :b | a + b]\n"),
    ]);
    assert!(out.contains("st> #(1 2 3) inject: 0 into: [:a :b | a + b]\n"), "{out:?}");
    assert!(out.contains("=> 6\n"), "{out:?}");
    // plusieurs candidats sans début commun : la liste sous la ligne
    let out = session(vec![typed("Dictionary new"), vec![KEY_TAB], typed("\n")]);
    assert!(out.contains("new  new:"), "{out:?}");
    // chemins dans une chaîne
    let mut fs = home_fs(&[("/home/me/notes.txt", "x")]);
    {
        use vm::fs::{Fs, MKDIR, WRITE_FILE};
        fs.call(MKDIR, b"/home/me/src", b"");
        fs.call(WRITE_FILE, b"/home/me/src/main.st", b"x");
    }
    let keys = [
        typed("cd to: '/home/me'\ncat file: 'no"),
        vec![KEY_TAB],
        typed("'\n:load s"),
        vec![KEY_TAB],
        typed("m"),
        vec![KEY_TAB],
        vec![ctrl('u')],
    ]
    .concat();
    let out = home_session(fs, keys);
    assert!(out.contains("cat file: 'notes.txt'\n"), "{out:?}");
    assert!(out.contains(":load src/main.st"), "{out:?}");
}

#[test]
fn utf8_is_edited_by_character() {
    let out = session(vec![typed("é"), vec![KEY_LEFT], typed("x\n")]);
    assert!(out.contains("st> xé\n"), "{out:?}");
    let out = session(vec![typed("aé"), vec![KEY_BACKSPACE], typed("\n")]);
    assert!(out.contains("st> a\n"), "{out:?}");
}

#[test]
fn ctrl_c_cancels_the_line_and_ctrl_d_quits() {
    let out = session(vec![typed("abc"), vec![ctrl('c')], typed("1 + 1\n")]);
    assert!(out.contains("^C") && out.contains("=> 2\n"), "{out:?}");
    let out = strip_ansi(&shell_raw(vec![ctrl('d')]));
    assert!(out.ends_with("st> "), "{out:?}");
}

#[test]
fn key_tester_names_modified_keys() {
    let out = session(vec![
        typed(":keys\n"),
        vec![KEY_UP | CTRL | ALT, 's' as u64 | SUPER, KEY_F1 + 4, ctrl('c')],
    ]);
    assert!(
        out.contains("ctrl+alt+up") && out.contains("super+s") && out.contains("F5"),
        "{out:?}"
    );
}

#[test]
fn commands() {
    let out = strip_ansi(&shell_raw([typed(":help\n"), typed(":quit\n")].concat()));
    assert!(out.contains("Ctrl-R recherche"), "{out:?}");
    assert!(out.ends_with(":quit\n"), "{out:?}");
    let out = session(vec![typed("5\n"), typed(":history\n")]);
    assert!(out.contains("1 5\n"), "{out:?}");
}

#[test]
fn output_is_colored() {
    let mut keys = typed("'hi' size max: 1\nnil foo\n");
    keys.push(ctrl('d'));
    let raw = shell_raw(keys);
    assert!(raw.contains("\x1b[32m'hi'\x1b[0m"), "{raw:?}");
    assert!(raw.contains("\x1b[34mmax:\x1b[0m"), "{raw:?}");
    assert!(raw.contains("\x1b[31mdoesNotUnderstand"), "{raw:?}");
}

fn fs_session(input: &str) -> String {
    let fs = vm::fs::MemFs::new().with_env("HOME", "/home/me");
    let mut keys = typed(input);
    keys.push(ctrl('d'));
    strip_ansi(&shell_with(keys, Some(fs)))
}

#[test]
fn commands_work_and_prompt_shows_cwd() {
    let out = fs_session("mkdir parents: '/home/me/src'\ncd to: '/home/me/src'\npwd\ncd to: '/'\n");
    assert!(out.contains("st:/> "), "{out}");
    assert!(out.contains("st:~/src> "), "{out}");
    assert!(out.contains("=> '/home/me/src'"), "{out}");
}

#[test]
fn ls_prints_a_table() {
    let out = fs_session("mkdir parents: '/d/sub'\ncd to: '/d'\ntouch file: 'a.txt'\nls\nls select: [:f | f isDirectory]\n");
    assert!(out.contains("=> - 0 1970-01-01 00:16 a.txt\nd 0 1970-01-01 00:16 sub\n"), "{out}");
    assert!(out.contains("=> d 0 1970-01-01 00:16 sub\n"), "{out}");
}

#[test]
fn ls_of_an_empty_directory_says_so() {
    let out = fs_session("mkdir parents: '/e'\ncd to: '/e'\nls\nls matching: '*.txt'\nls select: [:f | f isDirectory]\n");
    assert_eq!(out.matches("=> (aucun fichier)").count(), 3, "{out}");
    assert!(!out.contains("OrderedCollection ()"), "{out}");
}

#[test]
fn file_errors_are_reported_and_recoverable() {
    let out = fs_session("cat file: '/nope'\n1 + 2\n");
    assert!(out.contains("Error: /nope: No such file or directory"), "{out}");
    assert!(out.contains("=> 3"), "{out}");
}

#[test]
fn load_evaluates_a_file_silently() {
    let fs = vm::fs::MemFs::new();
    let mut keys = typed("Fs write: '/p.st' with: 'Object subclass: Pt [ x [ ^7 ] ]'\n:load /p.st\nPt new x\n:load /nope.st\n");
    keys.push(ctrl('d'));
    let out = strip_ansi(&shell_with(keys, Some(fs)));
    assert!(out.contains("=> 7"), "{out}");
    assert!(out.contains("/nope.st: No such file or directory"), "{out}");
    assert!(!out.contains("=> nil"), "{out}");
}

#[test]
fn sh_runs_external_commands() {
    let out = fs_session("sh run: 'echo salut'\nsh status\n");
    assert!(out.contains("salut"), "{out}");
    assert!(out.contains("=> 0"), "{out}");
}

#[test]
fn pipes_in_the_shell() {
    let out = fs_session("touch file: '/a.txt'\ntouch file: '/b.log'\nls | (Pipe grep: 'txt') | Pipe count\n");
    assert!(out.contains("=> 1"), "{out}");
}

#[test]
fn run_and_env_in_the_shell() {
    let out = fs_session("run line: 'echo salut'\nrun line: 'false'\nenv at: 'K' put: 'v'\nenv at: 'K'\n");
    // sortie montrée au fil de l'eau, pas répétée par une ligne de résultat
    assert!(out.contains("run line: 'echo salut'\nsalut\n"), "{out}");
    assert!(!out.contains("=> salut"), "{out}");
    assert!(out.contains("[exit 1]"), "{out}");
    assert!(out.contains("=> 'v'"), "{out}");
}

#[test]
fn ls_shows_links_and_stat_details() {
    let out = fs_session("touch file: '/f'\nln target: 'f' link: '/l'\nls\nstat file: '/f'\n");
    assert!(out.contains("l 0 1970-01-01 00:16 l -> f"), "{out}");
    assert!(out.contains("Mode:     rw-r--r-- (644)"), "{out}");
}

fn home_fs(files: &[(&str, &str)]) -> vm::fs::MemFs {
    use vm::fs::{Fs, MKDIR, WRITE_FILE};
    let mut fs = vm::fs::MemFs::new().with_env("HOME", "/home/me");
    fs.call(MKDIR, b"/home", b"");
    fs.call(MKDIR, b"/home/me", b"");
    for (p, c) in files {
        fs.call(WRITE_FILE, p.as_bytes(), c.as_bytes());
    }
    fs
}

fn home_session(fs: vm::fs::MemFs, input: Vec<u64>) -> String {
    let mut keys = input;
    keys.push(ctrl('d'));
    strip_ansi(&shell_with(keys, Some(fs)))
}

#[test]
fn history_is_loaded_saved_and_multiline_entries_survive() {
    let fs = home_fs(&[("/home/me/.st_history", "3 + 4\n[ 1 +\\n 2 ]\n")]);
    let mut keys = vec![ctrl('p'), ctrl('p')];
    keys.extend(typed("\n"));
    keys.extend(typed("5 + 5\nFs read: '/home/me/.st_history'\n"));
    let out = home_session(fs, keys);
    assert!(out.contains("=> 3"), "{out}");
    assert!(out.contains("5 + 5"), "{out}");
}

#[test]
fn startup_file_is_loaded_silently() {
    let fs = home_fs(&[("/home/me/.strc", "Eval [ alias name: 'answer' is: [40 + 2] ]")]);
    let out = home_session(fs, typed("answer\nalias\n"));
    assert!(out.contains("=> 42"), "{out}");
    assert!(out.contains("answer"), "{out}");
    assert!(!out.contains("=> nil"), "{out}");
}

#[test]
fn ctrl_c_interrupts_a_running_evaluation() {
    let mut keys = typed("[true] whileTrue: [3 + 4]\n");
    keys.push(ctrl('c'));
    keys.extend(typed("1 + 1\n"));
    let out = home_session(vm::fs::MemFs::new(), keys);
    assert!(out.contains("^C Interrupted"), "{out:?}");
    assert!(out.contains("=> 2\n"), "{out:?}");
    let mut keys = typed("1 to: 100000000 do: [:i | i printString size]\n");
    keys.push(ctrl('c'));
    keys.extend(typed("7 * 6\n"));
    let out = home_session(vm::fs::MemFs::new(), keys);
    assert!(out.contains("^C Interrupted") && out.contains("=> 42"), "{out:?}");
}

#[test]
fn program_output_is_streamed_and_survives_ctrl_c() {
    // `follow` (MemFs) écrit sa ligne puis tourne jusqu'au KILL, comme `tail -f` : la ligne est à
    // l'écran avant Ctrl-C (tapé bien plus tard, en temps virtuel), qui arrête le programme et rend
    // le prompt ; sans l'écho, la sortie capturée était perdue avec le programme
    let now = typed("run line: 'follow ligne du journal'\n");
    let mut later = vec![ctrl('c')];
    later.extend(typed("6 * 7\n"));
    later.push(ctrl('d'));
    let out = strip_ansi(&shell_timed(now, vec![(4_500_000, later)], |_| {}));
    assert!(
        out.contains("'follow ligne du journal'\nligne du journal\n^C Interrupted"),
        "{out:?}"
    );
    assert!(out.contains("^C Interrupted") && out.contains("=> 42"), "{out:?}");
    // Fs echoing: false : capture en entier, montrée par la ligne de résultat
    let out = fs_session("Fs echoing: false\nrun line: 'echo salut'\n");
    assert!(out.contains("=> salut\n"), "{out}");
}

#[test]
fn ctrl_c_is_a_user_interrupt_that_code_can_catch() {
    // une session par Ctrl-C : la touche est cherchée dans toutes les touches déjà injectées
    let mut keys = typed("[[true] whileTrue: []] on: UserInterrupt do: [:e | 99]\n");
    keys.push(ctrl('c'));
    let out = home_session(vm::fs::MemFs::new(), keys);
    assert!(out.contains("=> 99") && !out.contains("Interrupted"), "{out:?}");
    // `on: Error do:` ne l'attrape pas : interruption puis retour au prompt
    let mut keys = typed("[[true] whileTrue: []] on: Error do: [:e | 1]\n");
    keys.push(ctrl('c'));
    keys.extend(typed("6 * 7\n"));
    let out = home_session(vm::fs::MemFs::new(), keys);
    assert!(out.contains("^C Interrupted") && out.contains("=> 42"), "{out:?}");
}

#[test]
fn background_processes_run_while_the_repl_waits_for_a_key() {
    // la saisie suivante n'arrive qu'à t = 4,5 s (horloge virtuelle ; taper et évaluer la première
    // ligne en consomme environ 3) : pendant que le REPL attend, le processus de fond (priorité 3) tourne
    let now = typed("N := 0. [[true] whileTrue: [N := N + 1]] forkAt: 3. 0\n");
    let mut later = typed("N > 100\n");
    later.push(ctrl('d'));
    let out = shell_timed(now, vec![(4_500_000, later)], |_| {});
    assert!(out.contains("=> true"), "{out:?}");
}

#[test]
fn delays_expire_and_signals_are_handled_while_everyone_waits() {
    // tout le monde dort : le Delay (500 ms) expire avant l'arrivée des touches (6 s), et un SIGINT
    // reçu pendant l'attente de la saisie est traité sans quitter le REPL
    let now = typed("D := 0. [(Delay forMilliseconds: 500) wait. D := 1] fork. 0\n");
    let mut later = typed("D + 41\n");
    later.push(ctrl('d'));
    let out = shell_timed(now, vec![(6_000_000, later)], |vm| vm.raise(2).unwrap());
    assert!(out.contains("^C Interrupted"), "{out:?}");
    assert!(out.contains("=> 42"), "{out:?}");
}

#[test]
fn sigterm_unwinds_and_stops_the_repl() {
    let keys = typed("[Smalltalk raiseSignal: Signal term. [true] whileTrue: []] ensure: [Transcript showCr: 'bye']\n3 + 4\n");
    let out = home_session(vm::fs::MemFs::new(), keys);
    assert!(out.contains("bye"), "{out:?}");
    assert!(!out.contains("=> 7"), "{out:?}");
}

#[test]
fn finished_jobs_are_reported_before_the_next_prompt() {
    let out = home_session(vm::fs::MemFs::new(), typed("run background: 'echo hi'\njobs\n"));
    assert!(out.contains("[1] done  echo hi"), "{out:?}");
    assert_eq!(out.matches("[1] done  echo hi").count(), 3, "{out:?}");
}

#[test]
fn silent_successful_runs_print_no_result_line() {
    let out = home_session(vm::fs::MemFs::new(), typed("run tty: 'true'\nrun line: 'false'\n"));
    assert_eq!(out.matches("=> ").count(), 1, "{out:?}");
    assert!(out.contains("[exit 1]"), "{out:?}");
}

#[test]
fn mouse_events_reach_smalltalk_and_are_ignored_by_the_line_editor() {
    let click = mouse_event(MOUSE_LEFT, MOUSE_PRESS, 4, 2, 0);
    let out = session(vec![
        typed("1 +"),
        vec![click, mouse_event(MOUSE_WHEEL_UP, MOUSE_PRESS, 0, 0, 0)],
        typed(" 2\n"),
    ]);
    assert!(out.contains("st> 1 + 2\n=> 3\n"), "{out:?}");
    let out = session(vec![
        typed(":keys\n"),
        vec![mouse_event(MOUSE_RIGHT, MOUSE_DRAG, 299, 119, CTRL), ctrl('c')],
    ]);
    assert!(out.contains("ctrl+mouse-right-drag@299,119"), "{out:?}");
}

#[test]
fn compiler_and_reflection_from_the_repl() {
    let out = session(vec![
        typed("Compiler evaluate: '6 * 7'\n"),
        typed("Object subclass: #Foo\n"),
        typed("Foo compile: 'bar [ ^1 + 1 ]'\n"),
        typed("Foo new bar\n"),
        typed("Foo sourceCodeAt: #bar\n"),
        typed("Compiler evaluate: '1 +'\n"),
        typed("3\n"),
    ]);
    assert!(out.contains("=> 42\n"), "{out:?}");
    assert!(out.contains("=> Foo>>bar\n") && out.contains("=> 2\n"), "{out:?}");
    assert!(out.contains("=> 'bar [ ^1 + 1 ]'\n"), "{out:?}");
    assert!(
        out.contains("Error: line 1: expression expected") && out.contains("=> 3\n"),
        "{out:?}"
    );
}

#[test]
fn code_written_in_a_session_is_replayed_in_the_next_one() {
    // session 1 : une classe tapée au REPL, une méthode compilée, une supprimée ; le journal est affiché
    let keys = typed(concat!(
        "Object subclass: Acc [ | n | n [ ^n ifNil: [0] ] add: k [ n := self n + k ] ]\n",
        "Acc compile: 'twice [ ^self n * 2 ]'\n",
        "Acc compile: 'gone [ ^1 ]'\n",
        "Acc removeSelector: #gone\n",
        "Transcript show: '<<', '<', ChangeLog contents, '>>', '>'. 0\n"
    ));
    let out = home_session(home_fs(&[]), keys);
    // marqueurs assemblés à l'exécution : absents de l'écho de la ligne tapée
    let log = &out[out.find("<<<").unwrap() + 3..out.find(">>>").unwrap()];
    assert!(
        log.contains("Changes defineClass: 'Acc'") && log.contains("twice") && log.contains("Changes removeSelector: #gone from: 'Acc'"),
        "{log}"
    );
    // le journal n'est fait que de commandes
    assert!(
        log.lines()
            .filter(|l| !l.trim().is_empty())
            .all(|l| l.starts_with("Eval [ Changes ")),
        "{log}"
    );
    // session 2 : le journal est rejoué au démarrage
    let fs = home_fs(&[("/home/me/.st_changes", log)]);
    let out = home_session(
        fs,
        typed("(Acc new add: 5; add: 2; yourself) twice\n(Acc includesSelector: #gone)\n"),
    );
    assert!(out.contains("=> 14"), "{out}");
    assert!(out.contains("=> false"), "{out}");
}

#[test]
fn pipes_with_the_arrow_operator_at_the_prompt() {
    // ==> envoie le message suivant au résultat ; les étapes sont des messages ordinaires
    let out = session(vec![
        typed("#(3 1 2) ==> sortBy: [:x | x] ==> first: 2\n"),
        typed("'a\nerror 1\nerror 2' ==> grep: 'error' ==> count\n"),
        typed("3 ==>\n"),
        typed("7\n"),
    ]);
    assert!(out.contains("=> OrderedCollection (1 2 )\n"), "{out:?}");
    assert!(out.contains("=> 2\n"), "{out:?}");
    assert!(out.contains("message expected after ==>"), "{out:?}");
    assert!(out.contains("=> 7\n"), "{out:?}");
}

#[test]
fn repl_file_names_are_terminal_hyperlinks() {
    // ls au REPL : chaque nom est un lien file:// (OSC 8) ; ST_HYPERLINKS=0 les coupe
    let fs = || vm::fs::MemFs::new().with_env("HOME", "/home");
    let mut keys = typed("Fs mkdir: '/d'. Fs write: '/d/a b.txt' with: 'x'. 1\nls of: '/d'\n");
    keys.push(ctrl('d'));
    let out = shell_with(keys.clone(), Some(fs()));
    assert!(out.contains("\x1b]8;;file:///d/a%20b.txt\x1b\\a b.txt\x1b]8;;\x1b\\"), "{out:?}");
    assert!(strip_ansi(&out).contains("a b.txt"), "{out:?}");
    let out = shell_with(keys, Some(fs().with_env("ST_HYPERLINKS", "0")));
    assert!(!out.contains("\x1b]8;;"), "{out:?}");
}

#[test]
fn repl_results_are_numbered_blocks() {
    // chaque résultat est un bloc : [n] => …, réutilisable par _n et out at: n
    let mut keys = typed("3 + 4\n_1 * 2\n(out at: 2) + 1\nout\n");
    keys.push(ctrl('d'));
    let out = strip_ansi_only(&shell_raw(keys));
    assert!(out.contains("[1] => 7\n"), "{out:?}");
    assert!(out.contains("[2] => 14\n"), "{out:?}");
    assert!(out.contains("[3] => 15\n"), "{out:?}");
    assert!(out.contains("[1] ✓") && out.contains("  3 + 4"), "{out:?}");
}

#[test]
fn repl_non_local_returns_end_the_line_with_their_value() {
    // le ^ d'un bloc termine l'instruction avec sa valeur (comme un ^ du niveau principal), aussi à
    // travers ensure: (le contexte de base rend la valeur)
    let mut keys = typed("#(1 2 3) do: [:e | e = 2 ifTrue: [^e * 10]]\n[[^5] value] ensure: [Transcript showCr: 'ens']\n");
    keys.push(ctrl('d'));
    let out = strip_ansi_only(&shell_raw(keys));
    assert!(out.contains("[1] => 20\n"), "{out:?}");
    assert!(out.contains("\nens\n[2] => 5\n"), "{out:?}");
}

#[test]
fn repl_long_results_are_truncated() {
    // au plus 100 lignes, puis une note ; out show: n affiche tout
    let mut keys =
        typed("(1 to: 150) inject: '' into: [:a :i | a , 'L' , i printString , (String with: (Character value: 10))]\nout show: 1\n");
    keys.push(ctrl('d'));
    let out = strip_ansi_only(&shell_raw(keys));
    let note = out
        .find("L100\n… 51 lignes de plus : out show: 1 (tout), _1 (l'objet)")
        .expect(&out);
    assert!(!out[..note].contains("L101"), "{out:?}");
    assert!(out[note..].contains("L101\nL102") && out[note..].contains("L150"), "{out:?}");
}

#[test]
fn repl_large_file_lists_are_previewed_without_formatting_everything() {
    use vm::fs::Fs;
    // 250 fichiers (et le répertoire) : 100 lignes du tableau, puis la note avec le reste (compté
    // sur la collection : seuls les éléments affichés sont formatés)
    let mut files: Vec<(String, String)> = Vec::new();
    for i in 0..250 {
        files.push((format!("/home/me/big/f{i:03}.txt"), "x".to_string()));
    }
    let refs: Vec<(&str, &str)> = files.iter().map(|(a, b)| (a.as_str(), b.as_str())).collect();
    let mut fs = home_fs(&[]);
    fs.call(vm::fs::MKDIR, b"/home/me/big", b"");
    for (p, c) in &refs {
        fs.call(vm::fs::WRITE_FILE, p.as_bytes(), c.as_bytes());
    }
    let out = strip_ansi_only(&home_session(fs, typed("find from: '/home/me/big'\n")));
    let note = out.find("… 151 lignes de plus : out show: 1 (tout), _1 (l'objet)").expect(&out);
    assert!(out[..note].contains("f098.txt") && !out[..note].contains("f099.txt"), "{out:?}");
}

#[test]
fn repl_lines_ending_with_ampersand_run_in_the_background() {
    // le prompt revient tout de suite ; le résultat est annoncé avant le prompt suivant
    let now = typed("(Delay forMilliseconds: 500) wait. 42 &\n");
    let mut later = typed("1 + 1\n");
    later.push(ctrl('d'));
    let out = shell_timed(now, vec![(3_000_000, later)], |_| {});
    let launched = out.find("[1] en arrière-plan : (Delay forMilliseconds: 500) wait. 42").expect(&out);
    let reported = out.find("[1] ✓").expect(&out);
    assert!(launched < reported, "{out:?}");
    assert!(out[reported..].contains("=> 42"), "{out:?}");
    assert!(out.contains("=> 2"), "{out:?}");
    // out kill: n interrompt un bloc d'arrière-plan
    let now = typed("Semaphore new wait &\n");
    let mut later = typed("out kill: 1\n1\n");
    later.push(ctrl('d'));
    let out = shell_timed(now, vec![(3_000_000, later)], |_| {});
    assert!(out.contains("[1] ■") && out.contains("Interrompu"), "{out:?}");
}

#[test]
fn repl_runs_external_commands() {
    // !…! lance le programme (sortie au fil de l'eau, pas répétée) ; @{…} passe des valeurs ; un
    // échec arrête la ligne ; le bloc garde la ligne tapée
    let out = home_session(
        home_fs(&[]),
        typed("!echo un   deux!\nx := 'a b'\n!echo @{x}!. 7\n!false!. 8\nout\n"),
    );
    assert!(out.contains("!echo un   deux!\nun deux\n"), "{out:?}");
    assert!(!out.contains("=> un deux"), "{out:?}");
    assert!(out.contains("a b\n=> 7"), "{out:?}");
    assert!(out.contains("false : statut 1") && !out.contains("=> 8"), "{out:?}");
    // la liste des blocs montre les lignes tapées, pas leur réécriture
    assert!(out.contains("!echo @{x}!. 7"), "{out:?}");
    assert!(!out.contains("ExternalCommand parts:"), "{out:?}");
    // résultat réutilisable : la sortie, sans la relancer
    let out = home_session(home_fs(&[]), typed("!echo a! output size\n!echo b! ==> count\n"));
    assert!(out.contains("=> 2\n") && out.contains("=> 1\n"), "{out:?}");
}

#[test]
fn repl_external_commands_continue_until_closed() {
    // un ! non fermé passe en saisie sur plusieurs lignes ; une apostrophe du shell ne fait pas
    // attendre la suite (elle n'est pas fermée : erreur au lancement) ; @{…} pour une apostrophe
    let out = home_session(home_fs(&[]), typed("!echo a\nb!\n!echo it's!\n!echo @{'it''s'}!\n"));
    assert!(out.contains("a b\n"), "{out:?}");
    assert!(out.contains("apostrophe non fermée dans la commande"), "{out:?}");
    assert!(out.contains("it's\n"), "{out:?}");
}

#[test]
fn repl_external_commands_run_in_the_background() {
    let now = typed("!echo fond! &\n");
    let mut later = typed("1 + 1\n");
    later.push(ctrl('d'));
    let out = shell_timed(now, vec![(3_000_000, later)], |_| {});
    assert!(out.contains("[1] en arrière-plan : !echo fond!"), "{out:?}");
    assert!(out.contains("fond"), "{out:?}");
    assert!(out.contains("=> 2"), "{out:?}");
}

#[test]
fn ctrl_c_interrupts_an_external_command() {
    // sleep (MemFs) ne finit qu'à son arrêt : Ctrl-C l'arrête et rend le prompt ; la ligne s'arrête
    let mut keys = typed("!sleep 100!. 5\n");
    keys.push(ctrl('c'));
    keys.extend(typed("6 * 7\n"));
    let out = home_session(home_fs(&[]), keys);
    assert!(out.contains("^C Interrupted"), "{out:?}");
    assert!(!out.contains("=> 5"), "{out:?}");
    assert!(out.contains("=> 42"), "{out:?}");
}

#[test]
fn repl_colors_external_commands_and_completes_programs() {
    // la commande en cyan pendant la saisie ; Tab complète un programme du PATH puis un chemin
    let fs = home_fs(&[("/home/me/gitx", ""), ("/home/me/notes.txt", "")]);
    let mut keys = typed("env at: 'PATH' put: '/home/me'\n!gi");
    keys.push(KEY_TAB);
    keys.extend(typed(" /home/me/no"));
    keys.push(KEY_TAB);
    keys.extend(typed("!\n"));
    keys.push(ctrl('d'));
    let raw = shell_with(keys, Some(fs));
    assert!(raw.contains("\x1b[36m!gitx /home/me/notes.txt!"), "{raw:?}");
    let out = strip_ansi(&raw);
    assert!(out.contains("!gitx /home/me/notes.txt!"), "{out:?}");
    // gitx est dans le PATH mais MemFs ne sait pas le lancer : erreur du système
    assert!(out.contains("gitx: No such file or directory"), "{out:?}");
}
