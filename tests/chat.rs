//! Discussion de bout en bout avec le vrai réseau : un serveur `st` sans interface
//! (st --chat-server, TLS réel, certificat créé au démarrage) et des clients `st` (scripts)
//! sur 127.0.0.1 ; server key trusted on first use and remembered (TlsKnownHosts), a changed key
//! refused, the former pin store migrated, comptes, messages.

use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

struct Server(Child);

impl Drop for Server {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn st() -> &'static str {
    env!("CARGO_BIN_EXE_st")
}

fn tempdir(name: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("vm-chat-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).unwrap();
    d
}

/// Lance le serveur et attend son fichier `ready` : (serveur, port, certificate fingerprint, key
/// pin).
fn start_server(home: &Path) -> (Server, u16, String, String) {
    let dir = home.join("srv");
    let child = Command::new(st())
        .args(["--no-extensions", "--chat-server"])
        .env("HOME", home)
        .env("ST_CHAT_DIR", &dir)
        .env("ST_CHAT_HOST", "127.0.0.1")
        .env("ST_CHAT_PORT", "0")
        .env("ST_CHAT_ACCOUNTS", "alice:secret1 bob:secret2")
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let server = Server(child);
    let ready = dir.join("ready");
    let start = Instant::now();
    while !ready.exists() {
        assert!(start.elapsed() < Duration::from_secs(60), "serveur pas prêt");
        std::thread::sleep(Duration::from_millis(50));
    }
    std::thread::sleep(Duration::from_millis(50));
    let line = std::fs::read_to_string(&ready).unwrap();
    let mut it = line.split_whitespace();
    let port = it.next().unwrap().parse().unwrap();
    let fp = it.next().unwrap().to_string();
    let spki = it.next().unwrap().to_string();
    (server, port, fp, spki)
}

/// Exécute un script client (st) et rend sa sortie.
fn client(home: &Path, script: &str) -> String {
    std::fs::create_dir_all(home).unwrap();
    let file = home.join(format!("client-{}.st", script.len()));
    std::fs::write(&file, script).unwrap();
    let out = Command::new(st())
        .args(["--no-extensions", file.to_str().unwrap()])
        .env("HOME", home)
        .output()
        .unwrap();
    String::from_utf8_lossy(&out.stdout).into_owned() + &String::from_utf8_lossy(&out.stderr)
}

fn script(port: u16, spki: &str, nick: &str, pw: &str, body: &str) -> String {
    format!(
        "Eval [
  | c until |
  until := [:cond | | n | n := 0. [cond value or: [n > 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. cond value].
  c := (ChatClient host: '127.0.0.1' port: {port} nick: '{nick}' password: '{pw}') reconnect: false; yourself.
  c trust: [:pin | pin = '{spki}'].
  c connect.
  (until value: [c isConnected or: [c state == #refused]]) ifFalse: [Transcript showCr: 'TIMEOUT ' , c state printString].
  Transcript showCr: 'STATE ' , c state printString , ' ' , (c lastError ifNil: ['-']).
  {body}
  c disconnect
]
"
    )
}

#[test]
fn two_st_processes_chat_over_real_tls() {
    let home = tempdir("e2e");
    let (_server, port, fp, spki) = start_server(&home);
    assert_eq!(fp.len(), 64);
    assert_eq!(spki.len(), 64);
    // alice : accepts the server key (remembered then), poste dans #general
    let out = client(
        &home,
        &script(
            port,
            &spki,
            "alice",
            "secret1",
            &format!(
                "c post: 'bonjour de alice' to: '#general'.
  (until value: [(c conversation: '#general') messages notEmpty]) printNl.
  Transcript showCr: 'FP ' , ((ChatClient knownHosts pinFor: '127.0.0.1:{port}') = c spkiPin) printString , ' ' , (c fingerprint = '{fp}') printString."
            ),
        ),
    );
    assert!(out.contains("STATE #connected"), "{out}");
    assert!(out.contains("FP true true"), "{out}");
    // bob : lit l'historique, voit le message d'alice
    let out = client(
        &home,
        &script(
            port,
            &spki,
            "bob",
            "secret2",
            "(until value: [(c conversation: '#general') messages notEmpty]) printNl.
  Transcript showCr: 'MSG ' , (c conversation: '#general') messages last author , ': ' , (c conversation: '#general') messages last text.",
        ),
    );
    assert!(out.contains("MSG alice: bonjour de alice"), "{out}");
    // mauvais mot de passe : refusé
    let out = client(&home, &script(port, &spki, "bob", "faux", ""));
    assert!(out.contains("STATE #refused bad nick or password"), "{out}");
    // another key remembered for this name (another server): refused with the reason, even if
    // the trust block would accept the key
    let known = home.join(".st/chat/known_hosts");
    std::fs::write(&known, format!("127.0.0.1:{port} {}\n", "0".repeat(64))).unwrap();
    let out = client(&home, &script(port, &spki, "bob", "secret2", ""));
    assert!(out.contains("STATE #refused server key changed"), "{out}");
    // the former store (certificate fingerprints) of another user, migrated at the first
    // connection: no question (the trust block refuses everything), the key is remembered, the
    // old file is kept
    let home2 = home.join("old");
    let old = home2.join(".st/chat/known_servers");
    std::fs::create_dir_all(old.parent().unwrap()).unwrap();
    std::fs::write(&old, format!("127.0.0.1:{port} {fp}\n")).unwrap();
    let out = client(&home2, &script(port, &"-".repeat(64), "bob", "secret2", ""));
    assert!(out.contains("STATE #connected"), "{out}");
    let migrated = std::fs::read_to_string(home2.join(".st/chat/known_hosts")).unwrap();
    assert_eq!(migrated, format!("127.0.0.1:{port} {spki}\n"));
    assert!(old.exists());
    let _ = std::fs::remove_dir_all(&home);
}
