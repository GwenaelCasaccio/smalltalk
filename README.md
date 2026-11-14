# VM à pile, Lisp bas niveau et Smalltalk-80

Un système complet construit couche par couche, en partant d'une simple machine virtuelle à pile écrite en Rust :

```
┌──────────────────────────────────────────────────────────────────────┐
│ Bureau texte, outils (Workspace, Browser, éditeur, shell, débogueur, │
│ plans, agenda, discussion TLS…)                         st/kernel/*.st│
├──────────────────────────────────────────────────────────────────────┤
│ Noyau Smalltalk : classes, collections, flux, processus, exceptions, │
│ fichiers, réseau, conteneurs isolés                     st/kernel/*.st│
├──────────────────────────────────────────────────────────────────────┤
│ Runtime Smalltalk-80 écrit en Lisp : interpréteur de bytecodes, GC   │
│ copiant, primitives, compilateur Smalltalk auto-hébergé     st/*.lisp │
├──────────────────────────────────────────────────────────────────────┤
│ Lisp bas niveau (un seul type : le mot de 64 bits), optimiseur       │
│                                                            src/lang/ │
├──────────────────────────────────────────────────────────────────────┤
│ VM à pile en Rust : mémoire linéaire, appels, interruptions, signaux,│
│ terminal, fichiers, programmes, sockets TLS              src/*.rs    │
└──────────────────────────────────────────────────────────────────────┘
```

La VM ne connaît ni objets ni Smalltalk : tout ce qui est au-dessus du Lisp (interpréteur, GC, compilateur, bureau) est écrit dans les langages du projet lui-même. Le Smalltalk est donc **doublement interprété**.

## Prérequis et compilation

- Rust stable récent (edition 2024), Linux ou macOS.
- Dépendances : `memmap2`, `libc`, et pour le réseau `rustls`, `ring`, `rcgen`.

```sh
cargo build --release
```

Les binaires sont dans `target/release/` : `vm` (démo), `lisp` et `st`. `st` embarque son runtime et son noyau : il peut être copié n'importe où.

Des archives prêtes à l'emploi (Linux x86_64 et aarch64, macOS arm64) sont publiées pour chaque étiquette `v*` (voir [Intégration continue](#intégration-continue)).

## Démarrage rapide

### La démo de la VM

```sh
cargo run --release          # factorielle de 10, assemblée avec le builder Rust → 3628800
```

### Le Lisp

```lisp
; fact.lisp
(define (fact n)
  (if (<= n 1) 1 (* n (fact (- n 1)))))
(print (fact 20))
```

```sh
cargo run --release --bin lisp -- fact.lisp     # 2432902008176640000
cargo run --release --bin lisp -- --disasm fact.lisp   # code de la VM généré
```

Options : `--heap N`, `--stack N`, `--no-prelude`, `--disasm`, `--trace`, `--profile`.

### Le Smalltalk

Les fichiers utilisent la syntaxe de classes de GNU Smalltalk :

```smalltalk
"hello.st"
Object subclass: Animal [
  | name |
  Animal class >> named: aString [ ^self new setName: aString ]
  setName: aString [ name := aString ]
  speak [ ^name , ' fait du bruit' ]
]
Animal subclass: Chat [
  speak [ ^name , ' miaule' ]
]
Eval [
  (Chat named: 'Tom') speak displayNl.
  ((1 to: 10) inject: 0 into: [:a :b | a + b]) printNl.
  (#(3 1 2) asOrderedCollection sort: [:a :b | a > b]) printNl
]
```

```sh
st hello.st
# Tom miaule
# 55
# OrderedCollection (3 2 1 )
```

(`st` = `cargo run --release --bin st --`.) Codes de sortie : 0 succès, 1 erreur d'usage ou de compilation, 2 erreur d'exécution (message et pile d'appels sur la sortie).

Le premier lancement charge le noyau depuis ses sources (≈ 2 s) et le garde dans une **image** (`~/.st/images`, ≈ 30 Mo) : les lancements suivants démarrent en ≈ 0,1 s. Après le démarrage, les sources sont compilées par le **compilateur écrit en Smalltalk** (`st/kernel/84-st*.st`), qui produit exactement les mêmes méthodes que celui du runtime en Lisp ; les fichiers chargés sont gardés compilés dans `~/.st/cache`. Options : `--compiler lisp` (compilateur du runtime, ≈ 100 fois plus rapide), `--no-image`, `--rebuild-image`, `--bootstrap smalltalk` (noyau recompilé par le compilateur Smalltalk). `st --help` les détaille.

### Le shell interactif

```sh
st -i
```

Un REPL Smalltalk avec édition de ligne (historique persistant, Ctrl-R, complétion, coloration), multi-ligne automatique, et des commandes de shell sous forme d'objets :

```smalltalk
ls
cd to: 'src'
grep grep: 'TODO' inAll: '.'
cat file: 'app.log' ==> grep: 'error' ==> count
ls ==> where: [:f | f size > 1000] ==> sortBy: [:f | f size] ==> last: 5
run line: 'git status'
run background: 'make'          "→ un Job"
(Delay forSeconds: 5) wait &    "ligne finie par & : en arrière-plan"
out show: 3                      "résultat complet du bloc n° 3 ; _3 = l'objet"
```

Chaque résultat est un bloc numéroté réutilisable (`_n`). `:help` liste les commandes du shell, `ls help` l'aide d'une commande. Ctrl-C interrompt l'évaluation en cours. Au démarrage, `~/.strc` est évalué ; les classes modifiées sont journalisées dans `~/.st_changes` et rejouées.

### Le bureau

```sh
st -i --gui          # ou :gui depuis le REPL
```

Un bureau plein écran dans le terminal, au clavier et à la souris, avec des fenêtres flottantes ou en pavage :

- **Workspace** : Ctrl-D do it, Ctrl-P print it, Ctrl-O inspect it ;
- **Browser** façon navigateur internet : adresse `Foo>>bar`, historique, recherche, journal des modifications ;
- **Inspecteur** et **débogueur** (reprendre, redémarrer un cadre) ;
- **Shell** dont les commandes tournent en arrière-plan et dont les résultats sont cliquables ;
- **éditeur de texte** : coloration, annulation, recherche et remplacement, curseurs multiples, sélection verticale ;
- **Plans** (outlines à la org-mode, en objets) et **agenda** ;
- **Discussion** (client du serveur de chat, voir plus bas).

F1 affiche l'aide, F10 ou Alt-M le menu principal, Ctrl-Q quitte. Un terminal avec le protocole clavier kitty (kitty, WezTerm, Ghostty, iTerm2) donne accès à toutes les combinaisons ; sinon `--no-kitty`.

## Serveur de discussion

Une discussion façon Slack (canaux, messages directs, fils, réactions, modification et suppression, présence, historique), entièrement en Smalltalk, sur un protocole binaire maison (ni HTTP ni JSON). Elle passe par TLS avec épinglage du certificat, et les mots de passe sont stockés côté serveur (PBKDF2).

```sh
ST_CHAT_ACCOUNTS='alice:secret1 bob:secret2' st examples/chat-server.st
```

| Variable | Rôle | Défaut |
|---|---|---|
| `ST_CHAT_DIR` | comptes, canaux, journal, certificat | `~/.st/chat-server` |
| `ST_CHAT_HOST` | adresse d'écoute | `0.0.0.0` |
| `ST_CHAT_PORT` | port (0 = choisi par le système) | `7443` |
| `ST_CHAT_OPEN` | `1` : inscription libre | `0` |
| `ST_CHAT_ACCOUNTS` | comptes à créer s'ils manquent | — |
| `ST_CHAT_PLAIN` | `1` : sans TLS | `0` |

Au démarrage, le fichier `ready` du répertoire contient « port empreinte ». Côté client, il suffit de taper `chat` dans un shell du bureau ou de choisir « Discussion » dans le menu. À la première connexion, le client demande de confirmer l'empreinte du serveur, puis la retient.

## Tests

```sh
cargo test --release                 # tout (unitaires, intégration, Lisp, Smalltalk, bureau, REPL, réseau)
cargo clippy --all-targets -- -D warnings
cargo fmt --all --check
```

| Suite | Contenu |
|---|---|
| `src/**/tests`, `tests/programs.rs` | VM, assembleur |
| `tests/lang.rs`, `tests/golden.rs` | Lisp (`tests/lang/NAME.lisp` + `.out` / `.err`) |
| `tests/smalltalk.rs` | runtime (`tests/st/*.lisp`) et programmes Smalltalk (`tests/stl/*.st` + `.out`/`.txt`/`.err`) |
| `tests/shell.rs`, `tests/tui.rs` | REPL et bureau, touches injectées, horloge virtuelle |
| `tests/bootstrap.rs`, `tests/extensions.rs`, `tests/chat.rs`, `tests/signals.rs`, `tests/image.rs` | vrai binaire `st` : bootstrap du noyau, extensions, chat TLS entre processus, signaux POSIX, image sur disque |

Les tests Smalltalk utilisent un système de fichiers simulé (`MemFs`). Un seul programme : `STL_ONLY=nom cargo test --release --test smalltalk smalltalk_programs` ; `STL_BLESS=1` enregistre la sortie obtenue. `STL_COMPILER=smalltalk` fait passer les programmes, le REPL et le bureau des tests par le compilateur écrit en Smalltalk (mêmes résultats attendus).

## Performances

Les bancs (`bench/*.st`) comptent les **instructions de la VM** par unité de travail. La mesure est déterministe ; la VM exécute environ 100 millions d'instructions par seconde.

```sh
./bench/run.sh [nom...]       # mesure
./bench/check.sh              # comparaison à bench/baseline.txt (échec au-delà de 3 %)
./bench/check.sh --update     # nouvelle référence
st --profile prog.st          # instructions par fonction du runtime (stderr)
lisp --profile prog.lisp
```

## Intégration continue

`.github/workflows/` contient trois workflows.

- **`ci.yml`** :
  - formatage et clippy ;
  - build et tests en release sur Linux et macOS ;
  - bancs comparés à la référence.
- **`audit.yml`** : `cargo deny` (vulnérabilités RustSec, licences, sources), chaque semaine et à chaque changement de dépendances.
- **`release.yml`** : une étiquette `v*` produit les archives `tar.gz` et leurs `SHA256SUMS`, attachées à une release GitHub.

```sh
git tag v0.1.0 && git push origin v0.1.0
```

Dependabot propose les mises à jour des crates et des actions.

## Organisation du dépôt

```
src/            VM (vm.rs, memory.rs, instr.rs, asm.rs, term.rs, signal.rs, fs.rs, net.rs…)
src/lang/       compilateur Lisp (lexer, reader, analyze, opt, codegen, stdlib.lisp)
src/bin/        CLI lisp et st
st/*.lisp       runtime Smalltalk (objets, GC, bytecodes, interpréteur, primitives, parser,
                générateur de code, chargeur, ordonnanceur, conteneurs…)
st/kernel/*.st  noyau Smalltalk et outils du bureau, chargés par ordre alphabétique
examples/       serveur de discussion
bench/          bancs d'essai et référence
tests/          tests d'intégration
build.rs        embarque st/*.lisp et st/kernel/*.st dans le binaire st
```

## Documentation

[`AGENTS.md`](AGENTS.md) est la référence détaillée. Elle couvre :
- le jeu d'instructions et la convention d'appel ;
- le Lisp ;
- les conventions du runtime (GC, valeurs taguées, primitives) ;
- chaque partie du noyau et du bureau ;
- les choix de conception et les limites connues.

Limites principales :
- pas de retour non local (`^` seulement dans une méthode ou un bloc inliné) ;
- pas de grands entiers ni de flottants ;
- pas d'image sur disque : le noyau est rechargé à chaque démarrage, en moins d'une seconde.
