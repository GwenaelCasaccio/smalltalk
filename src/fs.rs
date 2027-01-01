//! Accès au système de fichiers et aux processus, vu par la VM via l'instruction `Sys`.
//!
//! `Sys` dépile `op l2 p2 l1 p1` (`op` au sommet) : `(p1, l1)` et `(p2, l2)` sont deux zones d'octets de
//! la mémoire de la VM (chemin, contenu…) et le résultat est un statut signé (`-errno` en cas d'erreur).
//! Les résultats de longueur variable sont gardés par la VM : `LEN` donne leur taille et `FETCH`
//! (`p1` = tampon, `l1` = capacité) les copie en mémoire.

use crate::sys::prelude::*;

use crate::sys::{Condvar, Mutex};
use alloc::collections::{BTreeMap, BTreeSet};
use alloc::sync::Arc;
use core::sync::atomic::{AtomicU64, Ordering};
use core::time::Duration;
#[cfg(not(target_os = "none"))]
use std::sync::mpsc;

mod testbed;
pub use testbed::{Digest, pattern_bytes};

pub const CWD: u64 = 1;
pub const CHDIR: u64 = 2;
/// 0 = fichier, 1 = répertoire.
pub const STAT_KIND: u64 = 3;
pub const STAT_SIZE: u64 = 4;
/// Secondes depuis l'epoch.
pub const STAT_MTIME: u64 = 5;
/// Noms des entrées triés, chacun suivi d'un octet 0.
pub const READDIR: u64 = 6;
pub const MKDIR: u64 = 7;
pub const UNLINK: u64 = 8;
pub const RMDIR: u64 = 9;
/// `p1` = ancien chemin, `p2` = nouveau.
pub const RENAME: u64 = 10;
pub const READ_FILE: u64 = 11;
/// `p1` = chemin, `p2` = contenu (le fichier est créé ou tronqué).
pub const WRITE_FILE: u64 = 12;
pub const APPEND_FILE: u64 = 13;
/// Exécute la commande `p1` par `sh -c` (stdin fermé, stderr fusionné) ; statut = code de sortie, résultat = sortie.
pub const RUN: u64 = 14;
pub const GETENV: u64 = 15;
/// Comme `STAT_KIND` sans suivre les liens symboliques : 2 = lien symbolique.
pub const LSTAT_KIND: u64 = 16;
/// Définit la variable `p1` à la valeur `p2` (vue des processus lancés ensuite).
pub const SETENV: u64 = 17;
pub const UNSETENV: u64 = 18;
/// Toutes les variables : `NOM=valeur\0` triées par nom.
pub const ENVLIST: u64 = 19;
/// Traitées par la VM elle-même.
pub const LEN: u64 = 20;
pub const FETCH: u64 = 21;
/// Lance un programme sans shell : `p1` = arguments terminés chacun par `\0` (le premier est le programme,
/// cherché dans PATH), `p2` = stdin ; stderr fusionné ; statut = code de sortie, résultat = sortie.
/// Programme introuvable : `-ENOENT`.
pub const EXEC: u64 = 22;
/// Droits (bits 0o7777) en suivant les liens.
pub const STAT_MODE: u64 = 23;
/// Change les droits de `p1` ; `p2` = nombre en décimal.
pub const CHMOD: u64 = 24;
/// Met la date de modification de `p1` à maintenant ; crée le fichier vide s'il n'existe pas.
pub const TOUCH: u64 = 25;
/// Crée le lien symbolique `p2` qui pointe vers `p1`.
pub const SYMLINK: u64 = 26;
pub const READLINK: u64 = 27;
/// `propriétaire groupe` (texte séparé par une espace).
pub const STAT_OWNER: u64 = 28;
/// `total libre` en octets pour le volume qui contient `p1` (texte séparé par une espace).
pub const DISK: u64 = 29;
/// Comme `EXEC` mais le programme hérite du terminal (stdin/stdout/stderr) : programmes interactifs.
/// La VM libère le terminal pendant l'appel (voir `Io::suspend`). Statut = code de sortie ; le résultat
/// est du texte à afficher après coup (vide pour un vrai terminal ; utilisé par `MemFs`).
pub const EXEC_TTY: u64 = 30;
/// Lance un programme en arrière-plan (arguments comme `EXEC`, `p2` = stdin) ; statut = numéro de job (> 0).
/// La sortie (stderr fusionné) est capturée.
pub const SPAWN: u64 = 31;
/// `p1` = job (décimal). Statut = code de sortie, ou `-EAGAIN` tant qu'il tourne ; résultat = sortie capturée jusqu'ici.
pub const POLL: u64 = 32;
/// Comme `POLL` en attendant au plus `p2` millisecondes (décimal) que le job se termine.
pub const WAIT: u64 = 33;
/// Termine le job `p1` (SIGTERM) ; sans effet s'il est fini.
pub const KILL: u64 = 34;
/// Oublie le job terminé `p1` (libère ses ressources) ; sans effet s'il tourne encore.
pub const FORGET: u64 = 35;
/// Lance un programme dont on pilote les entrées-sorties sans bloquer la VM : `p1` = arguments comme
/// `EXEC`, `p2` = options (`merge` : stderr fusionné dans stdout ; `quiet` : sorties vers /dev/null,
/// rien à lire, pour un programme qui se détache en gardant ses sorties, comme `wl-copy`). L'entrée
/// reste ouverte. Statut =
/// numéro de job. Chaque événement (données reçues, fin d'un flux, fin du programme) lève le vecteur
/// `JOBS` de la VM (voir `Notifier`). `POLL`, `KILL`, `FORGET` s'appliquent aussi à ces jobs.
pub const JOB_START: u64 = 37;
/// `p1` = job, `p2` = données pour son entrée (mises en file, jamais bloquant) ; `-EPIPE` si le
/// programme est fini, `-EINVAL` si son entrée est fermée.
pub const JOB_WRITE: u64 = 38;
/// Ferme l'entrée du job `p1` (après les données en file).
pub const JOB_CLOSE: u64 = 39;
/// `p1` = job, `p2` = flux (`1` stdout, `2` stderr) suivi éventuellement d'une taille maximale
/// (`1 65536`) : octets reçus depuis la dernière lecture (consommés). Au-delà de 1 Mo non lu, le
/// programme est bloqué sur son tube (contre-pression) jusqu'à la lecture.
pub const JOB_READ: u64 = 40;
/// État du job `p1` : bits `JOB_RUNNING`, `JOB_OUT_DATA`, `JOB_ERR_DATA`, `JOB_OUT_EOF`, `JOB_ERR_EOF`.
pub const JOB_STATE: u64 = 41;
pub const JOB_RUNNING: i64 = 1;
pub const JOB_OUT_DATA: i64 = 2;
pub const JOB_ERR_DATA: i64 = 4;
/// Flux terminé et entièrement lu.
pub const JOB_OUT_EOF: i64 = 8;
pub const JOB_ERR_EOF: i64 = 16;
/// Variables d'environnement des programmes lancés ensuite (comme `EXEC_DIR`) : `p1` = entrées
/// terminées par `\0`, `NOM=valeur` (définie) ou `NOM` (supprimée), appliquées par-dessus
/// l'environnement du processus ; vide = aucune. Le runtime l'envoie avant chaque lancement
/// (variables propres à chaque processus Smalltalk).
pub const EXEC_ENV: u64 = 42;
/// Heure murale : résultat `secondes micro décalage` (secondes depuis 1970 en UTC, microsecondes,
/// décalage du fuseau local en secondes, à ajouter pour l'heure locale). `MemFs` : heure fixe
/// (`MEMFS_TIME`, décalage 3600), changée par `MemFs::set_time`.
pub const TIME: u64 = 43;
/// Lecture partielle : `p1` = chemin, `p2` = `position longueur` (octets) ; résultat = les octets lus
/// (moins à la fin du fichier, rien au-delà), statut = leur nombre.
pub const READ_AT: u64 = 44;
/// Réseau (`net.rs`) : `p1` = `hôte:port`, `p2` = options (`tls cert=… key=…`) ; statut = n° du serveur.
pub const NET_LISTEN: u64 = 45;
/// `p1` = n° du serveur : n° de la connexion entrante, ou `-EAGAIN`.
pub const NET_ACCEPT: u64 = 46;
/// `p1` = `hôte:port`, `p2` = options (`tls`, `pin=EMPREINTE`) ; asynchrone : statut = n° de la socket.
pub const NET_CONNECT: u64 = 47;
/// `p1` = n°, `p2` = octets mis en file (`-EPIPE` si la socket est fermée ou en erreur).
pub const NET_WRITE: u64 = 48;
/// `p1` = n°, `p2` = taille maximale (texte, 65536 par défaut) : octets reçus, consommés.
pub const NET_READ: u64 = 49;
/// `p1` = n° : bits `net::CONNECTED DATA EOF ERROR CONNECTING PENDING`.
pub const NET_STATE: u64 = 50;
pub const NET_CLOSE: u64 = 51;
/// `p1` = n°, `p2` = `peer`, `local`, `error` ou `fingerprint`.
pub const NET_INFO: u64 = 52;
/// `p1` = `sha256` | `random N` | `pbkdf2 ITÉRATIONS SEL-HEX`, `p2` = données : résultat en hexadécimal.
pub const CRYPTO: u64 = 53;
/// `p1` = répertoire (y écrit `cert.pem` et `key.pem`, clé en 0600), `p2` = noms (virgules) ;
/// résultat = empreinte SHA-256 du certificat.
pub const TLS_CERT: u64 = 54;
/// Écriture durable : `p1` = fichier (son contenu) ou répertoire (ses entrées : créations, renommages,
/// suppressions) mis sur disque (`fsync`). `MemFs` : seul ce qui a été synchronisé survit à
/// `MemFs::crash` (programme simulé `memfs-crash N`).
pub const FSYNC: u64 = 55;
/// Verrou consultatif entre processus (`flock`, sans attente) : `p1` = fichier (créé s'il manque),
/// `p2` = `ex` (exclusif) ou `sh` (partagé) → statut = n° du verrou, ou `-EAGAIN` s'il est pris
/// (chaque prise est indépendante : deux prises dans la même VM se gênent comme deux processus) ;
/// `p2` = `un N` libère le verrou N. Un verrou tombe avec le processus (et à `MemFs::crash`).
pub const FLOCK: u64 = 56;
/// Taille d'un fichier changée : `p1` = fichier, `p2` = nouvelle taille (texte) ; coupé, ou prolongé
/// par des zéros. `MemFs` : non durable avant `FSYNC`, comme toute écriture.
pub const TRUNCATE: u64 = 57;
/// Image sur disque (traitées par la VM, pas par `Fs`) : `IMAGE_LOAD` (`p1` = limite, en octets,
/// de la mémoire déjà écrite par le programme) → 1 si l'image configurée (`Vm::set_image`) est
/// valide et chargée (mémoire et état de la VM rétablis), sinon 0 ; `IMAGE_SAVE` (`p1` =
/// `fin début-sauté fin-sautée…`, en octets) → 0, ou `-EIO` ; sans image configurée : 0.
pub const IMAGE_LOAD: u64 = 58;
pub const IMAGE_SAVE: u64 = 59;
/// Éléments de démarrage (`Vm::set_boot_items`) : `p1` = numéro (texte) → longueur de l'élément
/// (résultat à lire par `FETCH`), ou `-ENOENT`.
pub const BOOT_ITEM: u64 = 60;
/// Introspection (traitées par la VM, sans `Fs`) : `DEBUG_INFO` → longueur des métadonnées de
/// débogage encodées (`lang::debug::DebugInfo::encode`, résultat à lire par `FETCH`), ou
/// `-ENOENT` ; `CODE_READ` (`p1` = `début nombre`) → nombre d'instructions lues (bornées par la
/// fin du code), résultat = 24 octets par instruction (`Instr::encode`, trois mots
/// petit-boutistes) ; `CODE_SIZE` → nombre d'instructions du code.
pub const DEBUG_INFO: u64 = 61;
pub const CODE_READ: u64 = 62;
pub const CODE_SIZE: u64 = 63;
/// Code ajouté à l'exécution (traitées par la VM) : `CODE_APPEND` (`p1` = instructions encodées,
/// 24 octets chacune) → adresse de la première (fin du code avant l'ajout), ou `-EINVAL`
/// (instruction inconnue, taille, cible de saut ou d'appel hors du nouveau code) ; `CODE_PATCH`
/// (`p1` = adresse en texte, `p2` = une instruction encodée) → 0, ou `-EINVAL` (adresse ou cible
/// hors du code). Le code changé est gardé par l'image (`IMAGE_SAVE`).
pub const CODE_APPEND: u64 = 64;
pub const CODE_PATCH: u64 = 65;
/// Compilation à l'exécution (traitée par la VM, `vm::CodeService` ; sans service : `-ENOSYS`) :
/// `p1` = source Lisp de l'unité, `p2` = `tampon capacité ligne nom` (tampon de la mémoire du
/// programme où écrire les chaînes de l'unité ; ligne de la source où commence le texte, 1 en
/// général, 0 = code seulement, rien dans les métadonnées (méthodes Smalltalk traduites,
/// st/31-stjit.lisp) ; nom de la source de l'unité dans les métadonnées) →
/// adresse de la fonction d'initialisation de l'unité (à appeler, sans argument : elle exécute
/// les formes du niveau principal de l'unité et rend la valeur de la dernière), résultat = les
/// métadonnées ajoutées (format LDBG1) ; ou `-EINVAL`, résultat = le message d'erreur
/// (`nom:ligne:colonne: message`).
pub const LISP_COMPILE: u64 = 66;
/// Débogueur (traitées par la VM, voir `lang::debugger`) : `DBG_OPEN` (`p1` = source Lisp,
/// `p2` = `tas pile nom`, en cellules) → numéro de session (programme compilé sans inlining dans
/// une VM imbriquée, arrêté à sa première instruction), ou `-EINVAL` et le message ;
/// `DBG_COMMAND` (`p1` = numéro, `p2` = commande) → longueur de la réponse (lignes, résultat à
/// lire par `FETCH`), ou `-ENOENT` ; `DBG_CLOSE` (`p1` = numéro) → 0 ou `-ENOENT`.
pub const DBG_OPEN: u64 = 67;
pub const DBG_COMMAND: u64 = 68;
pub const DBG_CLOSE: u64 = 69;
/// Unité compilée et appliquée par le programme lui-même (compilateur Lisp en Lisp : chaînes
/// écrites, `CODE_APPEND`, `CODE_PATCH`) : `p1` = ses métadonnées (LDBG1, comme le résultat de
/// `LISP_COMPILE`), `p2` = cellules des globales qu'elle écrit → 0, ou `-EINVAL` (métadonnées
/// invalides : rien n'est changé) ; le service de compilation en fait son état (fonctions,
/// entrées successives, prochaine cellule, globales plus pliées).
pub const DEBUG_APPEND: u64 = 70;
/// Code de la VM qu'on sait déjà chaud (méthode Smalltalk traduite, st/31-stjit.lisp) : `p1` =
/// adresse (le nombre lui-même, pas une chaîne) → 1 si le JIT a son code natif (ou s'il n'y a pas de
/// JIT : rien à attendre), sinon 0 et la compilation de la région est demandée sans attendre le
/// seuil. Traitée par la VM.
pub const JIT_HINT: u64 = 71;
/// Attributs d'une entrée en un appel (sans suivre un lien pour sa nature, en le suivant pour le
/// reste) : `p1` = chemin → champs terminés chacun par un octet nul : nature sans suivre les liens
/// (0 fichier, 1 répertoire, 2 lien), 1 si la cible existe (sinon les champs suivants valent 0 et
/// `? ?`), répertoire (0/1), taille, date de modification (s), droits, `propriétaire groupe`, cible
/// du lien (vide sinon) ; statut = celui de `LSTAT_KIND` en cas d'erreur.
pub const STAT_ALL: u64 = 72;
/// Entrées d'un répertoire avec leurs attributs (`find`, `ls` : un appel par répertoire au lieu
/// d'une dizaine par entrée) : pour chaque nom (triés), le nom puis les champs de `STAT_ALL`, tous
/// terminés par un octet nul ; une entrée disparue entre-temps est sautée.
pub const READDIR_STAT: u64 = 73;
/// Instructions de la VM exécutées depuis sa création (`Vm::instructions`, exact sous le JIT) :
/// le statut lui-même ; `l1` = 1 : plus le travail facturé (`Vm::billed` : instructions par blocs,
/// ops qui traitent beaucoup d'octets) ; `l1` = 2 : le temps virtuel (`Vm::timed` : travail facturé
/// compris, sans les instructions retirées par `CLOCK_HIDE`, contrôles de `ST_GC_VERIFY` ; profileur
/// Smalltalk, st/57-profile.lisp). Traitée par la VM.
pub const INSTR_COUNT: u64 = 74;
/// Code de sortie du programme (`p1` = nombre 0-255 en texte ; `-EINVAL` sinon), rendu par la CLI à
/// la fin d'une exécution sans erreur (`Vm::exit_status` ; `st --test`). Traitée par la VM.
pub const EXIT_STATUS: u64 = 75;
/// VM enfants (plan des conteneurs en VM, étape 2 ; traitées par la VM, `vm::children`) :
/// `VM_SPAWN` (`p1` = `[native|pool] [limit=N] [nospawn] [nonative] fin début-de-pile [début fin]…`,
/// ou `fresh [native] …` : VM neuve (même code, mémoire vide, au début du programme : rien n'est
/// hérité), ses éléments de démarrage = `p2` coupé aux octets nuls ;
/// ou `from=ID [native] [clock=T] …` : copie de l'enfant green ID, qui doit attendre (garé ou en
/// pause) ; la copie reprend son attente ; `clock=T` : elle est en mode réplique, heure T µs, voir
/// `REPLICA_CLOCK` ; pas pour un enfant d'un Web Worker) ; ou `snap=K [native|pool] …` : reprise
/// de l'instantané reçu K (`VM_SNAPSHOT`) d'une réplique, dans une VM du même programme (code de
/// départ d'origine), scellée et sans enfants ; `-EINVAL` si ce n'est pas l'instantané valide
/// d'une réplique de la même taille de mémoire ; `snap=K base=T` : un instantané en delta
/// se reprend sur une copie de l'enfant T (qui doit attendre), si son empreinte est celle de la
/// base de l'instantané (sinon `-EINVAL`), un instantané complet sans T ; sinon = fork de la VM : l'enfant est une copie
/// exacte (mémoire `[0, fin)` sauf les zones sautées, pile `[début-de-pile, 8 sp)`, registres,
/// code, interruptions, horloge) qui revient du même `Sys` avec 0 ; le parent reçoit son numéro
/// (≥ 1), `-EINVAL` si les zones sont fausses. L'enfant n'a ni terminal, ni système de fichiers,
/// ni signaux ; ses VM tournent par tranches dans `run`/`run_slice` de leur parent (imbriquées :
/// un enfant peut en créer d'autres), seules dans leur fil (`native`), ou dans le groupe de fils
/// du processus (`pool`, `vm::pool` : quelques fils pour toutes, une VM qui attend n'en occupe
/// aucun ; `native` et `pool` ensemble : `-EINVAL`). `limit=N` : l'enfant meurt au-delà de N
/// instructions (vérifié à chaque tranche) ; `nospawn` / `nonative` : il ne peut pas créer
/// d'enfant / d'enfant natif ou du groupe (`-EPERM`), ni ses descendants. `cow` (fork only;
/// research track #96, opt-in): the memory is copied in copy-on-write, `[0, 8 sp)` whole (the
/// zones only bound what the copy needs), on Linux; elsewhere the zones are copied.
pub const VM_SPAWN: u64 = 76;
/// `p1` = numéro de l'enfant (0 = le parent), `p2` = message (octets) : mis dans sa boîte, vecteur
/// `JOBS_VECTOR` levé chez le destinataire (enfant tout de suite ; parent à la fin de la tranche
/// de l'enfant) ; 0, ou `-ESRCH` (enfant inconnu ou fini ; pas de parent).
pub const VM_SEND: u64 = 77;
/// `p1` = numéro (0 = messages du parent) : premier message reçu (à lire par `FETCH`) → sa
/// longueur ; `-EAGAIN` si la boîte est vide, `-ESRCH` si l'enfant est inconnu.
pub const VM_RECV: u64 = 78;
/// `p1` = numéro : bits `VMS_ALIVE 1`, `VMS_PARKED 2`, `VMS_HALTED 4`, `VMS_FAILED 8`,
/// `VMS_MESSAGES 16` (des messages attendent) ; résultat (`FETCH`) = l'erreur d'un enfant mort ;
/// `-ESRCH` si inconnu.
pub const VM_STATE: u64 = 79;
/// `p1` = numéro : l'enfant et ses propres enfants sont détruits → 0 ou `-ESRCH`.
pub const VM_KILL: u64 = 80;
pub const VMS_ALIVE: i64 = 1;
pub const VMS_PARKED: i64 = 2;
pub const VMS_HALTED: i64 = 4;
pub const VMS_FAILED: i64 = 8;
pub const VMS_MESSAGES: i64 = 16;
/// En pause : son budget d'instructions (`VM_BUDGET`) est épuisé.
pub const VMS_PAUSED: i64 = 32;
/// Dans la file déterministe de l'arbre (placement `det`, ou par défaut sous horloge virtuelle) ;
/// seulement si `VM_STATE` reçoit un `p2`/`l2` non vide (les états bruts ne changent pas).
pub const VMS_DET: i64 = 64;
/// `p1` = `numéro N` : l'enfant peut faire encore N instructions puis se met en pause (exactement
/// après la N-ième ; 0 = pause tout de suite), `numéro -` : sans limite ; levée du vecteur 19 chez
/// le parent quand le budget est épuisé → 0 ou `-ESRCH`.
pub const VM_BUDGET: u64 = 81;
/// Dans un enfant : `Idle` / `IdleQuiet` rendent 4 dès qu'un message du parent attend (boucle de
/// service écrite en Lisp, sans gestionnaire d'interruption) → 0.
pub const VM_WATCH: u64 = 82;
/// 1 dans une VM enfant neuve (`VM_SPAWN fresh`), sinon 0 : son pilote prend alors le chemin des
/// conteneurs (éléments de démarrage donnés par le parent).
pub const VM_FRESH: u64 = 83;
/// Lien direct entre deux enfants de cette VM (plan des vats, étape 9) : `p1` = `a b` (numéros de
/// deux enfants vivants, différents) → 0 et (`FETCH`) `pa pb` : le numéro du canal vers l'autre
/// dans chacun (au moins `vm::PEER_BASE`) ; `VM_SEND`/`VM_RECV`/`VM_STATE` marchent sur ces
/// numéros (l'état est celui de l'autre côté ; sa fin le réveille) ; `-ESRCH` / `-EINVAL`.
pub const VM_LINK: u64 = 84;
/// Événements ciblés du vecteur des jobs (bureau, serveurs) : → longueur, et (`FETCH`) ce qui est
/// prêt depuis le dernier appel : `s<n>` par socket ou serveur, `*` si tout peut avoir changé
/// (programmes, VM enfants, ou trop d'événements). Traitée par la VM (`Notifier::take_ready`).
pub const NET_EVENTS: u64 = 85;
/// Priorité d'un enfant parmi ses frères (plan des priorités des conteneurs) : `p1` = `numéro`
/// → sa priorité (1 à 9 ; `0` = celle de cette VM, 5 pour la racine), `numéro p` → l'ancienne et
/// la nouvelle est posée (`-EPERM` pour `0` : un enfant ne se donne pas sa priorité) ; `-EINVAL`
/// (priorité hors de 1-9, canal d'un frère), `-ESRCH`. Partage pondéré : poids 2^(p-1).
pub const VM_PRIORITY: u64 = 86;
/// Quota de VM d'un enfant (plan des conteneurs unifiés, étape 5) : `p1` = `numéro` → ses
/// descendants vivants (`0` : les siens) ; `numéro N` → au plus N descendants (toute sa
/// descendance), l'ancienne limite rendue (-1 = aucune) ; `numéro -` : sans limite ; `-EPERM` pour
/// `0` avec une limite (une VM ne se la donne pas). Aussi `maxvms=N` à la création. Une création
/// au-delà d'une limite d'un ancêtre : `-EAGAIN`.
pub const VM_MAXVMS: u64 = 87;
/// Mode fuzz (feature `fuzz`, `src/fuzz.rs`, traitée par la VM ; sinon -ENOSYS) : `p1` = constat
/// de l'entrée qui vient d'être traitée (vide : rien à signaler), `p2` = `adresse taille` de la table
/// de couverture des bytecodes dans la mémoire de la VM (une fois, puis vide) → taille de l'entrée
/// suivante (lue par `FETCH`), ou -1 (fin de la campagne).
pub const FUZZ_NEXT: u64 = 88;
/// `l1` = 1 : les instructions qui suivent ne comptent plus dans le temps virtuel (ni dans celui de
/// l'arbre), jusqu'à `l1` = 0 (sans imbrication ; une autre valeur : `-EINVAL`) ; le compte
/// d'instructions et les budgets les gardent ; sans effet en horloge réelle. Pour les contrôles de mise au point coûteux (`ST_GC_VERIFY`, st/15-gc.lisp), qui ne
/// doivent pas faire dépasser les délais des tests. Refusée au Smalltalk (prim 134). Traitée par la VM.
pub const CLOCK_HIDE: u64 = 89;
/// Ressource embarquée dans la bibliothèque (`crate::resources`, polices de `st/fonts/`) : `p1` = nom
/// (`fonts/x.ttf`) → taille, octets par `FETCH` ; `-ENOENT` si inconnue ; `p1` vide → les noms, chacun
/// suivi de `\n`. Traitée par la VM (même réponse en natif, dans la page web et dans les harnais).
pub const RESOURCE: u64 = 90;
/// Empreinte de la mémoire de cette VM (plan Croquet, étape 0 : deux répliques qui ont reçu les
/// mêmes entrées doivent avoir la même) : `p1` = zones vivantes comme `VM_SPAWN`
/// (`fin début-de-pile [début fin]…` : `[0, fin)` sans les zones sautées, puis la pile jusqu'à
/// `8 sp`) → 62 bits (statut positif), `-EINVAL` si les zones sont fausses. Empreinte rapide, pas
/// cryptographique ; travail facturé (64 octets pour une instruction). Traitée par la VM.
pub const MEM_DIGEST: u64 = 91;
/// Heure d'une entrée d'une réplique (plan Croquet, étape 2) : `p1` = µs en texte. Une VM en mode
/// réplique (créée par `VM_SPAWN from=ID clock=T`) a pour heure (`Clock`) la dernière ainsi donnée,
/// figée entre deux entrées, jamais en arrière (le comportement ne dépend pas de la vitesse du
/// code) ; une échéance n'échoit qu'avec elle ; les messages du parent ne sont vus qu'à l'`Idle`,
/// après les échéances, et `VM_RECV` ne rend un message qu'une fois vu ainsi. Hors de ce mode :
/// `-EPERM` ; texte invalide : `-EINVAL`. Traitée par la VM.
pub const REPLICA_CLOCK: u64 = 92;
/// Instantané d'une réplique, pour un arrivant d'une session répliquée (plan Croquet, étape 4) :
/// `p1` = `take ID` (enfant ID au repos : garé, tous ses messages lus, sinon `-EAGAIN` → taille ;
/// compressé par `crate::lz`, gardé jusqu'à `drop ID`),
/// `read ID DÉBUT N` (N ≤ 1 Mio → octets à lire par `FETCH`), `drop ID` ; `new` (→ n° K d'un
/// instantané reçu), `append K` (`p2` = octets suivants → taille reçue ; `-EFBIG` au-delà de la
/// mémoire plus 64 Mio, l'instantané est alors oublié), `forget K`. Un instantané reçu se reprend
/// par `VM_SPAWN snap=K` (décompressé ; seulement celui d'une réplique : la VM reprise est
/// toujours scellée et sans enfants ; flot invalide : `-EINVAL`). `take ID base=T` : en
/// delta, seulement ce qui diffère de l'enfant T (le modèle des conteneurs, dont ID est la copie),
/// s'il attend (garé ou en pause) et que ID en dérive, sinon complet ; `fp T` : empreinte de T
/// comme base (32 octets par `FETCH`, gardée tant que T ne change pas ; `-EAGAIN` si T tourne).
/// Traitée par la VM.
pub const VM_SNAPSHOT: u64 = 93;
/// Tampons d'octets partagés entre VM (multicœur, étape 7 : `vm::shared`), sans pointeurs
/// d'objets : `p1` = commande, `p2` = octets pour `write`. `new N` (N octets à zéro, au plus
/// `vm::shared::MAX_SHARED_BYTES` : sinon `-EFBIG`) → son numéro ; `size ID` → N ; `read ID OFF N`
/// (N ≤ 16 Mio) → N, octets par `FETCH` ; `write ID OFF` → 0 ; mots alignés sur 8, opérations
/// séquentiellement cohérentes, ancienne valeur en texte par `FETCH` : `load ID OFF`, `store ID
/// OFF V` (→ 0), `xchg ID OFF V`, `cas ID OFF ATTENDU NOUVEAU`, `add ID OFF D` (dépassement :
/// `-EINVAL`, mot inchangé) ; `give ID ENFANT` : le tampon donné à un de nos enfants (`-ESRCH` :
/// enfant inconnu, ou dans un Web Worker) ; `drop ID`. Un tampon que la VM n'a ni créé ni reçu :
/// `-ENOENT` ; hors du tampon, mot non aligné, commande inconnue : `-EINVAL`. Travail facturé
/// (octets lus et écrits). Refusée à une réplique. Traitée par la VM.
pub const SHARED_BUFFER: u64 = 94;
/// Charge du multicœur (outils, `PoolMonitor`) : → longueur, et (`FETCH`) des lignes de mots
/// `clé valeur` : `pool target T threads N stuck S queued Q running R tasks K spawned P relief L
/// locks C lockwait µs slices X wakeups Y` (groupe de fils du processus, compteurs depuis le
/// démarrage), puis pour chaque enfant de cette VM `vm ID placement pool|det|worker state
/// ready|parked|ended priority P instructions I slices X` (instructions en temps virtuel). Refusée
/// à une réplique. Traitée par la VM.
pub const POOL_STATS: u64 = 95;
/// Random-access write: `p1` = path of an existing file, `p2` = the position (decimal), one space,
/// then the bytes to write there (a gap past the end is filled with zeros); status = their number.
/// The end is bounded by `WRITE_AT_LIMIT` (`-EFBIG`). Device files of the bare-metal kernel
/// (`/dev/fb0`, epic #81) are written this way.
pub const WRITE_AT: u64 = 96;
/// Largest end position of a `WRITE_AT` (4 GiB).
pub const WRITE_AT_LIMIT: u64 = 1 << 32;
/// TLS sessions over any byte stream (`tls.rs`, epic #587 step 2), handled by the VM for every
/// `Fs` (`vm/tlsops.rs`): sans-I/O, the caller moves the ciphertext. Inputs are billed as
/// `CRYPTO`. `TLS_NEW`: `p1` = options; a client: `client name=HOST` and a trust, any of
/// `anchors=ID` (`TLS_ANCHORS`: chain and host name), `pin=SHA256[,…]` (certificates),
/// `spki=SHA256[,…]` (public keys), `first-use` (any certificate, reported), plus `alpn=P[,…]`,
/// `identity=ID` (a client certificate), `no-sni`; a server: `server identity=ID` (or
/// `cert=PATH key=PATH`, PEM files read through the `Fs`), `sni=NAME:ID[,…]`, `alpn=P[,…]`,
/// `client-auth=required|optional` with `client-anchors=ID`, `client-pin=`, `client-spki=` or
/// `client-first-use`; both: `policy=strict|compatible`, `provider=rust|ring`. Status = the
/// session's number. Randomness comes from the `Fs` (`CRYPTO random`), the time from `TIME`.
pub const TLS_NEW: u64 = 97;
/// `p1` = session, `p2` = received ciphertext; status = the number of bytes taken (fewer when the
/// session is full: give the rest after reading).
pub const TLS_FEED: u64 = 98;
/// `p1` = `SESSION MAX`: ciphertext to send (at most MAX bytes), removed from the session.
pub const TLS_PULL: u64 = 99;
/// `p1` = session, `p2` = plaintext; status = the number of bytes taken, `-EPIPE` (message as the
/// result) when the session failed or was closed.
pub const TLS_WRITE: u64 = 100;
/// `p1` = `SESSION MAX`: received plaintext (at most MAX bytes), removed from the session.
pub const TLS_READ: u64 = 101;
/// `p1` = session: bits `tls::HANDSHAKING READY DATA PEER_CLOSED ERROR OUTGOING CLOSED WANTS_INPUT`.
pub const TLS_STATE: u64 = 102;
/// `p1` = session, `p2` = `fingerprint`, `spki`, `peer-fingerprint`, `peer-spki`, `peer-chain`,
/// `version`, `suite`, `alpn`, `server-name`, `provider`, `role`, `error` or `reason`
/// (`tls::TlsSession::info`).
pub const TLS_INFO: u64 = 103;
/// `p1` = session, `p2` = `notify` (send `close_notify` after the pending data), `eof` (the
/// transport ended: a truncation unless the peer closed cleanly) or empty (forget the session).
pub const TLS_CLOSE: u64 = 104;
/// TLS identities (epic #587 step 3): a certificate chain and its private key kept by the VM,
/// named by a number (the key never reaches the Smalltalk heap). `p1` = command:
/// `load cert=PATH key=PATH` (PEM files read through the `Fs`), `generate names=A,B [ca]
/// [usage=server|client|both|any] [issuer=ID] [from=SECS] [to=SECS] [days=N]` (an ECDSA P-256 key
/// from the `Fs`'s randomness, self-signed or issued by identity ID), `save ID cert=PATH key=PATH`
/// (writes the PEM files, the key with mode 0600), `info ID fingerprint|spki|chain`, `drop ID`.
/// Status: the identity's number (load, generate), the result's size (info) or 0.
pub const TLS_IDENTITY: u64 = 105;
/// TLS trust anchors (step 3): `p1` = `add` with `p2` = a PEM bundle (status: the set's number;
/// result: `COUNT IGNORED`), `info ID count`, `drop ID`.
pub const TLS_ANCHORS: u64 = 106;
/// The last of the TLS ops (97 to 106, handled by the VM, billed as `CRYPTO`).
pub const TLS_LAST: u64 = TLS_ANCHORS;
/// File descriptors passed over Unix sockets and shared memory (epic #616, `net::fd_call`). `p1` is a
/// command, `p2` the bytes of `send` and `write`. Descriptors live in a handle table of the `Fs`
/// (numbers, never raw descriptors; at most `net::FD_MAX_HANDLES` open: `-EMFILE`):
/// - `recv SOCK`: the next descriptor received on the Unix socket SOCK, as a new handle (`-EAGAIN`:
///   none waiting); `count SOCK`: how many are waiting (at most `net::FD_MAX_QUEUED`; more makes the
///   connection fail);
/// - `send SOCK H…`: queues `p2` (not empty) with duplicates of the handles attached to its first
///   byte (at most `net::FD_MAX_SEND`); status = bytes queued; `-EINVAL` on a TCP or TLS socket;
/// - `memfd SIZE`: new anonymous shared memory of SIZE bytes (at most `net::FD_MAX_MEMORY`: `-EFBIG`),
///   writable; `resize H SIZE` (only such memory: `-EACCES` otherwise);
/// - `size H`; `info H` → `KIND SIZE rw|ro` (KIND `file`, `pipe`, `socket`, `directory`, `other`);
/// - `read H OFF N [STRIDE ROWS]`: ROWS rows of N bytes at OFF, OFF + STRIDE… (N × ROWS at most
///   `net::FD_MAX_READ`), concatenated, by `FETCH`; fewer bytes when the memory is shorter (a peer
///   may truncate it: positional reads, no `mmap`, so never `SIGBUS`);
/// - `write H OFF`: `p2` written at OFF, inside the current size (`-EINVAL`), only on memory created
///   here (`-EACCES`: a received descriptor is read-only);
/// - `close H`. An unknown handle: `-EBADF`; an unknown socket: `-ENOENT`. Work billed like other
///   bulk ops (input bytes, then `FETCH`).
/// - pipes (step 12, the clipboard): `pipe` → the read end's handle as the status, the write end's
///   by `FETCH`; `pread H MAX` → at most MAX bytes (at most `net::FD_MAX_READ`) by `FETCH`, status 0
///   with no bytes once every writer is gone, `-EAGAIN` when nothing waits; `pwrite H` → how many
///   bytes of `p2` were taken (at most `net::FD_PIPE_WRITE`), `-EAGAIN` when full, `-EPIPE` without a
///   reader. Neither waits; on a received pipe too (the other end may be another program's), and
///   only on pipes (`-ESPIPE`), as `read`, `write` and `resize` are only for memory.
pub const FD: u64 = 107;
/// Champs de `STAT_ALL` pour `path`, ajoutés à `out` ; statut négatif si `path` n'existe pas.
fn stat_fields<F: Fs + ?Sized>(fs: &mut F, path: &str, out: &mut Vec<u8>) -> i64 {
    let p = path.as_bytes();
    let (k, _) = fs.call(LSTAT_KIND, p, b"");
    if k < 0 {
        return k;
    }
    let link = if k == 2 {
        let (r, d) = fs.call(READLINK, p, b"");
        if r >= 0 { d } else { Vec::new() }
    } else {
        Vec::new()
    };
    let mut field = |v: &[u8]| {
        out.extend_from_slice(v);
        out.push(0);
    };
    field(k.to_string().as_bytes());
    let (kind, _) = fs.call(STAT_KIND, p, b"");
    if kind < 0 {
        for v in [&b"0"[..], b"0", b"0", b"0", b"511", b"? ?"] {
            field(v);
        }
    } else {
        let (size, _) = fs.call(STAT_SIZE, p, b"");
        let (mtime, _) = fs.call(STAT_MTIME, p, b"");
        let (mode, _) = fs.call(STAT_MODE, p, b"");
        let (r, owner) = fs.call(STAT_OWNER, p, b"");
        field(b"1");
        field(i64::from(kind == 1).to_string().as_bytes());
        field(size.max(0).to_string().as_bytes());
        field(mtime.max(0).to_string().as_bytes());
        field(mode.max(0).to_string().as_bytes());
        field(if r >= 0 { &owner } else { b"? ?" });
    }
    field(&link);
    0
}

/// Champs de `STAT_ALL` pour `RealFs` : un `lstat` (et un `stat` pour un lien) au lieu d'un appel
/// par attribut.
#[cfg(not(target_os = "none"))]
fn real_stat_fields(path: &str, out: &mut Vec<u8>) -> i64 {
    let lm = match std::fs::symlink_metadata(path) {
        Ok(m) => m,
        Err(e) => return io_err(&e).0,
    };
    let k: i64 = if lm.is_symlink() { 2 } else { i64::from(lm.is_dir()) };
    let mut field = |v: &[u8]| {
        out.extend_from_slice(v);
        out.push(0);
    };
    field(k.to_string().as_bytes());
    let target = if k == 2 { std::fs::metadata(path).ok() } else { Some(lm.clone()) };
    match target {
        None => {
            for v in [&b"0"[..], b"0", b"0", b"0", b"511", b"? ?"] {
                field(v);
            }
        }
        Some(m) => {
            let mtime = m
                .modified()
                .ok()
                .and_then(|t| t.duration_since(crate::sys::UNIX_EPOCH).ok())
                .map_or(0, |d| d.as_secs());
            field(b"1");
            field(if m.is_dir() { b"1" } else { b"0" });
            field(m.len().to_string().as_bytes());
            field(mtime.to_string().as_bytes());
            field(real_mode(&m).to_string().as_bytes());
            field(real_owner(&m).as_bytes());
        }
    }
    let link = if k == 2 {
        std::fs::read_link(path)
            .map(|t| t.to_string_lossy().into_owned())
            .unwrap_or_default()
    } else {
        String::new()
    };
    field(link.as_bytes());
    0
}

#[cfg(not(target_os = "none"))]
fn real_stat_all(path: &str) -> (i64, Vec<u8>) {
    let mut out = Vec::new();
    let r = real_stat_fields(path, &mut out);
    if r < 0 { (r, Vec::new()) } else { (out.len() as i64, out) }
}

#[cfg(not(target_os = "none"))]
fn real_readdir_stat(dir: &str) -> (i64, Vec<u8>) {
    let rd = match std::fs::read_dir(dir) {
        Ok(rd) => rd,
        Err(e) => return io_err(&e),
    };
    let mut names: Vec<String> = rd
        .filter_map(|e| e.ok())
        .map(|e| e.file_name().to_string_lossy().into_owned())
        .collect();
    names.sort();
    let mut out = Vec::new();
    for name in names {
        let path = if dir.ends_with('/') {
            format!("{dir}{name}")
        } else {
            format!("{dir}/{name}")
        };
        let mark = out.len();
        out.extend_from_slice(name.as_bytes());
        out.push(0);
        if real_stat_fields(&path, &mut out) < 0 {
            out.truncate(mark);
        }
    }
    (out.len() as i64, out)
}

/// `STAT_ALL`.
fn stat_all<F: Fs + ?Sized>(fs: &mut F, path: &str) -> (i64, Vec<u8>) {
    let mut out = Vec::new();
    let r = stat_fields(fs, path, &mut out);
    if r < 0 { (r, Vec::new()) } else { (out.len() as i64, out) }
}

/// `READDIR_STAT`.
fn readdir_stat<F: Fs + ?Sized>(fs: &mut F, dir: &str) -> (i64, Vec<u8>) {
    let (r, names) = fs.call(READDIR, dir.as_bytes(), b"");
    if r < 0 {
        return (r, Vec::new());
    }
    let mut out = Vec::new();
    for name in names.split(|&c| c == 0).filter(|n| !n.is_empty()) {
        let Ok(name) = core::str::from_utf8(name) else { continue };
        let path = if dir.ends_with('/') {
            format!("{dir}{name}")
        } else {
            format!("{dir}/{name}")
        };
        let mark = out.len();
        out.extend_from_slice(name.as_bytes());
        out.push(0);
        if stat_fields(fs, &path, &mut out) < 0 {
            out.truncate(mark);
        }
    }
    (out.len() as i64, out)
}
/// Heure de `MemFs` par défaut : 2026-11-11 08:00:00 UTC.
pub const MEMFS_TIME: i64 = 1_794_384_000;
/// Vecteur d'interruption levé par les événements des jobs (pas de signal POSIX : SIGSTOP).
pub const JOBS_VECTOR: u64 = 19;

/// Répertoire de travail `p1` des programmes lancés ensuite (`RUN`, `EXEC`, `EXEC_TTY`, `SPAWN`) ;
/// vide = celui du processus. Le runtime l'envoie juste avant chaque lancement (répertoire courant
/// propre à chaque processus Smalltalk) ; le répertoire n'est pas vérifié ici.
pub const EXEC_DIR: u64 = 36;

pub const EPERM: i64 = 1;
pub const ENOENT: i64 = 2;
pub const ESRCH: i64 = 3;
pub const EIO: i64 = 5;
pub const EACCES: i64 = 13;
pub const EXDEV: i64 = 18;
pub const ENOSPC: i64 = 28;
pub const EROFS: i64 = 30;
pub const EEXIST: i64 = 17;
pub const ENOTDIR: i64 = 20;
pub const EISDIR: i64 = 21;
pub const EINVAL: i64 = 22;
pub const EAGAIN: i64 = 11;
pub const EPIPE: i64 = 32;
pub const EBADF: i64 = 9;
pub const EMFILE: i64 = 24;
pub const ESPIPE: i64 = 29;
/// The network has no TLS of its own (bare metal, the web page): Smalltalk puts a `TlsStream`
/// over a clear connection (`Socket class>>tlsOver:options:`).
pub const EOPNOTSUPP: i64 = 95;
pub const ENOSYS: i64 = 38;
pub const ENOTEMPTY: i64 = 39;
pub const EFBIG: i64 = 27;
/// message illisible (étiquette d'un chiffré qui ne correspond pas : `CRYPTO open`)
pub const EBADMSG: i64 = 74;

/// Système d'exploitation vu par la VM. Renvoie `(statut, données)` : pour les opérations qui produisent
/// des octets, le statut est leur nombre.
pub trait Fs: Send {
    fn call(&mut self, op: u64, a: &[u8], b: &[u8]) -> (i64, Vec<u8>);
    /// Canal par lequel les jobs signalent leurs événements à la VM (`JOBS_VECTOR`).
    fn set_notifier(&mut self, _n: Notifier) {}
    /// Un événement *asynchrone* peut-il encore arriver (job vivant, flux pas terminé) ? Sinon, une
    /// VM qui attend sans délai ni signal est en interblocage (`Idle` → 3).
    fn busy(&self) -> bool {
        false
    }
}

/// Interruptions levées hors de la VM par ses jobs (threads de lecture, d'attente) : propre à une VM
/// (les tests font tourner plusieurs VM dans un même processus) ; réveille aussi la VM qui attend.
/// Vecteurs levés par les jobs et les messages, propres à une VM, et réveil du fil qui la fait
/// tourner : partagé par toutes les VM d'un même fil (une VM et ses enfants green), propre au fil
/// d'un enfant natif. Le réveil garde un drapeau : un réveil arrivé avant l'attente n'est pas
/// perdu (contrairement au tube de réveil commun, qu'un autre fil peut vider).
///
/// Événements ciblés : un notificateur peut être marqué (`tagged`) du numéro de ce qui le lève
/// (une socket : `sock_tag`) ; chaque `notify` du vecteur des jobs note alors ce numéro dans la
/// liste des prêts, partagée par les clones (`take_ready`, op `NET_EVENTS`) : le gestionnaire ne
/// réveille que les processus qui attendent ces sockets. Un `notify` non marqué (programmes, VM
/// enfants, liens) ou une liste pleine (`READY_MAX`) dit « n'importe quoi » : tout réveiller.
#[derive(Clone, Default)]
pub struct Notifier {
    bits: Arc<AtomicU64>,
    waker: Arc<Waker>,
    ready: Arc<Mutex<Ready>>,
    tag: u64,
    /// Interrupt lines raised from an interrupt handler (`raise_irq_lines`), bit n for `i<n>`:
    /// merged into the ready list by `take_ready`.
    irq_lines: Arc<AtomicU64>,
}

/// Numéros prêts depuis le dernier `take_ready`, sans doublon ; `any` : un événement non marqué
/// (ou trop d'événements) est arrivé.
#[derive(Default)]
struct Ready {
    ids: Vec<u64>,
    seen: crate::sys::HashSet<u64>,
    any: bool,
}

/// Au-delà, la liste n'est plus tenue : « tout réveiller ».
const READY_MAX: usize = 4096;

/// Marque d'une socket ou d'un serveur du réseau (numéro de `NET_*`).
pub fn sock_tag(id: u64) -> u64 {
    (id << 2) | 1
}

/// Tag of an interrupt line given to a driver in Smalltalk (bare-metal system): `i<line>` in the
/// ready list.
pub fn irq_tag(line: u64) -> u64 {
    (line << 2) | 2
}

#[derive(Default)]
struct Waker {
    woken: Mutex<bool>,
    cv: Condvar,
    /// VM du groupe de fils (`vm::pool`) : le réveil la remet dans la file au lieu de réveiller
    /// un fil qui l'attendrait.
    hook: crate::sys::OnceLock<Box<dyn Fn() + Send + Sync>>,
}

impl Notifier {
    /// Même notificateur, ses événements marqués `tag` (0 : non marqués).
    pub fn tagged(&self, tag: u64) -> Notifier {
        Notifier { tag, ..self.clone() }
    }
    /// Tout a pu changer (`take_ready` rend `*`) : réplique qui voit un message à l'`Idle`.
    pub(crate) fn mark_any(&self) {
        self.mark(0);
    }
    fn mark(&self, tag: u64) {
        let mut r = self.ready.lock().unwrap_or_else(|e| e.into_inner());
        if tag == 0 || r.any {
            r.any = true;
        } else if r.seen.len() >= READY_MAX {
            r.any = true;
            r.ids.clear();
            r.seen.clear();
        } else if r.seen.insert(tag) {
            r.ids.push(tag);
        }
    }
    pub fn notify(&self, vector: u64) {
        if vector == JOBS_VECTOR {
            self.mark(self.tag);
        }
        self.bits.fetch_or(1 << vector, Ordering::SeqCst);
        self.wake();
        crate::signal::wake();
    }
    /// Comme `notify(JOBS_VECTOR)`, pour plusieurs marques (réseau simulé : les deux bouts).
    pub fn notify_tags(&self, tags: &[u64]) {
        for t in tags {
            self.mark(*t);
        }
        self.notify_raw(JOBS_VECTOR);
    }
    fn notify_raw(&self, vector: u64) {
        self.bits.fetch_or(1 << vector, Ordering::SeqCst);
        self.wake();
        crate::signal::wake();
    }
    /// Interrupt lines (bit n: line n, below 64) that fired, from an interrupt handler of a host
    /// without an operating system: only atomic operations (no lock, no allocation, no wake-up),
    /// so it is safe whatever the interrupted code holds. The VM sees the job vector at its next
    /// poll of the notifier (every `SIGNAL_POLL` instructions at most) while it runs; a VM that
    /// waits is woken by the host's own path (`notify_tags`).
    pub fn raise_irq_lines(&self, mask: u64) {
        if mask != 0 {
            self.irq_lines.fetch_or(mask, Ordering::SeqCst);
            self.bits.fetch_or(1 << JOBS_VECTOR, Ordering::SeqCst);
        }
    }
    /// Ce qui est prêt depuis le dernier appel, en texte : `s<n>` par socket ou serveur (numéro de
    /// `NET_*`), `i<n>` per interrupt line (`irq_tag`), `*` si n'importe quoi a pu arriver (tout réveiller).
    pub(crate) fn take_ready(&self) -> Vec<u8> {
        let mut r = self.ready.lock().unwrap_or_else(|e| e.into_inner());
        let lines = self.irq_lines.swap(0, Ordering::SeqCst);
        for n in 0..64 {
            if lines & (1 << n) != 0 && !r.any && r.seen.insert(irq_tag(n)) {
                r.ids.push(irq_tag(n));
            }
        }
        let mut out = String::new();
        if r.any {
            out.push('*');
        }
        for t in &r.ids {
            if !out.is_empty() {
                out.push(' ');
            }
            match t & 3 {
                1 => out.push('s'),
                2 => out.push('i'),
                _ => {}
            }
            out.push_str(&(t >> 2).to_string());
        }
        r.ids.clear();
        r.seen.clear();
        r.any = false;
        out.into_bytes()
    }
    /// Lève `vector` sans réveiller (à faire ensuite par `notify`) : sous le verrou d'un lien, en
    /// même temps qu'un changement d'état que le destinataire lit sous ce verrou.
    pub(crate) fn raise(&self, vector: u64) {
        if vector == JOBS_VECTOR {
            self.mark(self.tag);
        }
        self.bits.fetch_or(1 << vector, Ordering::SeqCst);
    }
    /// Réveil confié à `f` (VM du groupe de fils), aussi pour les VM qui partagent ce réveil.
    pub(crate) fn set_hook(&self, f: Box<dyn Fn() + Send + Sync>) {
        let _ = self.waker.hook.set(f);
    }
    /// Vecteurs levés depuis le dernier appel.
    pub(crate) fn take(&self) -> u64 {
        if self.bits.load(Ordering::Relaxed) == 0 {
            0
        } else {
            self.bits.swap(0, Ordering::SeqCst)
        }
    }
    pub(crate) fn any(&self) -> bool {
        self.bits.load(Ordering::Relaxed) != 0
    }
    /// Réveille le fil sans lever de vecteur.
    pub(crate) fn wake(&self) {
        *self.waker.woken.lock().unwrap_or_else(|e| e.into_inner()) = true;
        self.waker.cv.notify_all();
        if let Some(h) = self.waker.hook.get() {
            h();
        }
    }
    /// Attend (au plus `timeout`) un réveil du fil (tout de suite s'il y en a eu un depuis la
    /// dernière attente) : vrai si réveillé.
    pub(crate) fn wait(&self, timeout: Option<Duration>) -> bool {
        let mut g = self.waker.woken.lock().unwrap_or_else(|e| e.into_inner());
        // without an operating system (the bare-metal kernel, epic #81): the host's devices (the
        // network) notify from its sleep hook, so the wait goes in short sleeps until woken
        #[cfg(target_os = "none")]
        if !*g {
            drop(g);
            let end = timeout.map(|t| crate::sys::Instant::now() + t);
            loop {
                if core::mem::take(&mut *self.waker.woken.lock().unwrap_or_else(|e| e.into_inner())) {
                    return true;
                }
                let left = match end {
                    Some(e) => match e.checked_duration_since(crate::sys::Instant::now()) {
                        Some(l) if !l.is_zero() => l,
                        _ => return false,
                    },
                    None => Duration::from_millis(1),
                };
                crate::sys::sleep(left.min(Duration::from_millis(1)));
            }
        }
        // sans fils (wasm32) personne d'autre ne peut réveiller : le délai s'écoule, ou rien
        #[cfg(all(not(feature = "native"), not(target_os = "none")))]
        if !*g {
            drop(g);
            if let Some(t) = timeout {
                crate::sys::sleep(t);
            }
            return core::mem::take(&mut *self.waker.woken.lock().unwrap_or_else(|e| e.into_inner()));
        }
        #[cfg(feature = "native")]
        if !*g {
            g = match timeout {
                Some(t) => self.waker.cv.wait_timeout(g, t).map(|r| r.0).unwrap_or_else(|e| e.into_inner().0),
                None => self.waker.cv.wait(g).unwrap_or_else(|e| e.into_inner()),
            };
        }
        core::mem::take(&mut *g)
    }
}

/// Flux de sortie d'un job : octets reçus pas encore lus, et fin du flux.
#[derive(Default)]
struct StreamBuf {
    data: Vec<u8>,
    eof: bool,
    /// Job arrêté ou oublié : le reste est jeté (le lecteur ne s'arrête plus).
    discard: bool,
}

/// Au-delà, le thread lecteur attend que la VM lise (contre-pression, comme un tube plein).
const STREAM_LIMIT: usize = 1 << 20;

/// Flux partagé entre le thread lecteur et la VM.
#[derive(Default)]
struct Stream {
    buf: Mutex<StreamBuf>,
    /// Signalée quand la VM a lu (de la place) ou que le flux est abandonné.
    room: Condvar,
}

impl Stream {
    /// Au plus `max` octets reçus (consommés).
    fn take(&self, max: usize) -> Vec<u8> {
        let mut b = self.buf.lock().unwrap();
        let n = b.data.len().min(max);
        let rest = b.data.split_off(n);
        let taken = core::mem::replace(&mut b.data, rest);
        self.room.notify_all();
        taken
    }
    fn abandon(&self) {
        let mut b = self.buf.lock().unwrap();
        b.discard = true;
        b.data.clear();
        self.room.notify_all();
    }
}

impl StreamBuf {
    fn state(&self, data_bit: i64, eof_bit: i64) -> i64 {
        if !self.data.is_empty() {
            data_bit
        } else if self.eof {
            eof_bit
        } else {
            0
        }
    }
}

fn job_state(running: bool, out: &StreamBuf, err: Option<&StreamBuf>) -> i64 {
    let mut s = if running { JOB_RUNNING } else { 0 } | out.state(JOB_OUT_DATA, JOB_OUT_EOF);
    s |= err.map_or(JOB_ERR_EOF, |e| e.state(JOB_ERR_DATA, JOB_ERR_EOF));
    s
}

/// `position octets` (`WRITE_AT`): the position and the bytes after the first space.
pub fn parse_write_at(b: &[u8]) -> Option<(u64, &[u8])> {
    let sp = b.iter().position(|&c| c == b' ')?;
    let pos: u64 = text(&b[..sp])?.parse().ok()?;
    Some((pos, &b[sp + 1..]))
}

/// `position longueur` (READ_AT), longueur bornée à 16 Mo.
pub fn parse_range(b: &[u8]) -> Option<(u64, u64)> {
    let t = text(b)?;
    let mut it = t.split(' ');
    let pos = it.next()?.parse().ok()?;
    let len: u64 = it.next()?.parse().ok()?;
    Some((pos, len.min(16 << 20)))
}

#[cfg(not(target_os = "none"))]
fn write_at(path: &str, b: &[u8]) -> (i64, Vec<u8>) {
    use std::io::{Seek, SeekFrom, Write};
    let Some((pos, bytes)) = parse_write_at(b) else {
        return err(EINVAL);
    };
    if pos.saturating_add(bytes.len() as u64) > WRITE_AT_LIMIT {
        return err(EFBIG);
    }
    let r = std::fs::OpenOptions::new()
        .write(true)
        .open(path)
        .and_then(|mut f| f.seek(SeekFrom::Start(pos)).and_then(|_| f.write_all(bytes)));
    match r {
        Ok(()) => (bytes.len() as i64, Vec::new()),
        Err(e) => io_err(&e),
    }
}

#[cfg(not(target_os = "none"))]
fn read_at(path: &str, pos: u64, len: u64) -> (i64, Vec<u8>) {
    use std::io::{Read, Seek, SeekFrom};
    let mut f = match std::fs::File::open(path) {
        Ok(f) => f,
        Err(e) => return io_err(&e),
    };
    if let Err(e) = f.seek(SeekFrom::Start(pos)) {
        return io_err(&e);
    }
    let mut buf = Vec::new();
    match f.take(len).read_to_end(&mut buf) {
        Ok(_) => data(buf),
        Err(e) => io_err(&e),
    }
}

fn parent_of(p: &str) -> String {
    path_parent(p).map_or("/".to_string(), str::to_string)
}

/// Parent of a Unix path, like `std::path::Path::parent` (which needs `std`): `None` for `/`
/// and the empty path, `""` for a relative name without a directory.
pub fn path_parent(p: &str) -> Option<&str> {
    #[cfg(not(target_os = "none"))]
    return std::path::Path::new(p).parent().map(|d| d.to_str().unwrap_or(""));
    #[cfg(target_os = "none")]
    return path_parent_str(p);
}

/// `path_parent` on strings only (the version without `std`; checked against `Path` in tests).
#[cfg(any(test, target_os = "none"))]
fn path_parent_str(p: &str) -> Option<&str> {
    // components as Path sees them: empty ones and `.` (except a leading one) are skipped
    let abs = p.starts_with('/');
    let comps: Vec<&str> = p
        .split('/')
        .enumerate()
        .filter(|&(i, c)| !c.is_empty() && (c != "." || i == 0))
        .map(|(_, c)| c)
        .collect();
    let last = comps.last()?;
    // the parent ends where the last component starts (its last occurrence), without the
    // separators and `.` components before it
    let end = p.rfind(last).unwrap_or(0);
    let mut head = &p[..end];
    loop {
        let t = head.trim_end_matches('/');
        match t.strip_suffix("/.") {
            Some(r) if !r.is_empty() || abs => head = r,
            _ => {
                head = t;
                break;
            }
        }
    }
    if head.is_empty() && abs {
        return Some("/");
    }
    Some(head)
}

fn data(bytes: Vec<u8>) -> (i64, Vec<u8>) {
    (bytes.len() as i64, bytes)
}

fn err(code: i64) -> (i64, Vec<u8>) {
    (-code, Vec::new())
}

fn ok() -> (i64, Vec<u8>) {
    (0, Vec::new())
}

/// Système réel (`std::fs`, `sh`). Le répertoire courant est celui du processus.
#[derive(Default)]
#[cfg(feature = "native")]
pub struct RealFs {
    /// Modifications de l'environnement (`None` = variable supprimée) ; évite `set_var` dans un processus multi-thread.
    env: BTreeMap<String, Option<String>>,
    jobs: BTreeMap<u64, RealJob>,
    next_job: u64,
    /// Répertoire de travail des programmes lancés (`EXEC_DIR`).
    exec_dir: Option<String>,
    /// Variables des programmes lancés (`EXEC_ENV`) : `None` = supprimée.
    exec_env: Vec<(String, Option<String>)>,
    io_jobs: BTreeMap<u64, IoJob>,
    notifier: Notifier,
    net: crate::net::Net,
    /// Verrous tenus (`FLOCK`) : le fichier ouvert porte le verrou, le fermer le libère.
    locks: BTreeMap<u64, std::fs::File>,
    next_lock: u64,
}

/// Argument de `FLOCK` : `Some(Ok(exclusif))` pour prendre, `Some(Err(n))` pour libérer le verrou n.
fn parse_flock(b: &[u8]) -> Option<Result<bool, u64>> {
    match text(b)?.trim() {
        "ex" => Some(Ok(true)),
        "sh" => Some(Ok(false)),
        t => Some(Err(t.strip_prefix("un ")?.trim().parse().ok()?)),
    }
}

#[cfg(not(target_os = "none"))]
fn real_fsync(p: &str) -> (i64, Vec<u8>) {
    unit(std::fs::File::open(p).and_then(|f| f.sync_all()))
}

#[cfg(feature = "native")]
impl RealFs {
    fn flock(&mut self, p: &str, b: &[u8]) -> (i64, Vec<u8>) {
        use std::os::fd::AsRawFd;
        match parse_flock(b) {
            Some(Ok(exclusive)) => {
                let f = match std::fs::OpenOptions::new().read(true).append(true).create(true).open(p) {
                    Ok(f) => f,
                    Err(e) => return io_err(&e),
                };
                let how = if exclusive { libc::LOCK_EX } else { libc::LOCK_SH };
                // SAFETY: descripteur valide, tenu par `f` pendant l'appel.
                if unsafe { libc::flock(f.as_raw_fd(), how | libc::LOCK_NB) } != 0 {
                    let e = std::io::Error::last_os_error();
                    return if e.kind() == std::io::ErrorKind::WouldBlock {
                        err(EAGAIN)
                    } else {
                        io_err(&e)
                    };
                }
                self.next_lock += 1;
                self.locks.insert(self.next_lock, f);
                (self.next_lock as i64, Vec::new())
            }
            Some(Err(n)) => self.locks.remove(&n).map_or_else(|| err(ENOENT), |_| ok()),
            None => err(EINVAL),
        }
    }
}

/// Opérations réseau (`NET_*`) : `None` si `op` n'en est pas une.
pub fn net_call(net: &mut dyn crate::net::NetOps, op: u64, pa: &str, b: &[u8]) -> Option<(i64, Vec<u8>)> {
    let id = pa.trim().parse::<u64>().ok();
    let pb = core::str::from_utf8(b).unwrap_or("");
    let with = |f: &mut dyn FnMut(u64) -> (i64, Vec<u8>)| id.map_or_else(|| err(EINVAL), f);
    Some(match op {
        NET_LISTEN => net.listen(pa, pb),
        NET_CONNECT => net.connect(pa, pb),
        NET_ACCEPT => with(&mut |i| net.accept(i)),
        NET_WRITE => with(&mut |i| net.write(i, b)),
        NET_READ => with(&mut |i| net.read(i, pb.trim().parse().unwrap_or(65536))),
        NET_STATE => with(&mut |i| net.state(i)),
        NET_CLOSE => with(&mut |i| net.close(i)),
        NET_INFO => with(&mut |i| net.info(i, pb.trim())),
        _ => return None,
    })
}

/// TLS_CERT (RealFs) : certificat auto-signé écrit dans le répertoire `dir`.
#[cfg(feature = "native")]
fn real_cert(dir: &str, hosts: &[u8]) -> (i64, Vec<u8>) {
    use std::os::unix::fs::OpenOptionsExt;
    let Some(hosts) = text(hosts) else { return err(EINVAL) };
    let (cert, key, fp) = match crate::net::cert_gen(hosts) {
        Ok(x) => x,
        Err(e) => return (-EINVAL, e.into_bytes()),
    };
    if let Err(e) = std::fs::create_dir_all(dir) {
        return io_err(&e);
    }
    let dir = std::path::Path::new(dir);
    if let Err(e) = std::fs::write(dir.join("cert.pem"), cert) {
        return io_err(&e);
    }
    let written = std::fs::OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(dir.join("key.pem"))
        .and_then(|mut f| std::io::Write::write_all(&mut f, key.as_bytes()));
    match written {
        Ok(()) => data(fp.into_bytes()),
        Err(e) => io_err(&e),
    }
}

/// Entrées de `EXEC_ENV`.
fn parse_exec_env(a: &[u8]) -> Vec<(String, Option<String>)> {
    a.split(|&c| c == 0)
        .filter(|e| !e.is_empty())
        .filter_map(|e| {
            let e = core::str::from_utf8(e).ok()?;
            Some(match e.split_once('=') {
                Some((k, v)) => (k.to_string(), Some(v.to_string())),
                None => (e.to_string(), None),
            })
        })
        .collect()
}

/// Job à entrées-sorties pilotées (`JOB_START`) : des threads écrivent l'entrée, lisent les sorties
/// et attendent la fin du programme ; chaque événement passe par le `Notifier`.
#[cfg(not(target_os = "none"))]
struct IoJob {
    pid: u32,
    /// `None` : entrée fermée (le thread écrivain ferme le tube après la file).
    stdin: Option<mpsc::Sender<Vec<u8>>>,
    out: Arc<Stream>,
    /// `None` : stderr fusionné dans `out`.
    err: Option<Arc<Stream>>,
    status: Arc<Mutex<Option<i64>>>,
}

#[cfg(not(target_os = "none"))]
impl IoJob {
    fn state(&self) -> i64 {
        let running = self.status.lock().unwrap().is_none();
        let out = self.out.buf.lock().unwrap();
        let err = self.err.as_ref().map(|e| e.buf.lock().unwrap());
        job_state(running, &out, err.as_deref())
    }
}

/// Lit `r` jusqu'à la fin dans `buf`, en signalant chaque morceau.
/// Lit `r` jusqu'à la fin dans `s`, en signalant chaque morceau ; attend que la VM lise quand plus
/// de `STREAM_LIMIT` octets sont en attente (le programme est alors bloqué sur son tube plein).
#[cfg(not(target_os = "none"))]
fn pump_reader(mut r: impl std::io::Read + Send + 'static, s: Arc<Stream>, n: Notifier) {
    std::thread::spawn(move || {
        let mut chunk = [0u8; 4096];
        loop {
            match r.read(&mut chunk) {
                Ok(0) | Err(_) => break,
                Ok(k) => {
                    let mut b = s.buf.lock().unwrap();
                    if !b.discard {
                        b.data.extend_from_slice(&chunk[..k]);
                    }
                    while b.data.len() >= STREAM_LIMIT && !b.discard {
                        b = s.room.wait(b).unwrap();
                    }
                    drop(b);
                    n.notify(JOBS_VECTOR);
                }
            }
        }
        s.buf.lock().unwrap().eof = true;
        n.notify(JOBS_VECTOR);
    });
}

#[cfg(not(target_os = "none"))]
struct RealJob {
    child: std::process::Child,
    out: alloc::sync::Arc<crate::sys::Mutex<Vec<u8>>>,
    reader: Option<std::thread::JoinHandle<()>>,
    status: Option<i64>,
}

/// Arguments de `JOB_READ` : `flux[ max]` (flux 1 stdout, 2 stderr ; max = octets, illimité par défaut).
fn read_args(b: &[u8]) -> (u64, usize) {
    let t = text(b).unwrap_or("1");
    let mut it = t.split(' ');
    let which = it.next().and_then(|w| w.parse().ok()).unwrap_or(1);
    let max = it.next().and_then(|m| m.parse().ok()).unwrap_or(usize::MAX);
    (which, max)
}

fn job_id(a: &[u8]) -> Option<u64> {
    text(a)?.parse().ok()
}

#[cfg(feature = "native")]
fn exit_code(st: std::process::ExitStatus) -> i64 {
    use std::os::unix::process::ExitStatusExt;
    st.code().map_or_else(|| st.signal().map_or(255, |s| 128 + i64::from(s)), i64::from)
}

fn valid_name(n: &str) -> bool {
    !n.is_empty() && !n.contains(['=', '\0'])
}

fn split_argv(a: &[u8]) -> Option<Vec<&str>> {
    let body = a.strip_suffix(&[0])?;
    let v: Option<Vec<&str>> = body.split(|&c| c == 0).map(text).collect();
    v.filter(|v| !v[0].is_empty())
}

fn env_list(vars: &BTreeMap<String, String>) -> Vec<u8> {
    let mut out = Vec::new();
    for (k, v) in vars {
        out.extend_from_slice(format!("{k}={v}\0").as_bytes());
    }
    out
}

#[cfg(unix)]
#[cfg(not(target_os = "none"))]
fn real_mode(m: &std::fs::Metadata) -> i64 {
    use std::os::unix::fs::PermissionsExt;
    i64::from(m.permissions().mode() & 0o7777)
}

#[cfg(not(unix))]
#[cfg(not(target_os = "none"))]
fn real_mode(_: &std::fs::Metadata) -> i64 {
    0o644
}

#[cfg(all(unix, feature = "native"))]
fn real_owner(m: &std::fs::Metadata) -> String {
    use std::os::unix::fs::MetadataExt;
    // noms retenus : getpwuid_r / getgrgid_r relisent /etc/passwd et /etc/group (ou interrogent un
    // annuaire) à chaque appel, et find / ls en font un par entrée
    type Names = crate::sys::Mutex<crate::sys::HashMap<(u32, u32), String>>;
    static NAMES: crate::sys::OnceLock<Names> = crate::sys::OnceLock::new();
    let key = (m.uid(), m.gid());
    let names = NAMES.get_or_init(|| crate::sys::Mutex::new(crate::sys::HashMap::new()));
    if let Some(n) = names.lock().unwrap_or_else(|e| e.into_inner()).get(&key) {
        return n.clone();
    }
    let n = real_owner_lookup(m);
    names.lock().unwrap_or_else(|e| e.into_inner()).insert(key, n.clone());
    n
}

#[cfg(all(unix, feature = "native"))]
fn real_owner_lookup(m: &std::fs::Metadata) -> String {
    use std::ffi::CStr;
    use std::os::unix::fs::MetadataExt;
    let mut buf = vec![0 as libc::c_char; 4096];
    let user = unsafe {
        let mut pw: libc::passwd = core::mem::zeroed();
        let mut res: *mut libc::passwd = core::ptr::null_mut();
        if libc::getpwuid_r(m.uid(), &mut pw, buf.as_mut_ptr(), buf.len(), &mut res) == 0 && !res.is_null() {
            CStr::from_ptr(pw.pw_name).to_string_lossy().into_owned()
        } else {
            m.uid().to_string()
        }
    };
    let group = unsafe {
        let mut gr: libc::group = core::mem::zeroed();
        let mut res: *mut libc::group = core::ptr::null_mut();
        if libc::getgrgid_r(m.gid(), &mut gr, buf.as_mut_ptr(), buf.len(), &mut res) == 0 && !res.is_null() {
            CStr::from_ptr(gr.gr_name).to_string_lossy().into_owned()
        } else {
            m.gid().to_string()
        }
    };
    format!("{user} {group}")
}

#[cfg(not(all(unix, feature = "native")))]
#[cfg(not(target_os = "none"))]
fn real_owner(_: &std::fs::Metadata) -> String {
    "user group".into()
}

#[cfg(unix)]
fn real_time() -> (i64, Vec<u8>) {
    let now = crate::sys::SystemTime::now()
        .duration_since(crate::sys::UNIX_EPOCH)
        .unwrap_or_default();
    let secs = now.as_secs() as i64;
    data(format!("{secs} {} {}", now.subsec_micros(), local_offset(secs)).into_bytes())
}

/// Décalage du fuseau local (secondes) à l'instant `secs`.
#[cfg(all(unix, feature = "native"))]
fn local_offset(secs: i64) -> i64 {
    let t = secs as libc::time_t;
    let mut tm: libc::tm = unsafe { core::mem::zeroed() };
    if unsafe { libc::localtime_r(&t, &mut tm) }.is_null() {
        return 0;
    }
    #[allow(clippy::unnecessary_cast)]
    let off = tm.tm_gmtoff as i64;
    off
}

#[cfg(not(all(unix, feature = "native")))]
fn local_offset(_: i64) -> i64 {
    0
}

#[cfg(all(unix, feature = "native"))]
fn real_disk(path: &str) -> (i64, Vec<u8>) {
    let Ok(c) = std::ffi::CString::new(path) else { return err(EINVAL) };
    let mut st: libc::statvfs = unsafe { core::mem::zeroed() };
    if unsafe { libc::statvfs(c.as_ptr(), &mut st) } != 0 {
        return io_err(&std::io::Error::last_os_error());
    }
    #[allow(clippy::unnecessary_cast)]
    let (frsize, blocks, avail) = (st.f_frsize as u64, st.f_blocks as u64, st.f_bavail as u64);
    data(format!("{} {}", blocks * frsize, avail * frsize).into_bytes())
}

#[cfg(not(all(unix, feature = "native")))]
fn real_disk(_: &str) -> (i64, Vec<u8>) {
    err(ENOSYS)
}

#[cfg(not(target_os = "none"))]
fn real_chmod(path: &str, mode: u32) -> std::io::Result<()> {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(path, std::fs::Permissions::from_mode(mode))
    }
    #[cfg(not(unix))]
    {
        let _ = (path, mode);
        Err(std::io::Error::from_raw_os_error(ENOSYS as i32))
    }
}

#[cfg(not(target_os = "none"))]
fn real_symlink(target: &str, link: &str) -> std::io::Result<()> {
    #[cfg(unix)]
    {
        std::os::unix::fs::symlink(target, link)
    }
    #[cfg(not(unix))]
    {
        let _ = (target, link);
        Err(std::io::Error::from_raw_os_error(ENOSYS as i32))
    }
}

/// `Command::spawn` with no two-step close-on-exec descriptor being made meanwhile
/// (`crate::net::SPAWN_LOCK`): the child inherits none of the VM's pipes.
#[cfg(feature = "native")]
fn spawn_child(cmd: &mut std::process::Command) -> std::io::Result<std::process::Child> {
    let _g = crate::net::spawn_guard();
    cmd.spawn()
}

#[cfg(feature = "native")]
impl RealFs {
    fn vars(&self) -> BTreeMap<String, String> {
        let mut m: BTreeMap<String, String> = std::env::vars_os()
            .filter_map(|(k, v)| Some((k.into_string().ok()?, v.into_string().ok()?)))
            .collect();
        for (k, v) in &self.env {
            match v {
                Some(v) => m.insert(k.clone(), v.clone()),
                None => m.remove(k),
            };
        }
        m
    }

    fn command(&self, argv: &[&str]) -> std::process::Command {
        let mut cmd = std::process::Command::new(argv[0]);
        cmd.args(&argv[1..]);
        if let Some(d) = &self.exec_dir {
            cmd.current_dir(d);
        }
        for (k, v) in &self.exec_env {
            match v {
                Some(v) => cmd.env(k, v),
                None => cmd.env_remove(k),
            };
        }
        for (k, v) in &self.env {
            match v {
                Some(v) => cmd.env(k, v),
                None => cmd.env_remove(k),
            };
        }
        cmd
    }

    fn spawn(&mut self, argv: &[&str], input: &[u8]) -> (i64, Vec<u8>) {
        use std::io::{Read, Write};
        use std::process::Stdio;
        let Ok((mut reader, writer)) = std::io::pipe() else {
            return err(EIO);
        };
        let Ok(w2) = writer.try_clone() else { return err(EIO) };
        let mut cmd = self.command(argv);
        cmd.stdin(Stdio::piped()).stdout(writer).stderr(w2);
        let mut child = match spawn_child(&mut cmd) {
            Ok(c) => c,
            Err(e) => return io_err(&e),
        };
        drop(cmd);
        let mut stdin = child.stdin.take();
        let input = input.to_vec();
        std::thread::spawn(move || {
            if let Some(si) = stdin.as_mut() {
                let _ = si.write_all(&input);
            }
        });
        let out = alloc::sync::Arc::new(crate::sys::Mutex::new(Vec::new()));
        let sink = alloc::sync::Arc::clone(&out);
        let handle = std::thread::spawn(move || {
            let mut buf = [0u8; 4096];
            while let Ok(n) = reader.read(&mut buf) {
                if n == 0 {
                    break;
                }
                sink.lock().unwrap().extend_from_slice(&buf[..n]);
            }
        });
        self.next_job += 1;
        let id = self.next_job;
        self.jobs.insert(
            id,
            RealJob {
                child,
                out,
                reader: Some(handle),
                status: None,
            },
        );
        (id as i64, Vec::new())
    }

    fn poll_job(&mut self, id: Option<u64>, wait_ms: u64) -> (i64, Vec<u8>) {
        let Some(job) = id.and_then(|i| self.jobs.get_mut(&i)) else {
            return err(ENOENT);
        };
        let deadline = crate::sys::Instant::now() + Duration::from_millis(wait_ms);
        while job.status.is_none() {
            match job.child.try_wait() {
                Ok(Some(st)) => {
                    if let Some(r) = job.reader.take() {
                        let _ = r.join();
                    }
                    job.status = Some(exit_code(st));
                }
                Ok(None) if crate::sys::Instant::now() < deadline => {
                    crate::sys::sleep(Duration::from_millis(5));
                }
                Ok(None) => break,
                Err(e) => return io_err(&e),
            }
        }
        let out = job.out.lock().unwrap().clone();
        (job.status.unwrap_or(-EAGAIN), out)
    }

    fn job_start(&mut self, argv: &[&str], opts: &str) -> (i64, Vec<u8>) {
        use std::io::Write;
        use std::process::Stdio;
        let merge = opts.split(' ').any(|o| o == "merge");
        let quiet = opts.split(' ').any(|o| o == "quiet");
        let mut cmd = self.command(argv);
        cmd.stdin(Stdio::piped());
        let mut merged_reader = None;
        if quiet {
            // un descendant détaché qui garderait nos tubes empêcherait de voir la fin des flux
            cmd.stdout(Stdio::null()).stderr(Stdio::null());
        } else if merge {
            let Ok((reader, writer)) = std::io::pipe() else { return err(EIO) };
            let Ok(w2) = writer.try_clone() else { return err(EIO) };
            cmd.stdout(writer).stderr(w2);
            merged_reader = Some(reader);
        } else {
            cmd.stdout(Stdio::piped()).stderr(Stdio::piped());
        }
        let mut child = match spawn_child(&mut cmd) {
            Ok(c) => c,
            Err(e) => return io_err(&e),
        };
        drop(cmd);
        let n = self.notifier.clone();
        let out = Arc::new(Stream::default());
        let mut err_buf = None;
        match merged_reader {
            Some(r) => pump_reader(r, Arc::clone(&out), n.clone()),
            None if quiet => out.buf.lock().unwrap().eof = true,
            None => {
                if let Some(o) = child.stdout.take() {
                    pump_reader(o, Arc::clone(&out), n.clone());
                }
                let e = Arc::new(Stream::default());
                if let Some(es) = child.stderr.take() {
                    pump_reader(es, Arc::clone(&e), n.clone());
                }
                err_buf = Some(e);
            }
        }
        // écrivain : vide la file dans le tube, le ferme quand l'émetteur est abandonné (JOB_CLOSE)
        let (tx, rx) = mpsc::channel::<Vec<u8>>();
        if let Some(mut stdin) = child.stdin.take() {
            std::thread::spawn(move || {
                while let Ok(d) = rx.recv() {
                    if stdin.write_all(&d).is_err() {
                        break;
                    }
                }
            });
        }
        let pid = child.id();
        let status = Arc::new(Mutex::new(None));
        let st = Arc::clone(&status);
        let n2 = n.clone();
        std::thread::spawn(move || {
            let code = child.wait().map_or(255, exit_code);
            *st.lock().unwrap() = Some(code);
            n2.notify(JOBS_VECTOR);
        });
        self.next_job += 1;
        let id = self.next_job;
        self.io_jobs.insert(
            id,
            IoJob {
                pid,
                stdin: Some(tx),
                out,
                err: err_buf,
                status,
            },
        );
        (id as i64, Vec::new())
    }

    /// Opérations des jobs à entrées-sorties pilotées ; `None` si `id` n'en est pas un.
    fn io_job_call(&mut self, op: u64, id: Option<u64>, b: &[u8]) -> Option<(i64, Vec<u8>)> {
        let job = self.io_jobs.get_mut(&id?)?;
        Some(match op {
            JOB_WRITE => match &job.stdin {
                _ if job.status.lock().unwrap().is_some() => err(EPIPE),
                Some(tx) => {
                    let _ = tx.send(b.to_vec());
                    ok()
                }
                None => err(EINVAL),
            },
            JOB_CLOSE => {
                job.stdin = None;
                ok()
            }
            JOB_READ => {
                let (which, max) = read_args(b);
                let buf = if which == 2 { job.err.as_ref() } else { Some(&job.out) };
                match buf {
                    Some(buf) => data(buf.take(max)),
                    None => data(Vec::new()),
                }
            }
            JOB_STATE => (job.state(), Vec::new()),
            POLL | WAIT => (job.status.lock().unwrap().unwrap_or(-EAGAIN), Vec::new()),
            KILL => {
                if job.status.lock().unwrap().is_none() {
                    // SAFETY: pid d'un enfant que nous possédons (attendu par son thread).
                    unsafe {
                        libc::kill(job.pid as libc::pid_t, libc::SIGTERM);
                    }
                }
                // libère les lecteurs bloqués par la contre-pression
                job.out.abandon();
                if let Some(e) = &job.err {
                    e.abandon();
                }
                ok()
            }
            FORGET => {
                if job.status.lock().unwrap().is_some() {
                    job.out.abandon();
                    if let Some(e) = &job.err {
                        e.abandon();
                    }
                    self.io_jobs.remove(&id?);
                }
                ok()
            }
            _ => return None,
        })
    }

    fn kill_job(&mut self, id: Option<u64>) -> (i64, Vec<u8>) {
        let Some(job) = id.and_then(|i| self.jobs.get_mut(&i)) else {
            return err(ENOENT);
        };
        if job.status.is_none() {
            // SAFETY: pid d'un enfant que nous possédons et n'avons pas encore attendu.
            unsafe {
                libc::kill(job.child.id() as libc::pid_t, libc::SIGTERM);
            }
        }
        ok()
    }

    fn exec_tty(&self, argv: &[&str]) -> (i64, Vec<u8>) {
        match spawn_child(&mut self.command(argv)).and_then(|mut c| c.wait()) {
            Ok(st) => (i64::from(st.code().unwrap_or(255)), Vec::new()),
            Err(e) => io_err(&e),
        }
    }

    fn exec(&self, argv: &[&str], input: &[u8]) -> (i64, Vec<u8>) {
        use std::io::{Read, Write};
        use std::process::Stdio;
        let Ok((mut reader, writer)) = std::io::pipe() else {
            return err(EIO);
        };
        let mut cmd = self.command(argv);
        cmd.stdin(Stdio::piped());
        let Ok(w2) = writer.try_clone() else { return err(EIO) };
        cmd.stdout(writer).stderr(w2);
        let mut child = match spawn_child(&mut cmd) {
            Ok(c) => c,
            Err(e) => return io_err(&e),
        };
        drop(cmd);
        let mut stdin = child.stdin.take();
        let input = input.to_vec();
        let feeder = std::thread::spawn(move || {
            if let Some(si) = stdin.as_mut() {
                let _ = si.write_all(&input);
            }
        });
        let mut out = Vec::new();
        let _ = reader.read_to_end(&mut out);
        let _ = feeder.join();
        match child.wait() {
            Ok(st) => (i64::from(st.code().unwrap_or(255)), out),
            Err(e) => io_err(&e),
        }
    }
}

#[cfg(not(target_os = "none"))]
fn io_err(e: &std::io::Error) -> (i64, Vec<u8>) {
    (-i64::from(e.raw_os_error().unwrap_or(EIO as i32)), Vec::new())
}

#[cfg(not(target_os = "none"))]
fn unit(r: std::io::Result<()>) -> (i64, Vec<u8>) {
    r.map_or_else(|e| io_err(&e), |()| ok())
}

fn text(b: &[u8]) -> Option<&str> {
    core::str::from_utf8(b).ok()
}

#[cfg(feature = "native")]
impl Fs for RealFs {
    fn set_notifier(&mut self, n: Notifier) {
        self.net.set_notifier(n.clone());
        self.notifier = n;
    }

    fn busy(&self) -> bool {
        self.net.busy()
            || self.io_jobs.values().any(|j| {
                j.status.lock().unwrap().is_none()
                    || !j.out.buf.lock().unwrap().eof
                    || j.err.as_ref().is_some_and(|e| !e.buf.lock().unwrap().eof)
            })
    }

    fn call(&mut self, op: u64, a: &[u8], b: &[u8]) -> (i64, Vec<u8>) {
        use std::io::Write;
        let Some(pa) = text(a) else { return err(EINVAL) };
        if let Some(r) = net_call(&mut self.net, op, pa, b) {
            return r;
        }
        if op == FD {
            return crate::net::fd_call(&mut self.net, pa, b);
        }
        match op {
            STAT_ALL => real_stat_all(pa),
            READDIR_STAT => real_readdir_stat(pa),
            CRYPTO => crate::net::crypto(pa, b, &mut crate::net::system_random),
            TLS_CERT => real_cert(pa, b),
            CWD => match std::env::current_dir() {
                Ok(d) => data(d.to_string_lossy().into_owned().into_bytes()),
                Err(e) => io_err(&e),
            },
            CHDIR => unit(std::env::set_current_dir(pa)),
            EXEC_DIR => {
                self.exec_dir = (!pa.is_empty()).then(|| pa.to_string());
                ok()
            }
            EXEC_ENV => {
                self.exec_env = parse_exec_env(a);
                ok()
            }
            LSTAT_KIND => match std::fs::symlink_metadata(pa) {
                Ok(m) => (if m.is_symlink() { 2 } else { i64::from(m.is_dir()) }, Vec::new()),
                Err(e) => io_err(&e),
            },
            STAT_KIND | STAT_SIZE | STAT_MTIME => match std::fs::metadata(pa) {
                Ok(m) => (
                    match op {
                        STAT_KIND => i64::from(m.is_dir()),
                        STAT_SIZE => m.len() as i64,
                        _ => m
                            .modified()
                            .ok()
                            .and_then(|t| t.duration_since(crate::sys::UNIX_EPOCH).ok())
                            .map_or(0, |d| d.as_secs() as i64),
                    },
                    Vec::new(),
                ),
                Err(e) => io_err(&e),
            },
            STAT_MODE => std::fs::metadata(pa).map_or_else(|e| io_err(&e), |m| (real_mode(&m), Vec::new())),
            STAT_OWNER => std::fs::metadata(pa).map_or_else(|e| io_err(&e), |m| data(real_owner(&m).into_bytes())),
            CHMOD => match text(b).and_then(|t| t.parse::<u32>().ok()) {
                Some(mode) => unit(real_chmod(pa, mode)),
                None => err(EINVAL),
            },
            TOUCH => unit(
                std::fs::OpenOptions::new()
                    .create(true)
                    .append(true)
                    .open(pa)
                    .and_then(|f| f.set_modified(crate::sys::SystemTime::now())),
            ),
            SYMLINK => match text(b) {
                Some(link) => unit(real_symlink(pa, link)),
                None => err(EINVAL),
            },
            READLINK => std::fs::read_link(pa).map_or_else(|e| io_err(&e), |t| data(t.to_string_lossy().into_owned().into_bytes())),
            DISK => real_disk(pa),
            TIME => real_time(),
            FSYNC => real_fsync(pa),
            FLOCK => self.flock(pa, b),
            TRUNCATE => match text(b).and_then(|t| t.trim().parse::<u64>().ok()) {
                Some(n) => unit(std::fs::OpenOptions::new().write(true).open(pa).and_then(|f| f.set_len(n))),
                None => err(EINVAL),
            },
            READDIR => match std::fs::read_dir(pa) {
                Ok(rd) => {
                    let mut names: Vec<String> = rd
                        .filter_map(|e| e.ok())
                        .map(|e| e.file_name().to_string_lossy().into_owned())
                        .collect();
                    names.sort();
                    let mut out = Vec::new();
                    for n in names {
                        out.extend_from_slice(n.as_bytes());
                        out.push(0);
                    }
                    data(out)
                }
                Err(e) => io_err(&e),
            },
            MKDIR => unit(std::fs::create_dir(pa)),
            UNLINK => unit(std::fs::remove_file(pa)),
            RMDIR => unit(std::fs::remove_dir(pa)),
            RENAME => match text(b) {
                Some(pb) => unit(std::fs::rename(pa, pb)),
                None => err(EINVAL),
            },
            READ_FILE => std::fs::read(pa).map_or_else(|e| io_err(&e), data),
            READ_AT => match parse_range(b) {
                Some((pos, len)) => read_at(pa, pos, len),
                None => err(EINVAL),
            },
            WRITE_FILE => unit(std::fs::write(pa, b)),
            WRITE_AT => write_at(pa, b),
            APPEND_FILE => unit(
                std::fs::OpenOptions::new()
                    .create(true)
                    .append(true)
                    .open(pa)
                    .and_then(|mut f| f.write_all(b)),
            ),
            RUN => self.exec(&["sh", "-c", &format!("({pa}) 2>&1")], b""),
            GETENV => self.vars().remove(pa).map_or_else(|| err(ENOENT), |v| data(v.into_bytes())),
            SETENV => match text(b) {
                Some(v) if valid_name(pa) => {
                    self.env.insert(pa.to_string(), Some(v.to_string()));
                    ok()
                }
                _ => err(EINVAL),
            },
            UNSETENV if valid_name(pa) => {
                self.env.insert(pa.to_string(), None);
                ok()
            }
            ENVLIST => data(env_list(&self.vars())),
            EXEC => split_argv(a).map_or_else(|| err(EINVAL), |argv| self.exec(&argv, b)),
            EXEC_TTY => split_argv(a).map_or_else(|| err(EINVAL), |argv| self.exec_tty(&argv)),
            SPAWN => match split_argv(a) {
                Some(argv) => self.spawn(&argv, b),
                None => err(EINVAL),
            },
            JOB_START => match (split_argv(a), text(b)) {
                (Some(argv), Some(opts)) => self.job_start(&argv, opts),
                _ => err(EINVAL),
            },
            POLL | WAIT | KILL | FORGET | JOB_WRITE | JOB_CLOSE | JOB_READ | JOB_STATE
                if job_id(a).is_some_and(|i| self.io_jobs.contains_key(&i)) =>
            {
                self.io_job_call(op, job_id(a), b).unwrap_or_else(|| err(ENOENT))
            }
            JOB_WRITE | JOB_CLOSE | JOB_READ | JOB_STATE => err(ENOENT),
            POLL => self.poll_job(job_id(a), 0),
            WAIT => self.poll_job(job_id(a), job_id(b).unwrap_or(0)),
            KILL => self.kill_job(job_id(a)),
            FORGET => {
                let id = job_id(a);
                if id.and_then(|i| self.jobs.get(&i)).is_some_and(|j| j.status.is_some()) {
                    self.jobs.remove(&id.unwrap_or(0));
                }
                ok()
            }
            _ => err(ENOSYS),
        }
    }
}

/// Système de fichiers en mémoire pour les tests : chemins absolus normalisés, `echo` comme seule commande.
pub struct MemFs {
    files: BTreeMap<String, Vec<u8>>,
    dirs: BTreeSet<String>,
    mtimes: BTreeMap<String, u64>,
    clock: u64,
    cwd: String,
    env: BTreeMap<String, String>,
    links: BTreeMap<String, String>,
    modes: BTreeMap<String, u32>,
    jobs: BTreeMap<u64, MemJob>,
    next_job: u64,
    /// Répertoire de travail des programmes simulés (`EXEC_DIR`, affiché par `pwd`).
    exec_dir: Option<String>,
    /// Variables des programmes simulés (`EXEC_ENV`, vues par `printenv`).
    exec_env: Vec<(String, Option<String>)>,
    io_jobs: BTreeMap<u64, MemIoJob>,
    notifier: Notifier,
    /// Heure murale simulée (`TIME`) : secondes UTC, décalage local.
    time: (i64, i64),
    /// Chemins reçus par les ouvreurs simulés `xdg-open` et `open` (listés par `memfs-opened`).
    opened: Vec<String>,
    /// Presse-papiers simulé (`wl-copy` / `wl-paste`), `None` = vide.
    clipboard: Option<Vec<u8>>,
    /// Réseau simulé (déterministe).
    net: crate::net::MemNet,
    /// Durabilité (`FSYNC`, `crash`) : chaque fichier a un inode ; `dnames` = noms sur disque (fixés
    /// par la synchronisation de leur répertoire), `dcontent` = contenu sur disque de chaque inode
    /// (fixé par la synchronisation du fichier). Les répertoires sont durables dès leur création.
    ino: BTreeMap<String, u64>,
    next_ino: u64,
    dnames: BTreeMap<String, u64>,
    dcontent: BTreeMap<u64, Vec<u8>>,
    /// Verrous (`FLOCK`) : n° → (chemin, exclusif).
    locks: BTreeMap<u64, (String, bool)>,
    next_lock: u64,
    /// Test bed for long file operations (`testbed.rs`): faults, quota, read-only places, volumes,
    /// virtual patterns and sinks.
    bed: testbed::TestBed,
}

/// Job simulé à entrées-sorties pilotées (`JOB_START`), déterministe (piloté par les événements, pas
/// par le temps) : `cat` renvoie sur sa sortie ce qu'il reçoit et finit à la fermeture de son entrée ;
/// `sleep` ne finit qu'au `KILL` (143) ; `follow MSG` écrit MSG sur sa sortie puis attend le `KILL`
/// (comme `tail -f` : sortie au fil de l'eau d'un programme qui ne finit pas) ; `warn MSG` écrit MSG
/// sur stderr et finit (statut 3) ; les autres programmes simulés (`echo`…) finissent tout de suite.
struct MemIoJob {
    cat: bool,
    /// `wl-copy` simulé : l'entrée devient le presse-papiers à sa fermeture.
    clip: Option<Vec<u8>>,
    out: StreamBuf,
    /// `None` : stderr fusionné dans `out`.
    err: Option<StreamBuf>,
    status: Option<i64>,
}

impl MemIoJob {
    fn finish(&mut self, status: i64) {
        self.status.get_or_insert(status);
        self.out.eof = true;
        if let Some(e) = &mut self.err {
            e.eof = true;
        }
    }
}

/// Job simulé : les programmes sont instantanés, sauf `sleep` qui ne finit qu'au premier `WAIT` (ou `KILL`, statut 143).
struct MemJob {
    status: Option<i64>,
    out: Vec<u8>,
}

impl Default for MemFs {
    fn default() -> Self {
        MemFs {
            files: BTreeMap::new(),
            dirs: BTreeSet::from(["/".to_string()]),
            mtimes: BTreeMap::new(),
            clock: 1000,
            cwd: "/".into(),
            env: BTreeMap::new(),
            links: BTreeMap::new(),
            modes: BTreeMap::new(),
            jobs: BTreeMap::new(),
            next_job: 0,
            exec_dir: None,
            exec_env: Vec::new(),
            io_jobs: BTreeMap::new(),
            notifier: Notifier::default(),
            time: (MEMFS_TIME, 3600),
            opened: Vec::new(),
            clipboard: None,
            net: crate::net::MemNet::default(),
            ino: BTreeMap::new(),
            next_ino: 0,
            dnames: BTreeMap::new(),
            dcontent: BTreeMap::new(),
            locks: BTreeMap::new(),
            next_lock: 0,
            bed: testbed::TestBed::default(),
        }
    }
}

impl MemFs {
    /// Programmes simulés : echo, cat (stdin), printenv NOM, pwd (répertoire de `EXEC_DIR`), true, false,
    /// memfs-opened (chemins reçus par les ouvreurs simulés, un par ligne).
    fn exec(&self, argv: &[&str], input: &[u8]) -> (i64, Vec<u8>) {
        let args = &argv[1..];
        match argv[0] {
            "pwd" => (0, format!("{}\n", self.exec_dir.as_deref().unwrap_or(&self.cwd)).into_bytes()),
            "echo" => (0, format!("{}\n", args.join(" ")).into_bytes()),
            "cat" => (0, input.to_vec()),
            "true" => (0, Vec::new()),
            "memfs-opened" => (0, self.opened.iter().map(|p| format!("{p}\n")).collect::<String>().into_bytes()),
            "false" => (1, Vec::new()),
            "printenv" => {
                let name = args.first().copied().unwrap_or("");
                let v = match self.exec_env.iter().rev().find(|(k, _)| k == name) {
                    Some((_, v)) => v.clone(),
                    None => self.env.get(name).cloned(),
                };
                match v {
                    Some(v) => (0, format!("{v}\n").into_bytes()),
                    None => (1, Vec::new()),
                }
            }
            _ => err(ENOENT),
        }
    }

    pub fn new() -> Self {
        Self::default()
    }

    fn ino_of(&mut self, p: &str) -> u64 {
        if let Some(&i) = self.ino.get(p) {
            return i;
        }
        self.next_ino += 1;
        self.ino.insert(p.to_string(), self.next_ino);
        self.next_ino
    }

    fn fsync(&mut self, p: &str) -> (i64, Vec<u8>) {
        if self.dirs.contains(p) {
            let names: Vec<String> = self
                .children(p)
                .into_iter()
                .map(|n| if p == "/" { format!("/{n}") } else { format!("{p}/{n}") })
                .collect();
            self.dnames.retain(|k, _| parent_of(k) != p);
            for n in names {
                if self.files.contains_key(&n) {
                    let i = self.ino_of(&n);
                    self.dnames.insert(n, i);
                }
            }
            return ok();
        }
        let Some(cur) = self.files.get(p) else { return err(ENOENT) };
        let cur = cur.clone();
        let i = self.ino_of(p);
        let d = self.dcontent.entry(i).or_default();
        if cur.starts_with(d) {
            let n = d.len();
            d.extend_from_slice(&cur[n..]);
        } else {
            *d = cur;
        }
        ok()
    }

    /// Coupure de courant simulée : ne restent que les fichiers dont le nom a été synchronisé (par
    /// leur répertoire), avec leur contenu synchronisé ; d'une suite écrite après la dernière
    /// synchronisation (le contenu actuel prolonge le contenu sur disque), les `keep` premiers octets
    /// survivent aussi (écriture partielle). Les verrous tombent. Répertoires, liens et droits restent.
    pub fn crash(&mut self, keep: usize) {
        let mut files = BTreeMap::new();
        for (p, id) in &self.dnames {
            if !self.dirs.contains(&parent_of(p)) {
                continue;
            }
            let mut c = self.dcontent.get(id).cloned().unwrap_or_default();
            let cur = self.ino.iter().find(|(_, i)| *i == id).and_then(|(cp, _)| self.files.get(cp));
            if let Some(cur) = cur
                && cur.starts_with(&c)
            {
                let n = c.len();
                c.extend_from_slice(&cur[n..n + (cur.len() - n).min(keep)]);
            }
            files.insert(p.clone(), c);
        }
        // ce qui a survécu est sur disque
        self.dcontent = files.iter().map(|(p, c)| (self.dnames[p], c.clone())).collect();
        self.files = files;
        self.ino = self.dnames.clone();
        self.locks.clear();
        self.testbed_after_crash();
    }

    fn flock(&mut self, p: &str, b: &[u8]) -> (i64, Vec<u8>) {
        match parse_flock(b) {
            Some(Ok(exclusive)) => {
                if !self.files.contains_key(p) {
                    let r = self.write(p, b"", true);
                    if r.0 < 0 {
                        return r;
                    }
                }
                if self.locks.values().any(|(q, ex)| q == p && (exclusive || *ex)) {
                    return err(EAGAIN);
                }
                self.next_lock += 1;
                self.locks.insert(self.next_lock, (p.to_string(), exclusive));
                (self.next_lock as i64, Vec::new())
            }
            Some(Err(n)) => self.locks.remove(&n).map_or_else(|| err(ENOENT), |_| ok()),
            None => err(EINVAL),
        }
    }

    /// Programmes simulés qui agissent sur le système simulé : `memfs-crash N` (coupure, `crash(N)`).
    fn exec_mut(&mut self, argv: &[&str]) -> Option<(i64, Vec<u8>)> {
        match argv[0] {
            "memfs-crash" => {
                let keep = argv.get(1).and_then(|n| n.parse().ok()).unwrap_or(0);
                self.crash(keep);
                Some((0, Vec::new()))
            }
            _ => self.testbed_exec(argv),
        }
    }

    /// Directories (but `/`) with their mode (`None`: never set) and date, in path order: what a
    /// disk file system keeps (`diskfs`).
    pub fn disk_dirs(&self) -> Vec<(&str, Option<u32>, u64)> {
        self.dirs
            .iter()
            .filter(|d| d.as_str() != "/")
            .map(|d| (d.as_str(), self.modes.get(d).copied(), self.mtimes.get(d).copied().unwrap_or(0)))
            .collect()
    }

    /// Files with their content, mode and date, in path order (`diskfs`).
    pub fn disk_files(&self) -> Vec<(&str, &[u8], Option<u32>, u64)> {
        self.files
            .iter()
            .map(|(p, c)| {
                (
                    p.as_str(),
                    c.as_slice(),
                    self.modes.get(p).copied(),
                    self.mtimes.get(p).copied().unwrap_or(0),
                )
            })
            .collect()
    }

    /// Symbolic links and their targets, in path order (`diskfs`).
    pub fn disk_links(&self) -> Vec<(&str, &str)> {
        self.links.iter().map(|(l, t)| (l.as_str(), t.as_str())).collect()
    }

    fn restore_meta(&mut self, p: &str, mode: Option<u32>, mtime: u64) {
        if let Some(m) = mode {
            self.modes.insert(p.to_string(), m & 0o7777);
        }
        self.mtimes.insert(p.to_string(), mtime);
        self.clock = self.clock.max(mtime);
    }

    /// A directory read back from a disk (`diskfs`): false when the path is not normalized and
    /// absolute, exists already, or its parent is not a directory, or the date is out of range
    /// (above `i64::MAX`: the dates go on from it).
    pub fn restore_dir(&mut self, p: &str, mode: Option<u32>, mtime: u64) -> bool {
        if p == "/" || mtime > i64::MAX as u64 || self.resolve(p) != p || self.exists(p) || !self.parent_is_dir(p) {
            return false;
        }
        self.dirs.insert(p.to_string());
        self.restore_meta(p, mode, mtime);
        true
    }

    /// A file read back from a disk (`diskfs`), its content moved in; same refusals as
    /// `restore_dir`.
    pub fn restore_file(&mut self, p: &str, content: Vec<u8>, mode: Option<u32>, mtime: u64) -> bool {
        if p == "/" || mtime > i64::MAX as u64 || self.resolve(p) != p || self.exists(p) || !self.parent_is_dir(p) {
            return false;
        }
        self.files.insert(p.to_string(), content);
        self.restore_meta(p, mode, mtime);
        true
    }

    /// A symbolic link read back from a disk (`diskfs`); same refusals as `restore_dir`.
    pub fn restore_link(&mut self, link: &str, target: &str) -> bool {
        if link == "/" || self.resolve(link) != link || self.exists(link) || !self.parent_is_dir(link) {
            return false;
        }
        self.links.insert(link.to_string(), target.to_string());
        true
    }

    /// Heure murale rendue par `TIME` (secondes UTC, décalage local en secondes).
    /// Fichiers, répertoires, liens, droits et dates, en octets : persistance de la page web
    /// (OPFS, plan WASM) ; relus par `load_files`. Ni jobs, ni verrous, ni réseau.
    pub fn save_files(&self) -> Vec<u8> {
        fn put(out: &mut Vec<u8>, b: &[u8]) {
            out.extend_from_slice(&(b.len() as u32).to_le_bytes());
            out.extend_from_slice(b);
        }
        let mut out = b"MEMFS1\n".to_vec();
        for d in &self.dirs {
            out.push(b'd');
            put(&mut out, d.as_bytes());
            out.extend_from_slice(&self.modes.get(d).copied().unwrap_or(u32::MAX).to_le_bytes());
        }
        for (p, c) in &self.files {
            out.push(b'f');
            put(&mut out, p.as_bytes());
            put(&mut out, c);
            out.extend_from_slice(&self.modes.get(p).copied().unwrap_or(u32::MAX).to_le_bytes());
            out.extend_from_slice(&self.mtimes.get(p).copied().unwrap_or(0).to_le_bytes());
        }
        for (l, t) in &self.links {
            out.push(b'l');
            put(&mut out, l.as_bytes());
            put(&mut out, t.as_bytes());
        }
        out
    }

    /// Recharge ce qu'a écrit `save_files` (par les opérations ordinaires : `MKDIR`, `WRITE_FILE`,
    /// `SYMLINK`) ; faux si les octets ne sont pas un enregistrement valide (rien n'est alors
    /// garanti de ce qui a été rechargé avant l'erreur).
    pub fn load_files(&mut self, data: &[u8]) -> bool {
        struct R<'a>(&'a [u8]);
        impl R<'_> {
            fn take(&mut self, n: usize) -> Option<&[u8]> {
                (self.0.len() >= n).then(|| {
                    let (a, b) = self.0.split_at(n);
                    self.0 = b;
                    a
                })
            }
            fn u32(&mut self) -> Option<u32> {
                self.take(4).map(|b| u32::from_le_bytes(b.try_into().unwrap()))
            }
            fn u64(&mut self) -> Option<u64> {
                self.take(8).map(|b| u64::from_le_bytes(b.try_into().unwrap()))
            }
            fn bytes(&mut self) -> Option<Vec<u8>> {
                let n = self.u32()? as usize;
                self.take(n).map(<[u8]>::to_vec)
            }
            fn text(&mut self) -> Option<String> {
                String::from_utf8(self.bytes()?).ok()
            }
        }
        let Some(rest) = data.strip_prefix(b"MEMFS1\n") else { return false };
        let mut r = R(rest);
        while let Some(&k) = r.0.first() {
            r.0 = &r.0[1..];
            let ok = (|| -> Option<()> {
                match k {
                    b'd' => {
                        let p = r.text()?;
                        let mode = r.u32()?;
                        if !self.dirs.contains(&p) {
                            self.call(MKDIR, p.as_bytes(), b"");
                        }
                        if mode != u32::MAX {
                            self.modes.insert(p, mode);
                        }
                    }
                    b'f' => {
                        let p = r.text()?;
                        let c = r.bytes()?;
                        let mode = r.u32()?;
                        let t = r.u64()?;
                        if self.call(WRITE_FILE, p.as_bytes(), &c).0 < 0 {
                            return None;
                        }
                        if mode != u32::MAX {
                            self.modes.insert(p.clone(), mode);
                        }
                        self.mtimes.insert(p, t);
                    }
                    b'l' => {
                        let l = r.text()?;
                        let t = r.text()?;
                        self.call(SYMLINK, t.as_bytes(), l.as_bytes());
                    }
                    _ => return None,
                }
                Some(())
            })();
            if ok.is_none() {
                return false;
            }
        }
        true
    }

    pub fn set_time(&mut self, secs: i64, offset: i64) {
        self.time = (secs, offset);
    }

    pub fn with_env(mut self, k: &str, v: &str) -> Self {
        self.env.insert(k.into(), v.into());
        self
    }

    fn resolve(&self, p: &str) -> String {
        let joined = if p.starts_with('/') {
            p.to_string()
        } else {
            format!("{}/{p}", self.cwd)
        };
        let mut parts: Vec<&str> = Vec::new();
        for c in joined.split('/') {
            match c {
                "" | "." => {}
                ".." => {
                    parts.pop();
                }
                c => parts.push(c),
            }
        }
        format!("/{}", parts.join("/"))
    }

    /// Suit les liens symboliques (au plus 8 niveaux).
    fn follow(&self, mut p: String) -> String {
        for _ in 0..8 {
            match self.links.get(&p) {
                Some(t) => p = self.resolve_from(&p, t),
                None => break,
            }
        }
        p
    }

    fn resolve_from(&self, link: &str, target: &str) -> String {
        if target.starts_with('/') {
            self.resolve(target)
        } else {
            let dir = path_parent(link).map_or("/".to_string(), str::to_string);
            self.resolve(&format!("{dir}/{target}"))
        }
    }

    fn exists(&self, p: &str) -> bool {
        self.files.contains_key(p) || self.dirs.contains(p) || self.links.contains_key(p)
    }

    fn parent_is_dir(&self, p: &str) -> bool {
        let parent = path_parent(p).map_or("/".to_string(), str::to_string);
        self.dirs.contains(&parent)
    }

    fn touch(&mut self, p: &str) {
        self.clock += 1;
        self.mtimes.insert(p.to_string(), self.clock);
    }

    fn write(&mut self, p: &str, content: &[u8], append: bool) -> (i64, Vec<u8>) {
        if self.dirs.contains(p) {
            return err(EISDIR);
        }
        if !self.parent_is_dir(p) {
            return err(ENOENT);
        }
        let f = self.files.entry(p.to_string()).or_default();
        if !append {
            f.clear();
        }
        f.extend_from_slice(content);
        self.touch(p);
        ok()
    }

    fn children(&self, dir: &str) -> Vec<String> {
        let prefix = if dir == "/" { "/".to_string() } else { format!("{dir}/") };
        let mut v: Vec<String> = self
            .files
            .keys()
            .chain(self.dirs.iter())
            .chain(self.links.keys())
            .filter(|k| k.len() > prefix.len() && k.starts_with(&prefix) && !k[prefix.len()..].contains('/'))
            .map(|k| k[prefix.len()..].to_string())
            .collect();
        v.sort();
        v
    }

    fn rename(&mut self, from: &str, to: &str) -> (i64, Vec<u8>) {
        if let Some(t) = self.links.remove(from) {
            if !self.parent_is_dir(to) || self.exists(to) {
                self.links.insert(from.to_string(), t);
                return err(if self.exists(to) { EEXIST } else { ENOENT });
            }
            self.links.insert(to.to_string(), t);
            return ok();
        }
        let is_dir = self.dirs.contains(from);
        if !is_dir && !self.files.contains_key(from) {
            return err(ENOENT);
        }
        if !self.parent_is_dir(to) {
            return err(ENOENT);
        }
        if self.dirs.contains(to) && !is_dir {
            return err(EISDIR);
        }
        if is_dir {
            if self.files.contains_key(to) || self.links.contains_key(to) {
                return err(ENOTDIR);
            }
            if to.starts_with(&format!("{from}/")) {
                return err(EINVAL);
            }
            if self.dirs.contains(to) && !self.children(to).is_empty() {
                return err(ENOTEMPTY);
            }
            let moved_dirs: Vec<String> = self
                .dirs
                .iter()
                .filter(|d| *d == from || d.starts_with(&format!("{from}/")))
                .cloned()
                .collect();
            let moved_files: Vec<String> = self.files.keys().filter(|f| f.starts_with(&format!("{from}/"))).cloned().collect();
            for d in moved_dirs {
                self.dirs.remove(&d);
                self.dirs.insert(format!("{to}{}", &d[from.len()..]));
            }
            // les liens du répertoire le suivent (sinon ils resteraient sans parent)
            let moved_links: Vec<String> = self.links.keys().filter(|l| l.starts_with(&format!("{from}/"))).cloned().collect();
            for l in moved_links {
                let t = self.links.remove(&l).unwrap();
                self.links.insert(format!("{to}{}", &l[from.len()..]), t);
            }
            for f in moved_files {
                let c = self.files.remove(&f).unwrap();
                let dest = format!("{to}{}", &f[from.len()..]);
                if let Some(i) = self.ino.remove(&f) {
                    self.ino.insert(dest.clone(), i);
                }
                self.files.insert(dest, c);
            }
            // modes and times of the folder and everything under it follow it
            let prefix = format!("{from}/");
            let under = |k: &String| k.as_str() == from || k.starts_with(&prefix);
            for k in self.modes.keys().filter(|k| under(k)).cloned().collect::<Vec<_>>() {
                let v = self.modes.remove(&k).unwrap();
                self.modes.insert(format!("{to}{}", &k[from.len()..]), v);
            }
            for k in self.mtimes.keys().filter(|k| under(k)).cloned().collect::<Vec<_>>() {
                let v = self.mtimes.remove(&k).unwrap();
                self.mtimes.insert(format!("{to}{}", &k[from.len()..]), v);
            }
        } else {
            // un lien à la destination est remplacé, comme par rename(2)
            self.links.remove(to);
            let c = self.files.remove(from).unwrap();
            self.files.insert(to.to_string(), c);
            match self.ino.remove(from) {
                Some(i) => self.ino.insert(to.to_string(), i),
                None => self.ino.remove(to),
            };
            let m = self.mtimes.remove(from).unwrap_or(0);
            self.mtimes.insert(to.to_string(), m);
            if let Some(mode) = self.modes.remove(from) {
                self.modes.insert(to.to_string(), mode);
            }
        }
        ok()
    }
}

impl MemFs {
    fn mem_job_start(&mut self, argv: &[&str], merge: bool) -> (i64, Vec<u8>) {
        let mut job = MemIoJob {
            cat: false,
            clip: None,
            out: StreamBuf::default(),
            err: (!merge).then(StreamBuf::default),
            status: None,
        };
        match argv[0] {
            "cat" => job.cat = true,
            "sleep" => {}
            "follow" => job.out.data = format!("{}\n", argv[1..].join(" ")).into_bytes(),
            // presse-papiers simulé (Wayland) : wl-copy range son entrée, wl-paste la rend
            "wl-copy" => job.clip = Some(Vec::new()),
            "wl-paste" => match &self.clipboard {
                Some(c) => {
                    job.out.data = c.clone();
                    job.finish(0);
                }
                None => {
                    let msg = b"Nothing is copied\n".to_vec();
                    match &mut job.err {
                        Some(e) => e.data = msg,
                        None => job.out.data = msg,
                    }
                    job.finish(1);
                }
            },
            // ouvreurs natifs simulés : le chemin est noté, rien n'est lancé
            "xdg-open" | "open" => {
                self.opened.extend(argv[1..].iter().map(|a| a.to_string()));
                job.finish(0);
            }
            // sh -c CMD : comme RUN (seul `echo` est simulé)
            "sh" if argv.get(1) == Some(&"-c") => {
                let (status, out) = self.call(RUN, argv.get(2).unwrap_or(&"").as_bytes(), b"");
                job.out.data = out;
                job.finish(status);
            }
            "warn" => {
                let msg = format!("{}\n", argv[1..].join(" ")).into_bytes();
                match &mut job.err {
                    Some(e) => e.data = msg,
                    None => job.out.data = msg,
                }
                job.finish(3);
            }
            _ => {
                let (status, out) = self.exec_mut(argv).unwrap_or_else(|| self.exec(argv, b""));
                if status < 0 {
                    return (status, Vec::new());
                }
                job.out.data = out;
                job.finish(status);
            }
        }
        self.next_job += 1;
        self.io_jobs.insert(self.next_job, job);
        self.notifier.notify(JOBS_VECTOR);
        (self.next_job as i64, Vec::new())
    }

    fn mem_job_call(&mut self, op: u64, id: u64, b: &[u8]) -> (i64, Vec<u8>) {
        let Some(job) = self.io_jobs.get_mut(&id) else { return err(ENOENT) };
        let r = match op {
            JOB_WRITE => {
                if job.status.is_some() {
                    return err(EPIPE);
                }
                if job.cat {
                    job.out.data.extend_from_slice(b);
                }
                if let Some(c) = &mut job.clip {
                    c.extend_from_slice(b);
                }
                ok()
            }
            JOB_CLOSE => {
                if job.cat {
                    job.finish(0);
                }
                if let Some(c) = job.clip.take() {
                    self.clipboard = Some(c);
                    job.finish(0);
                }
                ok()
            }
            JOB_READ => {
                let (which, max) = read_args(b);
                let buf = if which == 2 { job.err.as_mut() } else { Some(&mut job.out) };
                return buf.map_or_else(
                    || data(Vec::new()),
                    |s| {
                        let rest = s.data.split_off(s.data.len().min(max));
                        data(core::mem::replace(&mut s.data, rest))
                    },
                );
            }
            JOB_STATE => return (job_state(job.status.is_none(), &job.out, job.err.as_ref()), Vec::new()),
            POLL | WAIT => return (job.status.unwrap_or(-EAGAIN), Vec::new()),
            KILL => {
                job.finish(143);
                ok()
            }
            FORGET => {
                if job.status.is_some() {
                    self.io_jobs.remove(&id);
                }
                return ok();
            }
            _ => return err(ENOSYS),
        };
        self.notifier.notify(JOBS_VECTOR);
        r
    }
}

impl MemFs {
    /// The certificate and key (DER) that `TLS_CERT` writes in the absolute directory `dir` for
    /// `hosts` (comma-separated): deterministic, valid from 1975 to 4096.
    pub fn certificate(dir: &str, hosts: &str) -> Result<(Vec<u8>, Vec<u8>), String> {
        let names: Vec<&str> = hosts.split(',').map(str::trim).filter(|h| !h.is_empty()).collect();
        let seed = crate::sha256::digest(format!("memfs-cert:{dir}:{hosts}").as_bytes());
        crate::tls::cert::self_signed(&names, &seed, crate::net::MEM_CERT_FROM, crate::net::MEM_CERT_TO)
    }
    /// Fingerprint (SHA-256, hex) of the certificate `TLS_CERT` writes in `dir` for `hosts`: what a
    /// TLS server of this `MemFs` presents with that certificate (tests pin it).
    pub fn certificate_fingerprint(dir: &str, hosts: &str) -> String {
        Self::certificate(dir, hosts)
            .map(|(c, _)| crate::tls::sha256_hex(&c))
            .unwrap_or_default()
    }
    /// SPKI pin (SHA-256 of the public key, hex) of that same certificate: what a client that
    /// remembers keys (`TlsKnownHosts`) keeps for that server (tests pin it).
    pub fn certificate_spki(dir: &str, hosts: &str) -> String {
        Self::certificate(dir, hosts)
            .ok()
            .and_then(|(c, _)| crate::tls::spki_pin(&c))
            .unwrap_or_default()
    }
}

impl Fs for MemFs {
    fn set_notifier(&mut self, n: Notifier) {
        self.net.set_notifier(n.clone());
        self.notifier = n;
    }

    fn call(&mut self, op: u64, a: &[u8], b: &[u8]) -> (i64, Vec<u8>) {
        let Some(pa) = text(a) else { return err(EINVAL) };
        self.net.now = self.time.0.max(0) as u64;
        if op == NET_LISTEN {
            // a TLS server's certificate and key are files of this MemFs (as on the host)
            let opts = core::str::from_utf8(b).unwrap_or("");
            let word = |k: &str| {
                opts.split_whitespace()
                    .find_map(|o| o.strip_prefix(k).and_then(|r| r.strip_prefix('=')))
            };
            let tls = opts.split_whitespace().any(|o| o == "tls");
            if let (true, Some(cert), Some(key)) = (tls, word("cert"), word("key")) {
                let (cert, key) = (self.resolve(cert), self.resolve(key));
                let (Some(c), Some(k)) = (self.files.get(&cert).cloned(), self.files.get(&key).cloned()) else {
                    let missing = if self.files.contains_key(&cert) { key } else { cert };
                    return (-EINVAL, format!("{missing}: No such file or directory").into_bytes());
                };
                return self.net.listen_with(pa, opts, Some((&c, &k)));
            }
        }
        if let Some(r) = net_call(&mut self.net, op, pa, b) {
            return r;
        }
        if op == FD {
            return crate::net::fd_call(&mut self.net, pa, b);
        }
        if op == STAT_ALL {
            return stat_all(self, pa);
        }
        if op == READDIR_STAT {
            return readdir_stat(self, pa);
        }
        if op == CRYPTO {
            let net = &mut self.net;
            return crate::net::crypto(pa, b, &mut |out| net.random(out));
        }
        if op == TLS_CERT {
            // a real self-signed certificate, deterministic: its key comes from the directory and
            // the names (the same request gives the same certificate, whatever the order of calls)
            let Some(hosts) = text(b) else { return err(EINVAL) };
            let dir = self.resolve(pa);
            let (cert, key) = match MemFs::certificate(&dir, hosts) {
                Ok(x) => x,
                Err(e) => return (-EINVAL, e.into_bytes()),
            };
            let _ = self.call(MKDIR, dir.as_bytes(), b"");
            self.write(
                &format!("{dir}/cert.pem"),
                crate::tls::cert::pem("CERTIFICATE", &cert).as_bytes(),
                false,
            );
            self.write(
                &format!("{dir}/key.pem"),
                crate::tls::cert::pem("PRIVATE KEY", &key).as_bytes(),
                false,
            );
            return data(crate::tls::sha256_hex(&cert).into_bytes());
        }
        if op == JOB_START {
            return match (split_argv(a), text(b)) {
                (Some(argv), Some(opts)) => self.mem_job_start(&argv, opts.split(' ').any(|o| o == "merge")),
                _ => err(EINVAL),
            };
        }
        if matches!(op, POLL | WAIT | KILL | FORGET | JOB_WRITE | JOB_CLOSE | JOB_READ | JOB_STATE)
            && let Some(id) = job_id(a).filter(|i| self.io_jobs.contains_key(i))
        {
            return self.mem_job_call(op, id, b);
        }
        if matches!(op, JOB_WRITE | JOB_CLOSE | JOB_READ | JOB_STATE) {
            return err(ENOENT);
        }
        if op == CWD {
            return data(self.cwd.clone().into_bytes());
        }
        if op == EXEC_DIR {
            self.exec_dir = (!pa.is_empty()).then(|| pa.to_string());
            return ok();
        }
        if op == EXEC_ENV {
            self.exec_env = parse_exec_env(a);
            return ok();
        }
        match op {
            GETENV => return self.env.get(pa).map_or_else(|| err(ENOENT), |v| data(v.clone().into_bytes())),
            SETENV => {
                return match text(b) {
                    Some(v) if valid_name(pa) => {
                        self.env.insert(pa.to_string(), v.to_string());
                        ok()
                    }
                    _ => err(EINVAL),
                };
            }
            UNSETENV if valid_name(pa) => {
                self.env.remove(pa);
                return ok();
            }
            ENVLIST => return data(env_list(&self.env)),
            EXEC => {
                return split_argv(a).map_or_else(|| err(EINVAL), |argv| self.exec_mut(&argv).unwrap_or_else(|| self.exec(&argv, b)));
            }
            EXEC_TTY => return split_argv(a).map_or_else(|| err(EINVAL), |argv| self.exec(&argv, b"")),
            SPAWN => {
                let Some(argv) = split_argv(a) else { return err(EINVAL) };
                let job = if argv[0] == "sleep" {
                    MemJob {
                        status: None,
                        out: Vec::new(),
                    }
                } else {
                    let (status, out) = self.exec(&argv, b);
                    if status < 0 {
                        return (status, Vec::new());
                    }
                    MemJob { status: Some(status), out }
                };
                self.next_job += 1;
                self.jobs.insert(self.next_job, job);
                return (self.next_job as i64, Vec::new());
            }
            FORGET => {
                let id = job_id(a).unwrap_or(0);
                if self.jobs.get(&id).is_some_and(|j| j.status.is_some()) {
                    self.jobs.remove(&id);
                }
                return ok();
            }
            POLL | WAIT | KILL => {
                let Some(job) = job_id(a).and_then(|i| self.jobs.get_mut(&i)) else {
                    return err(ENOENT);
                };
                match op {
                    WAIT if job_id(b).is_some() => job.status = job.status.or(Some(0)),
                    KILL => job.status = job.status.or(Some(143)),
                    _ => {}
                }
                if op == KILL {
                    return ok();
                }
                return (job.status.unwrap_or(-EAGAIN), job.out.clone());
            }
            _ => {}
        }
        if op == RUN {
            return match pa.strip_prefix("echo") {
                Some(rest) if rest.is_empty() || rest.starts_with(' ') => {
                    let mut out = rest.trim().as_bytes().to_vec();
                    out.push(b'\n');
                    (0, out)
                }
                _ => (127, b"sh: command not found\n".to_vec()),
            };
        }
        let mut p = self.resolve(pa);
        if matches!(
            op,
            CHDIR
                | STAT_KIND
                | STAT_SIZE
                | STAT_MTIME
                | STAT_MODE
                | STAT_OWNER
                | READ_FILE
                | READ_AT
                | READDIR
                | CHMOD
                | FSYNC
                | FLOCK
                | TRUNCATE
                | WRITE_FILE
                | WRITE_AT
                | APPEND_FILE
        ) {
            // écrire suit le lien, comme open(2) (et RealFs) : jamais un fichier à côté d'un lien
            // de même chemin
            p = self.follow(p);
        }
        if let Some(r) = self.testbed_call(op, &p, b) {
            return r;
        }
        match op {
            STAT_MODE => {
                if self.dirs.contains(&p) || self.files.contains_key(&p) {
                    let default = if self.dirs.contains(&p) { 0o755 } else { 0o644 };
                    let mode = self.modes.get(&p).copied().unwrap_or(default);
                    // a read-only place of the test bed shows no write permission
                    let mode = if self.bed.is_readonly(&p) { mode & !0o222 } else { mode };
                    (i64::from(mode), Vec::new())
                } else {
                    err(ENOENT)
                }
            }
            CHMOD => match text(b).and_then(|t| t.parse::<u32>().ok()) {
                Some(mode) if mode <= 0o7777 => {
                    if self.dirs.contains(&p) || self.files.contains_key(&p) {
                        self.modes.insert(p, mode);
                        ok()
                    } else {
                        err(ENOENT)
                    }
                }
                _ => err(EINVAL),
            },
            STAT_OWNER => {
                if self.dirs.contains(&p) || self.files.contains_key(&p) {
                    data(b"user staff".to_vec())
                } else {
                    err(ENOENT)
                }
            }
            TOUCH => {
                if self.dirs.contains(&p) {
                    self.touch(&p);
                    ok()
                } else {
                    let p = self.follow(p);
                    if self.files.contains_key(&p) {
                        self.touch(&p);
                        ok()
                    } else {
                        self.write(&p, b"", true)
                    }
                }
            }
            SYMLINK => match text(b) {
                Some(link) => {
                    let l = self.resolve(link);
                    if self.exists(&l) {
                        err(EEXIST)
                    } else if !self.parent_is_dir(&l) {
                        err(ENOENT)
                    } else {
                        self.links.insert(l, pa.to_string());
                        ok()
                    }
                }
                None => err(EINVAL),
            },
            READLINK => self.links.get(&p).map_or_else(
                || err(if self.exists(&p) { EINVAL } else { ENOENT }),
                |t| data(t.clone().into_bytes()),
            ),
            TIME => data(format!("{} 0 {}", self.time.0, self.time.1).into_bytes()),
            DISK => match self.bed.quota() {
                Some(q) => data(format!("{q} {}", q.saturating_sub(self.used_bytes())).into_bytes()),
                None => {
                    let used: usize = self.files.values().map(Vec::len).sum();
                    data(format!("1000000000 {}", 1_000_000_000usize.saturating_sub(used)).into_bytes())
                }
            },
            CHDIR => {
                if self.dirs.contains(&p) {
                    self.cwd = p;
                    ok()
                } else if self.files.contains_key(&p) {
                    err(ENOTDIR)
                } else {
                    err(ENOENT)
                }
            }
            STAT_KIND | LSTAT_KIND => {
                if op == LSTAT_KIND && self.links.contains_key(&p) {
                    (2, Vec::new())
                } else if self.dirs.contains(&p) {
                    (1, Vec::new())
                } else if self.files.contains_key(&p) {
                    (0, Vec::new())
                } else {
                    err(ENOENT)
                }
            }
            STAT_SIZE => match self.files.get(&p) {
                Some(f) => (f.len() as i64, Vec::new()),
                None if self.dirs.contains(&p) => (0, Vec::new()),
                None => err(ENOENT),
            },
            STAT_MTIME => {
                if self.dirs.contains(&p) || self.files.contains_key(&p) {
                    (self.mtimes.get(&p).copied().unwrap_or(0) as i64, Vec::new())
                } else {
                    err(ENOENT)
                }
            }
            READDIR => {
                if !self.dirs.contains(&p) {
                    return err(if self.files.contains_key(&p) { ENOTDIR } else { ENOENT });
                }
                let mut out = Vec::new();
                for n in self.children(&p) {
                    out.extend_from_slice(n.as_bytes());
                    out.push(0);
                }
                data(out)
            }
            MKDIR => {
                if self.exists(&p) {
                    err(EEXIST)
                } else if !self.parent_is_dir(&p) {
                    err(ENOENT)
                } else {
                    self.dirs.insert(p.clone());
                    self.touch(&p);
                    ok()
                }
            }
            UNLINK => {
                if self.dirs.contains(&p) {
                    err(EISDIR)
                } else if self.files.remove(&p).is_some() || self.links.remove(&p).is_some() {
                    self.ino.remove(&p);
                    self.testbed_forget(&p);
                    ok()
                } else {
                    err(ENOENT)
                }
            }
            RMDIR => {
                if !self.dirs.contains(&p) {
                    err(if self.files.contains_key(&p) { ENOTDIR } else { ENOENT })
                } else if !self.children(&p).is_empty() {
                    err(ENOTEMPTY)
                } else if p == "/" {
                    err(EINVAL)
                } else {
                    self.dirs.remove(&p);
                    ok()
                }
            }
            RENAME => match text(b) {
                Some(pb) => {
                    let to = self.resolve(pb);
                    let r = self.rename(&p, &to);
                    if r.0 >= 0 && p != to {
                        self.testbed_forget(&to);
                        self.testbed_rename(&p, &to);
                    }
                    r
                }
                None => err(EINVAL),
            },
            READ_FILE => match self.files.get(&p) {
                Some(f) => data(f.clone()),
                None => err(if self.dirs.contains(&p) { EISDIR } else { ENOENT }),
            },
            READ_AT => match (self.files.get(&p), parse_range(b)) {
                (Some(f), Some((pos, len))) => {
                    let start = (pos as usize).min(f.len());
                    let end = start.saturating_add(len as usize).min(f.len());
                    data(f[start..end].to_vec())
                }
                (None, _) => err(if self.dirs.contains(&p) { EISDIR } else { ENOENT }),
                _ => err(EINVAL),
            },
            WRITE_FILE => self.write(&p, b, false),
            APPEND_FILE => self.write(&p, b, true),
            WRITE_AT => match (parse_write_at(b), self.files.get_mut(&p)) {
                (None, _) => err(EINVAL),
                (Some((pos, bytes)), Some(f)) => {
                    let end = pos.saturating_add(bytes.len() as u64);
                    if end > WRITE_AT_LIMIT {
                        return err(EFBIG);
                    }
                    let (pos, end) = (pos as usize, end as usize);
                    if f.len() < end {
                        f.resize(end, 0);
                    }
                    f[pos..end].copy_from_slice(bytes);
                    self.touch(&p);
                    (bytes.len() as i64, Vec::new())
                }
                (Some(_), None) => err(if self.dirs.contains(&p) { EISDIR } else { ENOENT }),
            },
            FSYNC => self.fsync(&p),
            FLOCK => self.flock(&p, b),
            TRUNCATE => match (text(b).and_then(|t| t.trim().parse::<usize>().ok()), self.files.get_mut(&p)) {
                (None, _) => err(EINVAL),
                (Some(n), Some(f)) => {
                    f.resize(n, 0);
                    self.touch(&p);
                    ok()
                }
                (Some(_), None) => err(if self.dirs.contains(&p) { EISDIR } else { ENOENT }),
            },
            _ => err(ENOSYS),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ready_list_names_sockets_and_interrupt_lines() {
        let n = Notifier::default();
        n.notify_tags(&[sock_tag(12), irq_tag(3), irq_tag(15)]);
        assert_eq!(n.take_ready(), b"s12 i3 i15");
        assert_eq!(n.take_ready(), b"");
        n.tagged(irq_tag(3)).notify(JOBS_VECTOR);
        assert_eq!(n.take_ready(), b"i3");
    }

    #[test]
    fn interrupt_lines_raised_from_a_handler_join_the_ready_list_once() {
        let n = Notifier::default();
        n.raise_irq_lines(0);
        assert_eq!(n.take(), 0, "no line: nothing raised");
        n.raise_irq_lines((1 << 1) | (1 << 12));
        assert_eq!(n.take(), 1 << JOBS_VECTOR);
        // the host's own path may report the same line: once in the list
        n.notify_tags(&[irq_tag(12), sock_tag(4)]);
        assert_eq!(n.take_ready(), b"i12 s4 i1");
        assert_eq!(n.take_ready(), b"");
        n.raise_irq_lines(1 << 63);
        n.mark_any();
        assert_eq!(n.take_ready(), b"*", "everything woken: no list");
    }

    #[test]
    fn path_parent_without_std_matches_path() {
        for p in [
            "",
            "/",
            "//",
            "/a",
            "//a",
            "/a/",
            "/a/b",
            "/a/b/",
            "/a//b",
            "a",
            "a/",
            "a/b",
            "./a",
            "/a/./b",
            "/a/b/.",
            "a/.",
            "/home/u/notes.txt",
            ".",
            "..",
            "/..",
            "/a/..",
            "a/b/c/d",
        ] {
            assert_eq!(
                path_parent_str(p),
                std::path::Path::new(p).parent().and_then(|d| d.to_str()),
                "{p:?}"
            );
        }
    }

    #[test]
    fn memfs_files_are_saved_and_loaded() {
        let mut a = MemFs::default();
        a.call(MKDIR, b"/home", b"");
        a.call(MKDIR, b"/home/u", b"");
        a.call(WRITE_FILE, b"/home/u/notes.txt", "é\0x".as_bytes());
        a.call(WRITE_FILE, b"/home/u/vide", b"");
        a.call(CHMOD, b"/home/u/notes.txt", b"420");
        a.call(SYMLINK, b"/home/u/notes.txt", b"/home/u/lien");
        let saved = a.save_files();
        let mut b = MemFs::default();
        assert!(b.load_files(&saved));
        assert_eq!(b.save_files(), saved);
        assert_eq!(b.call(READ_FILE, b"/home/u/lien", b"").1, "é\0x".as_bytes());
        assert!(!MemFs::default().load_files(b"autre chose"));
        assert!(!MemFs::default().load_files(&saved[..saved.len() - 3]));
    }

    /// Champs (séparés par 0) d'un résultat de `STAT_ALL` / `READDIR_STAT`.
    fn fields(d: &[u8]) -> Vec<String> {
        let mut v: Vec<String> = d.split(|&c| c == 0).map(|f| String::from_utf8_lossy(f).into_owned()).collect();
        v.pop();
        v
    }

    /// `READDIR_STAT` = `READDIR` puis `STAT_ALL` de chaque entrée ; `STAT_ALL` = les ops
    /// d'attributs une à une ; pour `MemFs` et `RealFs` (fichier, répertoire, lien, lien cassé)
    #[cfg(feature = "native")]
    #[test]
    fn stat_all_and_readdir_stat_match_the_single_ops() {
        let dir = std::env::temp_dir().join(format!("vm-statall-{}", crate::sys::process_id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(dir.join("sub")).unwrap();
        std::fs::write(dir.join("f.txt"), b"abc").unwrap();
        let d = dir.to_string_lossy().into_owned();
        let mut mem = MemFs::new();
        mem.call(MKDIR, b"/t", b"");
        mem.call(MKDIR, b"/t/sub", b"");
        mem.call(WRITE_FILE, b"/t/f.txt", b"abc");
        let mut real = RealFs::default();
        let cases: Vec<(&mut dyn Fs, String)> = vec![(&mut mem, "/t".to_string()), (&mut real, d.clone())];
        for (fs, root) in cases {
            fs.call(SYMLINK, format!("{root}/f.txt").as_bytes(), format!("{root}/ln").as_bytes());
            fs.call(SYMLINK, format!("{root}/absent").as_bytes(), format!("{root}/cassé").as_bytes());
            let (r, all) = fs.call(READDIR_STAT, root.as_bytes(), b"");
            assert!(r >= 0);
            let all = fields(&all);
            let names: Vec<&str> = all.chunks(9).map(|c| c[0].as_str()).collect();
            assert_eq!(names, ["cassé", "f.txt", "ln", "sub"], "{root}");
            for c in all.chunks(9) {
                let p = format!("{root}/{}", c[0]);
                let (r, one) = fs.call(STAT_ALL, p.as_bytes(), b"");
                assert!(r >= 0);
                assert_eq!(fields(&one), c[1..].to_vec(), "{p}");
                let pb = p.as_bytes();
                assert_eq!(c[1], fs.call(LSTAT_KIND, pb, b"").0.to_string(), "{p}");
                let kind = fs.call(STAT_KIND, pb, b"").0;
                assert_eq!(c[2], if kind < 0 { "0" } else { "1" }, "{p}");
                if kind >= 0 {
                    assert_eq!(c[3], i64::from(kind == 1).to_string());
                    assert_eq!(c[5], fs.call(STAT_MTIME, pb, b"").0.to_string());
                    assert_eq!(c[6], fs.call(STAT_MODE, pb, b"").0.to_string());
                    assert_eq!(c[7].as_bytes(), fs.call(STAT_OWNER, pb, b"").1);
                }
            }
            let f: Vec<&[String]> = all.chunks(9).collect();
            assert_eq!(&f[1][1..5], ["0", "1", "0", "3"]);
            assert_eq!(f[2][1], "2");
            assert!(f[2][8].ends_with("f.txt"));
            assert_eq!(&f[0][1..3], ["2", "0"]);
            assert_eq!(f[3][3], "1");
            assert!(fs.call(STAT_ALL, format!("{root}/rien").as_bytes(), b"").0 < 0);
        }
        let _ = std::fs::remove_dir_all(&dir);
    }

    fn s(r: (i64, Vec<u8>)) -> (i64, String) {
        (r.0, String::from_utf8_lossy(&r.1).into_owned())
    }

    #[test]
    fn memfs_files_and_dirs() {
        let mut f = MemFs::new();
        assert_eq!(f.call(MKDIR, b"a", b"").0, 0);
        assert_eq!(f.call(MKDIR, b"a", b"").0, -EEXIST);
        assert_eq!(f.call(MKDIR, b"x/y", b"").0, -ENOENT);
        assert_eq!(f.call(WRITE_FILE, b"a/f", b"hello").0, 0);
        assert_eq!(f.call(APPEND_FILE, b"a/f", b" you").0, 0);
        assert_eq!(s(f.call(READ_FILE, b"/a/f", b"")), (9, "hello you".into()));
        assert_eq!(s(f.call(READ_AT, b"/a/f", b"6 100")), (3, "you".into()));
        assert_eq!(s(f.call(READ_AT, b"/a/f", b"20 5")), (0, String::new()));
        assert_eq!(f.call(READ_AT, b"/a", b"0 1").0, -EISDIR);
        // WRITE_AT: in place, past the end (zeros in the gap), bounds, errors
        assert_eq!(f.call(WRITE_AT, b"a/f", b"0 J").0, 1);
        assert_eq!(f.call(WRITE_AT, b"a/f", b"11 !").0, 1);
        assert_eq!(s(f.call(READ_FILE, b"/a/f", b"")), (12, "Jello you\0\0!".into()));
        assert_eq!(f.call(WRITE_AT, b"a/f", b"3 ").0, 0);
        assert_eq!(f.call(WRITE_AT, b"a/f", b"4294967295 xy").0, -EFBIG);
        assert_eq!(f.call(WRITE_AT, b"a/f", b"18446744073709551615 x").0, -EFBIG);
        assert_eq!(f.call(WRITE_AT, b"a/f", b"x y").0, -EINVAL);
        assert_eq!(f.call(WRITE_AT, b"a/f", b"12").0, -EINVAL);
        assert_eq!(f.call(WRITE_AT, b"a", b"0 x").0, -EISDIR);
        assert_eq!(f.call(WRITE_AT, b"a/absent", b"0 x").0, -ENOENT);
        assert_eq!(f.call(WRITE_FILE, b"a/f", b"hello you").0, 0);
        assert_eq!(f.call(STAT_SIZE, b"a/f", b"").0, 9);
        assert_eq!(f.call(STAT_KIND, b"a", b"").0, 1);
        assert_eq!(f.call(STAT_KIND, b"a/f", b"").0, 0);
        assert_eq!(f.call(LSTAT_KIND, b"a", b"").0, 1);
        assert_eq!(f.call(STAT_KIND, b"zz", b"").0, -ENOENT);
        assert!(f.call(STAT_MTIME, b"a/f", b"").0 > 1000);
        assert_eq!(f.call(WRITE_FILE, b"a", b"x").0, -EISDIR);
        assert_eq!(f.call(READ_FILE, b"a", b"").0, -EISDIR);
        assert_eq!(f.call(RMDIR, b"a", b"").0, -ENOTEMPTY);
        assert_eq!(f.call(UNLINK, b"a", b"").0, -EISDIR);
        assert_eq!(f.call(UNLINK, b"a/f", b"").0, 0);
        assert_eq!(f.call(RMDIR, b"a", b"").0, 0);
        assert_eq!(f.call(RMDIR, b"a", b"").0, -ENOENT);
    }

    /// Attend (au plus 5 s) que `cond` soit vraie sur l'état du job.
    #[cfg(feature = "native")]
    fn wait_state(r: &mut RealFs, id: &[u8], cond: impl Fn(i64) -> bool) -> i64 {
        for _ in 0..1000 {
            let st = r.call(JOB_STATE, id, b"").0;
            if cond(st) {
                return st;
            }
            crate::sys::sleep(Duration::from_millis(5));
        }
        panic!("état jamais atteint");
    }

    #[cfg(feature = "native")]
    #[test]
    fn real_io_jobs_talk_to_a_program_without_blocking() {
        let mut r = RealFs::default();
        let n = Notifier::default();
        r.set_notifier(n.clone());
        // dialogue avec cat : écrire, lire au fil de l'eau, fermer l'entrée
        let (id, _) = r.call(JOB_START, b"cat\0", b"");
        assert!(id > 0);
        // Garde le tube ouvert jusqu'à l'assertion EINVAL, sinon cat peut déjà être fini (EPIPE).
        let stdin = r.io_jobs[&(id as u64)].stdin.as_ref().unwrap().clone();
        let id = id.to_string().into_bytes();
        assert!(r.busy());
        r.call(JOB_WRITE, &id, b"bonjour\n");
        wait_state(&mut r, &id, |s| s & JOB_OUT_DATA != 0);
        assert_eq!(r.call(JOB_READ, &id, b"1").1, b"bonjour\n");
        assert_eq!(r.call(JOB_READ, &id, b"1").1, b"");
        assert_ne!(n.take() & (1 << JOBS_VECTOR), 0, "événement signalé");
        r.call(JOB_WRITE, &id, b"encore");
        r.call(JOB_CLOSE, &id, b"");
        assert_eq!(r.call(JOB_WRITE, &id, b"trop tard").0, -EINVAL);
        drop(stdin);
        let st = wait_state(&mut r, &id, |s| s & JOB_RUNNING == 0 && s & JOB_OUT_DATA != 0);
        assert_eq!(r.call(JOB_WRITE, &id, b"fini").0, -EPIPE);
        assert_eq!(st & JOB_OUT_EOF, 0);
        assert_eq!(r.call(JOB_READ, &id, b"1").1, b"encore");
        wait_state(&mut r, &id, |s| s == JOB_OUT_EOF | JOB_ERR_EOF);
        assert_eq!(r.call(POLL, &id, b"").0, 0);
        assert!(!r.busy());
        r.call(FORGET, &id, b"");
        assert_eq!(r.call(JOB_STATE, &id, b"").0, -ENOENT);

        // stdout et stderr séparés, sortie en deux temps
        let (id, _) = r.call(JOB_START, b"sh\0-c\0echo a; echo e >&2; sleep 0.1; echo b; exit 4\0", b"");
        let id = id.to_string().into_bytes();
        wait_state(&mut r, &id, |s| s & JOB_OUT_DATA != 0 && s & JOB_ERR_DATA != 0);
        assert_eq!(r.call(JOB_READ, &id, b"1").1, b"a\n");
        assert_eq!(r.call(JOB_READ, &id, b"2").1, b"e\n");
        wait_state(&mut r, &id, |s| {
            s & JOB_RUNNING == 0 && s & JOB_OUT_EOF != 0 || s & JOB_OUT_DATA != 0
        });
        wait_state(&mut r, &id, |s| s & JOB_RUNNING == 0);
        assert_eq!(r.call(JOB_READ, &id, b"1").1, b"b\n");
        assert_eq!(r.call(POLL, &id, b"").0, 4);

        // quiet : un descendant détaché (comme wl-copy) ne garde pas de tube, la fin se voit
        let (id, _) = r.call(JOB_START, b"sh\0-c\0cat >/dev/null; sleep 3 & echo x\0", b"quiet");
        let id = id.to_string().into_bytes();
        r.call(JOB_WRITE, &id, b"donnees");
        r.call(JOB_CLOSE, &id, b"");
        wait_state(&mut r, &id, |s| s & JOB_RUNNING == 0);
        assert_eq!(r.call(JOB_STATE, &id, b"").0, JOB_OUT_EOF | JOB_ERR_EOF);
        assert_eq!(r.call(POLL, &id, b"").0, 0);

        // fusion, arrêt d'un programme long
        let (id, _) = r.call(JOB_START, b"sh\0-c\0echo x >&2; sleep 30\0", b"merge");
        let id = id.to_string().into_bytes();
        wait_state(&mut r, &id, |s| s & JOB_OUT_DATA != 0);
        assert_eq!(r.call(JOB_READ, &id, b"1").1, b"x\n");
        r.call(KILL, &id, b"");
        wait_state(&mut r, &id, |s| s & JOB_RUNNING == 0);
        assert_eq!(r.call(POLL, &id, b"").0, 143);
        // programme introuvable
        assert_eq!(r.call(JOB_START, b"pas-un-programme-xyz\0", b"").0, -ENOENT);
    }

    #[cfg(feature = "native")]
    #[test]
    fn real_io_jobs_apply_backpressure_and_bounded_reads() {
        let mut r = RealFs::default();
        // un programme bavard (yes) : le lecteur s'arrête vers 1 Mo non lu, le programme attend
        let (id, _) = r.call(JOB_START, b"yes\0", b"");
        let id = id.to_string().into_bytes();
        wait_state(&mut r, &id, |s| s & JOB_OUT_DATA != 0);
        crate::sys::sleep(Duration::from_millis(200));
        let pending = r.io_jobs.values().next().unwrap().out.buf.lock().unwrap().data.len();
        assert!(pending < STREAM_LIMIT + 8192, "{pending}");
        // lecture bornée
        assert_eq!(r.call(JOB_READ, &id, b"1 10").1.len(), 10);
        // arrêt : le lecteur bloqué est libéré, le flux se termine
        r.call(KILL, &id, b"");
        wait_state(&mut r, &id, |s| s & JOB_RUNNING == 0 && s & JOB_OUT_EOF != 0);
        assert_eq!(r.call(POLL, &id, b"").0, 143);
        // écrire à un programme fini : EPIPE
        let (id, _) = r.call(JOB_START, b"true\0", b"");
        let id = id.to_string().into_bytes();
        wait_state(&mut r, &id, |s| s & JOB_RUNNING == 0);
        assert_eq!(r.call(JOB_WRITE, &id, b"x").0, -EPIPE);
    }

    #[test]
    fn mem_io_jobs_are_driven_by_events() {
        let mut m = MemFs::new();
        let n = Notifier::default();
        m.set_notifier(n.clone());
        let (id, _) = m.call(JOB_START, b"cat\0", b"");
        let id = id.to_string().into_bytes();
        assert_eq!(m.call(JOB_STATE, &id, b"").0, JOB_RUNNING);
        m.call(JOB_WRITE, &id, b"abc");
        assert_eq!(m.call(JOB_STATE, &id, b"").0, JOB_RUNNING | JOB_OUT_DATA);
        assert_eq!(m.call(JOB_READ, &id, b"1").1, b"abc");
        m.call(JOB_CLOSE, &id, b"");
        assert_eq!(m.call(JOB_STATE, &id, b"").0, JOB_OUT_EOF | JOB_ERR_EOF);
        assert_eq!(m.call(POLL, &id, b"").0, 0);
        assert_ne!(n.take(), 0);
        assert!(!m.busy(), "MemFs n'a jamais d'événement asynchrone");
        let (id, _) = m.call(JOB_START, b"warn\0attention\0", b"");
        let id = id.to_string().into_bytes();
        assert_eq!(m.call(JOB_READ, &id, b"2").1, b"attention\n");
        assert_eq!(m.call(POLL, &id, b"").0, 3);
        let (id, _) = m.call(JOB_START, b"warn\0x\0", b"merge");
        assert_eq!(m.call(JOB_READ, id.to_string().as_bytes(), b"1").1, b"x\n");
        let (id, _) = m.call(JOB_START, b"sleep\x005\0", b"");
        let id = id.to_string().into_bytes();
        assert_eq!(m.call(POLL, &id, b"").0, -EAGAIN);
        m.call(KILL, &id, b"");
        assert_eq!(m.call(POLL, &id, b"").0, 143);
        let (id, _) = m.call(JOB_START, b"echo\0hi\0", b"");
        assert_eq!(m.call(JOB_READ, id.to_string().as_bytes(), b"1").1, b"hi\n");
    }

    #[cfg(feature = "native")]
    #[test]
    fn exec_env_sets_and_removes_variables_of_launched_programs() {
        let mut r = RealFs::default();
        r.call(EXEC_ENV, b"VM_TEST_A=un\0HOME\0", b"");
        let (st, out) = r.call(EXEC, b"sh\0-c\0echo \"$VM_TEST_A:${HOME-absent}\"\0", b"");
        assert_eq!(st, 0);
        assert_eq!(out, b"un:absent\n");
        r.call(EXEC_ENV, b"", b"");
        let (_, out) = r.call(EXEC, b"sh\0-c\0echo \"${VM_TEST_A-rien}\"\0", b"");
        assert_eq!(out, b"rien\n");
        // le processus lui-même n'est pas modifié
        assert!(std::env::var("VM_TEST_A").is_err());
        let mut m = MemFs::new().with_env("HOME", "/h");
        m.call(EXEC_ENV, b"X=1\0HOME\0", b"");
        assert_eq!(m.call(EXEC, b"printenv\0X\0", b""), (0, b"1\n".to_vec()));
        assert_eq!(m.call(EXEC, b"printenv\0HOME\0", b"").0, 1);
    }

    #[cfg(feature = "native")]
    #[test]
    fn exec_dir_sets_the_working_directory_of_launched_programs() {
        let mut m = MemFs::new();
        assert_eq!(m.call(EXEC, b"pwd\0", b""), (0, b"/\n".to_vec()));
        assert_eq!(m.call(EXEC_DIR, b"/projets", b""), (0, Vec::new()));
        assert_eq!(m.call(EXEC, b"pwd\0", b""), (0, b"/projets\n".to_vec()));
        m.call(EXEC_DIR, b"", b"");
        assert_eq!(m.call(EXEC, b"pwd\0", b""), (0, b"/\n".to_vec()));
        // vrai programme : lancé dans le répertoire demandé, sans changer celui du processus
        let mut r = RealFs::default();
        let dir = std::env::temp_dir().canonicalize().unwrap();
        let before = std::env::current_dir().unwrap();
        r.call(EXEC_DIR, dir.to_str().unwrap().as_bytes(), b"");
        let (st, out) = r.call(EXEC, b"pwd\0", b"");
        assert_eq!(st, 0);
        assert_eq!(String::from_utf8(out).unwrap().trim(), dir.to_str().unwrap());
        assert_eq!(std::env::current_dir().unwrap(), before);
    }

    #[test]
    fn memfs_cwd_and_paths() {
        let mut f = MemFs::new();
        f.call(MKDIR, b"a", b"");
        f.call(MKDIR, b"a/b", b"");
        assert_eq!(f.call(CHDIR, b"a/b", b"").0, 0);
        assert_eq!(s(f.call(CWD, b"", b"")).1, "/a/b");
        f.call(WRITE_FILE, b"../x", b"1");
        assert_eq!(f.call(STAT_KIND, b"/a/x", b"").0, 0);
        assert_eq!(f.call(CHDIR, b"/a/x", b"").0, -ENOTDIR);
        assert_eq!(f.call(CHDIR, b"nope", b"").0, -ENOENT);
        assert_eq!(f.call(CHDIR, b"../..", b"").0, 0);
        assert_eq!(s(f.call(CWD, b"", b"")).1, "/");
        assert_eq!(s(f.call(READDIR, b"a", b"")).1, "b\0x\0");
    }

    #[test]
    fn memfs_rename_moves_trees() {
        let mut f = MemFs::new();
        f.call(MKDIR, b"d", b"");
        f.call(MKDIR, b"d/s", b"");
        f.call(WRITE_FILE, b"d/s/f", b"z");
        assert_eq!(f.call(RENAME, b"d", b"e").0, 0);
        assert_eq!(s(f.call(READ_FILE, b"e/s/f", b"")).1, "z");
        assert_eq!(f.call(STAT_KIND, b"d", b"").0, -ENOENT);
        assert_eq!(f.call(RENAME, b"e", b"e/s/q").0, -EINVAL);
        f.call(WRITE_FILE, b"g", b"1");
        assert_eq!(f.call(RENAME, b"g", b"e/h").0, 0);
        assert_eq!(f.call(RENAME, b"g", b"e/h").0, -ENOENT);
        assert_eq!(f.call(RENAME, b"e/h", b"missing/h").0, -ENOENT);
    }

    #[test]
    fn memfs_env_and_run() {
        let mut f = MemFs::new().with_env("HOME", "/h");
        assert_eq!(s(f.call(GETENV, b"HOME", b"")).1, "/h");
        assert_eq!(f.call(GETENV, b"NOPE", b"").0, -ENOENT);
        assert_eq!(s(f.call(RUN, b"echo hi  there", b"")), (0, "hi  there\n".into()));
        assert_eq!(f.call(RUN, b"ls", b"").0, 127);
        assert_eq!(f.call(99, b"", b"").0, -ENOSYS);
    }

    #[test]
    fn env_set_unset_list_and_exec() {
        let mut f = MemFs::new().with_env("A", "1");
        assert_eq!(f.call(SETENV, b"B", b"2").0, 0);
        assert_eq!(f.call(SETENV, b"", b"2").0, -EINVAL);
        assert_eq!(f.call(SETENV, b"X=Y", b"2").0, -EINVAL);
        assert_eq!(s(f.call(ENVLIST, b"", b"")).1, "A=1\0B=2\0");
        assert_eq!(f.call(UNSETENV, b"A", b"").0, 0);
        assert_eq!(f.call(GETENV, b"A", b"").0, -ENOENT);
        assert_eq!(s(f.call(EXEC, b"printenv\0B\0", b"")).1, "2\n");
        assert_eq!(s(f.call(EXEC, b"echo\0a b\0c\0", b"")).1, "a b c\n");
        assert_eq!(s(f.call(EXEC, b"cat\0", b"in")), (0, "in".into()));
        assert_eq!(f.call(EXEC, b"false\0", b"").0, 1);
        assert_eq!(f.call(EXEC, b"nope\0", b"").0, -ENOENT);
        assert_eq!(f.call(EXEC, b"echo", b"").0, -EINVAL);
        assert_eq!(f.call(EXEC, b"\0", b"").0, -EINVAL);
        assert_eq!(s(f.call(EXEC_TTY, b"echo\0hi\0", b"")), (0, "hi\n".into()));
        assert_eq!(f.call(EXEC_TTY, b"nope\0", b"").0, -ENOENT);
        // jobs : programme instantané, `sleep` qui attend, kill, jobs inconnus
        assert_eq!(f.call(SPAWN, b"echo\0hi\0", b"").0, 1);
        assert_eq!(s(f.call(POLL, b"1", b"")), (0, "hi\n".into()));
        assert_eq!(f.call(SPAWN, b"sleep\x001\0", b"").0, 2);
        assert_eq!(f.call(POLL, b"2", b"").0, -EAGAIN);
        assert_eq!(f.call(WAIT, b"2", b"10").0, 0);
        assert_eq!(f.call(SPAWN, b"sleep\x001\0", b"").0, 3);
        assert_eq!(f.call(KILL, b"3", b"").0, 0);
        assert_eq!(f.call(POLL, b"3", b"").0, 143);
        assert_eq!(f.call(POLL, b"99", b"").0, -ENOENT);
        assert_eq!(f.call(SPAWN, b"nope\0", b"").0, -ENOENT);
        assert_eq!(f.call(FORGET, b"3", b"").0, 0);
        assert_eq!(f.call(POLL, b"3", b"").0, -ENOENT);
        assert_eq!(f.call(FORGET, b"2", b"").0, 0);
    }

    /// Attend (au plus 5 s) que l'état de la socket contienne `bits`.
    fn wait_net(f: &mut dyn Fs, id: i64, bits: i64) -> i64 {
        let idb = id.to_string();
        for _ in 0..500 {
            let st = f.call(NET_STATE, idb.as_bytes(), b"").0;
            if st >= 0 && st & bits == bits {
                return st;
            }
            crate::sys::sleep(core::time::Duration::from_millis(10));
        }
        f.call(NET_STATE, idb.as_bytes(), b"").0
    }

    /// Lit jusqu'à `n` octets (au plus 5 s).
    fn read_n(f: &mut dyn Fs, id: i64, n: usize) -> String {
        let mut got = Vec::new();
        for _ in 0..500 {
            got.extend(f.call(NET_READ, id.to_string().as_bytes(), b"").1);
            if got.len() >= n {
                break;
            }
            crate::sys::sleep(core::time::Duration::from_millis(10));
        }
        String::from_utf8_lossy(&got).into_owned()
    }

    fn echo_round_trip(f: &mut dyn Fs, listen_opts: &[u8], connect_opts: &[u8]) -> (i64, i64) {
        echo_round_trip_at(f, b"127.0.0.1:0", listen_opts, connect_opts)
    }

    fn echo_round_trip_at(f: &mut dyn Fs, addr: &[u8], listen_opts: &[u8], connect_opts: &[u8]) -> (i64, i64) {
        use crate::net::*;
        let srv = f.call(NET_LISTEN, addr, listen_opts).0;
        assert!(srv > 0);
        let local = String::from_utf8(f.call(NET_INFO, srv.to_string().as_bytes(), b"local").1).unwrap();
        let c = f.call(NET_CONNECT, local.as_bytes(), connect_opts).0;
        assert!(c > 0);
        assert_eq!(wait_net(f, srv, PENDING) & PENDING, PENDING);
        let s = f.call(NET_ACCEPT, srv.to_string().as_bytes(), b"").0;
        assert!(s > 0);
        assert_eq!(wait_net(f, c, CONNECTED) & CONNECTED, CONNECTED);
        assert_eq!(f.call(NET_WRITE, c.to_string().as_bytes(), b"bonjour").0, 7);
        assert_eq!(read_n(f, s, 7), "bonjour");
        f.call(NET_WRITE, s.to_string().as_bytes(), b"retour");
        assert_eq!(read_n(f, c, 6), "retour");
        // fermeture du client : le serveur voit la fin
        assert_eq!(f.call(NET_CLOSE, c.to_string().as_bytes(), b"").0, 0);
        assert_eq!(wait_net(f, s, EOF) & EOF, EOF);
        assert_eq!(f.call(NET_WRITE, c.to_string().as_bytes(), b"x").0, -ENOENT);
        f.call(NET_CLOSE, srv.to_string().as_bytes(), b"");
        (srv, s)
    }

    #[cfg(feature = "native")]
    #[test]
    fn realfs_sockets_plain_and_tls() {
        use crate::net::*;
        let mut f = RealFs::default();
        echo_round_trip(&mut f, b"", b"");
        // TLS : certificat auto-signé, épingle juste puis fausse
        let dir = std::env::temp_dir().join(format!("vmnet-{}", crate::sys::process_id()));
        let d = dir.to_string_lossy().into_owned();
        let (st, fp) = s(f.call(TLS_CERT, d.as_bytes(), b"localhost,127.0.0.1"));
        assert_eq!((st, fp.len()), (64, 64));
        let opts = format!("tls cert={d}/cert.pem key={d}/key.pem");
        echo_round_trip(&mut f, opts.as_bytes(), format!("tls pin={fp}").as_bytes());
        let srv = f.call(NET_LISTEN, b"127.0.0.1:0", opts.as_bytes()).0;
        assert_eq!(s(f.call(NET_INFO, srv.to_string().as_bytes(), b"fingerprint")).1, fp);
        let local = String::from_utf8(f.call(NET_INFO, srv.to_string().as_bytes(), b"local").1).unwrap();
        // sans épingle : connecté, l'empreinte vue est rendue
        let c = f.call(NET_CONNECT, local.as_bytes(), b"tls").0;
        assert_eq!(wait_net(&mut f, c, CONNECTED) & CONNECTED, CONNECTED);
        assert_eq!(s(f.call(NET_INFO, c.to_string().as_bytes(), b"fingerprint")).1, fp);
        // épingle fausse : refusé
        let bad = "0".repeat(64);
        let c = f.call(NET_CONNECT, local.as_bytes(), format!("tls pin={bad}").as_bytes()).0;
        assert_eq!(wait_net(&mut f, c, ERROR) & ERROR, ERROR);
        assert!(
            s(f.call(NET_INFO, c.to_string().as_bytes(), b"error"))
                .1
                .contains("fingerprint mismatch")
        );
        // connexion refusée (port fermé), mauvaise adresse, clé absente
        let c = f.call(NET_CONNECT, b"127.0.0.1:1", b"").0;
        assert_eq!(wait_net(&mut f, c, ERROR) & ERROR, ERROR);
        assert_eq!(f.call(NET_CONNECT, b"pas-de-port", b"").0, -EINVAL);
        assert_eq!(f.call(NET_LISTEN, b"127.0.0.1:0", b"tls").0, -EINVAL);
        assert_eq!(f.call(NET_LISTEN, b"127.0.0.1:0", b"tls cert=/absent key=/absent").0, -EINVAL);
        assert!(f.busy());
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// Sockets Unix (`unix:CHEMIN`) : même dialogue que TCP ; le fichier disparaît à la fermeture du
    /// serveur ; chemin occupé, sans serveur, vide.
    #[cfg(feature = "native")]
    #[test]
    fn realfs_unix_sockets() {
        use crate::net::*;
        let mut f = RealFs::default();
        let dir = std::env::temp_dir().join(format!("vmunix-{}", crate::sys::process_id()));
        let _ = std::fs::create_dir_all(&dir);
        let path = dir.join("s.sock");
        let addr = format!("unix:{}", path.display());
        echo_round_trip_at(&mut f, addr.as_bytes(), b"", b"");
        // le serveur fermé a retiré son fichier (le fil le fait en sortant)
        for _ in 0..200 {
            if !path.exists() {
                break;
            }
            crate::sys::sleep(core::time::Duration::from_millis(10));
        }
        assert!(!path.exists());
        let srv = f.call(NET_LISTEN, addr.as_bytes(), b"").0;
        assert!(srv > 0);
        assert_eq!(
            s(f.call(NET_INFO, srv.to_string().as_bytes(), b"local")).1,
            format!("unix:{}", path.display())
        );
        assert!(f.call(NET_LISTEN, addr.as_bytes(), b"").0 < 0);
        f.call(NET_CLOSE, srv.to_string().as_bytes(), b"");
        let missing = format!("unix:{}", dir.join("absent.sock").display());
        let c = f.call(NET_CONNECT, missing.as_bytes(), b"").0;
        assert_eq!(wait_net(&mut f, c, ERROR) & ERROR, ERROR);
        assert_eq!(f.call(NET_LISTEN, b"unix:", b"").0, -EINVAL);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[cfg(feature = "native")]
    #[test]
    fn memfs_unix_sockets() {
        use crate::net::*;
        let mut m = MemFs::default();
        echo_round_trip_at(&mut m, b"unix:/run/a.sock", b"", b"");
        let srv = m.call(NET_LISTEN, b"unix:/run/b.sock", b"").0;
        assert!(srv > 0);
        assert_eq!(m.call(NET_LISTEN, b"unix:/run/b.sock", b"").0, -98);
        // un chemin n'est pas un port : une écoute TCP n'occupe pas un chemin et inversement
        assert!(m.call(NET_LISTEN, b"0.0.0.0:7001", b"").0 > 0);
        let c = m.call(NET_CONNECT, b"unix:/run/absent.sock", b"").0;
        assert_eq!(wait_net(&mut m, c, ERROR) & ERROR, ERROR);
    }

    /// Op `FD` (epic #616): a connected pair of Unix sockets (client, server side).
    fn unix_pair(f: &mut dyn Fs, addr: &str) -> (i64, i64, i64) {
        use crate::net::*;
        let srv = f.call(NET_LISTEN, addr.as_bytes(), b"").0;
        assert!(srv > 0, "listen {addr}: {srv}");
        let c = f.call(NET_CONNECT, addr.as_bytes(), b"").0;
        assert_eq!(wait_net(f, srv, PENDING) & PENDING, PENDING);
        let s = f.call(NET_ACCEPT, srv.to_string().as_bytes(), b"").0;
        assert!(s > 0);
        assert_eq!(wait_net(f, c, CONNECTED) & CONNECTED, CONNECTED);
        (srv, c, s)
    }

    fn fd(f: &mut dyn Fs, cmd: &str, b: &[u8]) -> (i64, Vec<u8>) {
        f.call(FD, cmd.as_bytes(), b)
    }

    /// Descriptor passing and shared memory, the same on `MemFs` and `RealFs`: nominal case, sharing
    /// after the pass, strided reads, a peer that truncates its memory, limits and errors.
    fn fd_passing(f: &mut dyn Fs, addr: &str, tcp: &str) {
        use crate::net::*;
        let (srv, c, s) = unix_pair(f, addr);
        let h = fd(f, "memfd 4096", b"").0;
        assert!(h > 0);
        assert_eq!(fd(f, &format!("write {h} 100"), b"hello").0, 5);
        assert_eq!(fd(f, &format!("read {h} 100 5"), b"").1, b"hello");
        assert_eq!(fd(f, &format!("size {h}"), b"").0, 4096);
        assert_eq!(s_(fd(f, &format!("info {h}"), b"")), "file 4096 rw");
        // passed with a message: it arrives with the bytes
        assert_eq!(fd(f, &format!("send {c} {h}"), b"msg").0, 3);
        assert_eq!(read_n(f, s, 3), "msg");
        assert_eq!(fd(f, &format!("count {s}"), b"").0, 1);
        let r = fd(f, &format!("recv {s}"), b"").0;
        assert!(r > 0 && r != h);
        assert_eq!(fd(f, &format!("count {s}"), b"").0, 0);
        assert_eq!(fd(f, &format!("recv {s}"), b"").0, -EAGAIN);
        assert_eq!(s_(fd(f, &format!("info {r}"), b"")), "file 4096 ro");
        assert_eq!(fd(f, &format!("read {r} 100 5"), b"").1, b"hello");
        // a received descriptor is read-only
        assert_eq!(fd(f, &format!("write {r} 0"), b"x").0, -EACCES);
        assert_eq!(fd(f, &format!("resize {r} 10"), b"").0, -EACCES);
        // shared: the sender's later writes are seen
        assert_eq!(fd(f, &format!("write {h} 0"), b"ab..cd..ef").0, 10);
        assert_eq!(fd(f, &format!("read {r} 0 2 4 3"), b"").1, b"abcdef");
        // rows past the end: the last one cut, the rest dropped
        assert_eq!(fd(f, &format!("read {r} 4090 4 4 3"), b"").1, vec![0; 6]);
        // the owner truncates: fewer bytes, never a fault
        assert_eq!(fd(f, &format!("resize {h} 102"), b"").0, 0);
        assert_eq!(fd(f, &format!("size {r}"), b"").0, 102);
        assert_eq!(fd(f, &format!("read {r} 100 5"), b"").1, b"he");
        assert_eq!(fd(f, &format!("read {r} 200 5"), b"").1, b"");
        assert_eq!(fd(f, &format!("write {h} 100"), b"hello").0, -EINVAL);
        // the most descriptors in one message, and one more
        let many = vec![h.to_string(); FD_MAX_SEND].join(" ");
        assert_eq!(fd(f, &format!("send {c} {many}"), b"m").0, 1);
        assert_eq!(read_n(f, s, 1), "m");
        assert_eq!(fd(f, &format!("count {s}"), b"").0, FD_MAX_SEND as i64);
        for _ in 0..FD_MAX_SEND {
            let x = fd(f, &format!("recv {s}"), b"").0;
            assert!(x > 0);
            assert_eq!(fd(f, &format!("close {x}"), b"").0, 0);
        }
        assert_eq!(fd(f, &format!("send {c} {many} {h}"), b"m").0, -EINVAL);
        // errors
        assert_eq!(fd(f, &format!("send {c} {h}"), b"").0, -EINVAL);
        assert_eq!(fd(f, &format!("send {c} 999"), b"m").0, -EBADF);
        assert_eq!(fd(f, &format!("send 99999 {h}"), b"m").0, -ENOENT);
        assert_eq!(fd(f, "recv 99999", b"").0, -ENOENT);
        assert_eq!(fd(f, "read 999 0 1", b"").0, -EBADF);
        assert_eq!(fd(f, "size 999", b"").0, -EBADF);
        assert_eq!(fd(f, &format!("memfd {}", FD_MAX_MEMORY + 1), b"").0, -EFBIG);
        assert_eq!(fd(f, &format!("resize {h} {}", FD_MAX_MEMORY + 1), b"").0, -EFBIG);
        assert_eq!(fd(f, &format!("read {h} 0 {}", FD_MAX_READ + 1), b"").0, -EINVAL);
        assert_eq!(fd(f, &format!("read {h} 0 4096 4096 4097"), b"").0, -EINVAL);
        assert_eq!(fd(f, &format!("read {h} {} 2", u64::MAX), b"").0, -EINVAL);
        assert_eq!(fd(f, &format!("read {h} 0 1 {} 3", u64::MAX), b"").0, -EINVAL);
        assert_eq!(fd(f, &format!("write {h} {}", u64::MAX), b"x").0, -EINVAL);
        assert_eq!(fd(f, "unknown 1", b"").0, -EINVAL);
        assert_eq!(fd(f, "close x", b"").0, -EINVAL);
        assert_eq!(fd(f, "", b"").0, -EINVAL);
        // the sender closes its handle: the receiver's stays valid
        assert_eq!(fd(f, &format!("close {h}"), b"").0, 0);
        assert_eq!(fd(f, &format!("close {h}"), b"").0, -EBADF);
        assert_eq!(fd(f, &format!("read {r} 0 2"), b"").1, b"ab");
        assert_eq!(fd(f, &format!("close {r}"), b"").0, 0);
        // TCP carries no descriptors
        let tsrv = f.call(NET_LISTEN, tcp.as_bytes(), b"").0;
        let local = String::from_utf8(f.call(NET_INFO, tsrv.to_string().as_bytes(), b"local").1).unwrap();
        let tc = f.call(NET_CONNECT, local.as_bytes(), b"").0;
        assert_eq!(wait_net(f, tc, CONNECTED) & CONNECTED, CONNECTED);
        let m = fd(f, "memfd 8", b"").0;
        assert_eq!(fd(f, &format!("send {tc} {m}"), b"x").0, -EINVAL);
        // no descriptor: like NET_WRITE
        assert_eq!(fd(f, &format!("send {c}"), b"plain").0, 5);
        assert_eq!(read_n(f, s, 5), "plain");
        for id in [tc, tsrv, c, s, srv] {
            f.call(NET_CLOSE, id.to_string().as_bytes(), b"");
        }
        assert_eq!(fd(f, &format!("close {m}"), b"").0, 0);
    }

    fn s_(r: (i64, Vec<u8>)) -> String {
        String::from_utf8_lossy(&r.1).into_owned()
    }

    /// `op` repeated while it answers `transient`, for at most 10 s: on `RealFs`, a child that
    /// another test is spawning holds a copy of every descriptor from its clone to its exec, so a
    /// closed pipe end stays open a moment longer.
    fn until_settled(mut op: impl FnMut() -> (i64, Vec<u8>), transient: i64) -> (i64, Vec<u8>) {
        let start = std::time::Instant::now();
        loop {
            let got = op();
            if got.0 != transient || start.elapsed() > std::time::Duration::from_secs(10) {
                return got;
            }
            std::thread::sleep(std::time::Duration::from_millis(1));
        }
    }

    /// Pipes of op `FD`, the same on `MemFs` and `RealFs`: bytes in order, a pipe passed over a
    /// socket and written by the receiver, end of file, a reader gone, errors.
    fn fd_pipes(f: &mut dyn Fs, addr: &str) {
        use crate::net::*;
        let (srv, c, s) = unix_pair(f, addr);
        let (r, wb) = fd(f, "pipe", b"");
        assert!(r > 0);
        let w: i64 = s_((0, wb)).parse().unwrap();
        assert!(w > 0 && w != r);
        assert!(s_(fd(f, &format!("info {r}"), b"")).starts_with("pipe "));
        assert_eq!(fd(f, &format!("pread {r} 10"), b"").0, -EAGAIN);
        assert_eq!(fd(f, &format!("pwrite {w}"), b"hello").0, 5);
        assert_eq!(fd(f, &format!("pread {r} 3"), b"").1, b"hel");
        assert_eq!(fd(f, &format!("pread {r} 10"), b"").1, b"lo");
        // the wrong end, memory, sizes
        assert_eq!(fd(f, &format!("pwrite {r}"), b"x").0, -EBADF);
        let m = fd(f, "memfd 16", b"").0;
        assert_eq!(fd(f, &format!("pread {m} 1"), b"").0, -ESPIPE);
        assert_eq!(fd(f, &format!("pwrite {m}"), b"x").0, -ESPIPE);
        assert_eq!(fd(f, &format!("read {r} 0 1"), b"").0, -ESPIPE);
        assert_eq!(fd(f, &format!("write {w} 0"), b"x").0, -ESPIPE);
        assert_eq!(fd(f, &format!("pread {r} {}", FD_MAX_READ + 1), b"").0, -EINVAL);
        assert_eq!(fd(f, "pread 999 1", b"").0, -EBADF);
        assert_eq!(fd(f, "pipe 1", b"").0, -EINVAL);
        // a long write is taken in part
        let big = vec![b'z'; FD_PIPE_WRITE + 10];
        assert_eq!(fd(f, &format!("pwrite {w}"), &big).0, FD_PIPE_WRITE as i64);
        assert_eq!(fd(f, &format!("pread {r} {}", FD_PIPE_WRITE * 2), b"").1.len(), FD_PIPE_WRITE);
        // the write end passed to a peer, which writes into it; the sender's copy closed
        assert_eq!(fd(f, &format!("send {c} {w}"), b"p").0, 1);
        assert_eq!(read_n(f, s, 1), "p");
        let pw = fd(f, &format!("recv {s}"), b"").0;
        assert!(pw > 0);
        assert_eq!(fd(f, &format!("close {w}"), b"").0, 0);
        assert_eq!(fd(f, &format!("pwrite {pw}"), b"from the peer").0, 13);
        assert_eq!(fd(f, &format!("close {pw}"), b"").0, 0);
        assert_eq!(fd(f, &format!("pread {r} 100"), b"").1, b"from the peer");
        // every writer gone: end of file (EAGAIN while a child being spawned still holds a copy)
        assert_eq!(until_settled(|| fd(f, &format!("pread {r} 100"), b""), -EAGAIN), (0, Vec::new()));
        assert_eq!(fd(f, &format!("close {r}"), b"").0, 0);
        // the reader gone: EPIPE
        let (r2, wb2) = fd(f, "pipe", b"");
        let w2: i64 = s_((0, wb2)).parse().unwrap();
        assert_eq!(fd(f, &format!("close {r2}"), b"").0, 0);
        // (a child being spawned may hold the read end a moment: the write is then taken)
        assert_eq!(until_settled(|| fd(f, &format!("pwrite {w2}"), b"x"), 1).0, -EPIPE);
        assert_eq!(fd(f, &format!("close {w2}"), b"").0, 0);
        assert_eq!(fd(f, &format!("close {m}"), b"").0, 0);
        for id in [c, s, srv] {
            f.call(NET_CLOSE, id.to_string().as_bytes(), b"");
        }
    }

    #[test]
    fn memfs_fd_pipes() {
        let mut m = MemFs::default();
        fd_pipes(&mut m, "unix:/run/pipe.sock");
        // a full simulated pipe
        let f: &mut dyn Fs = &mut m;
        let (r, wb) = fd(f, "pipe", b"");
        let w: i64 = s_((0, wb)).parse().unwrap();
        let chunk = vec![1u8; crate::net::FD_PIPE_WRITE];
        for _ in 0..crate::net::FD_PIPE_CAPACITY / crate::net::FD_PIPE_WRITE {
            assert_eq!(fd(f, &format!("pwrite {w}"), &chunk).0, chunk.len() as i64);
        }
        assert_eq!(fd(f, &format!("pwrite {w}"), b"x").0, -EAGAIN);
        assert_eq!(fd(f, &format!("pread {r} 1"), b"").1, vec![1]);
        assert_eq!(fd(f, &format!("pwrite {w}"), b"xy").0, 1);
        // the handle table: a pipe needs two
        for h in [r, w] {
            assert_eq!(fd(f, &format!("close {h}"), b"").0, 0);
        }
        let mut last = 0;
        for _ in 0..crate::net::FD_MAX_HANDLES - 1 {
            last = fd(f, "memfd 1", b"").0;
            assert!(last > 0);
        }
        assert_eq!(fd(f, "pipe", b"").0, -EMFILE);
        assert_eq!(fd(f, &format!("close {last}"), b"").0, 0);
        assert!(fd(f, "pipe", b"").0 > 0);
    }

    #[cfg(feature = "native")]
    #[test]
    fn realfs_fd_pipes() {
        let mut f = RealFs::default();
        let dir = std::env::temp_dir().join(format!("vmpipe-{}", crate::sys::process_id()));
        let _ = std::fs::create_dir_all(&dir);
        let addr = format!("unix:{}", dir.join("pipe.sock").display());
        fd_pipes(&mut f, &addr);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn memfs_fd_passing() {
        let mut m = MemFs::default();
        fd_passing(&mut m, "unix:/run/fd.sock", "127.0.0.1:7100");
    }

    #[cfg(feature = "native")]
    #[test]
    fn realfs_fd_passing() {
        let mut f = RealFs::default();
        let dir = std::env::temp_dir().join(format!("vmfd-{}", crate::sys::process_id()));
        let _ = std::fs::create_dir_all(&dir);
        let addr = format!("unix:{}", dir.join("fd.sock").display());
        fd_passing(&mut f, &addr, "127.0.0.1:0");
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// `MemFs` limits that would exhaust a real process's descriptors: the handle table, and a peer
    /// that sends more descriptors than the receiver takes (its connection fails); a closed peer.
    #[test]
    fn memfs_fd_limits() {
        use crate::net::*;
        let mut m = MemFs::default();
        let f: &mut dyn Fs = &mut m;
        let (_, c, s) = unix_pair(f, "unix:/run/lim.sock");
        let first = fd(f, "memfd 16", b"").0;
        for _ in 1..FD_MAX_HANDLES {
            assert!(fd(f, "memfd 16", b"").0 > 0);
        }
        assert_eq!(fd(f, "memfd 16", b"").0, -EMFILE);
        let many = vec![first.to_string(); FD_MAX_SEND].join(" ");
        assert_eq!(fd(f, &format!("send {c} {many}"), b"x").0, 1);
        assert_eq!(fd(f, &format!("recv {s}"), b"").0, -EMFILE);
        assert_eq!(fd(f, &format!("close {first}"), b"").0, 0);
        assert_eq!(fd(f, &format!("send {c} {many}"), b"x").0, -EBADF);
        let h = fd(f, "memfd 16", b"").0;
        let many = vec![h.to_string(); FD_MAX_SEND].join(" ");
        let mut queued = FD_MAX_SEND as i64;
        while queued + (FD_MAX_SEND as i64) <= FD_MAX_QUEUED as i64 {
            assert_eq!(fd(f, &format!("send {c} {many}"), b"x").0, 1);
            queued += FD_MAX_SEND as i64;
        }
        assert_eq!(fd(f, &format!("count {s}"), b"").0, queued);
        assert_eq!(f.call(NET_STATE, s.to_string().as_bytes(), b"").0 & ERROR, 0);
        assert_eq!(fd(f, &format!("send {c} {many}"), b"x").0, 1);
        assert_eq!(f.call(NET_STATE, s.to_string().as_bytes(), b"").0 & ERROR, ERROR);
        assert_eq!(fd(f, &format!("count {s}"), b"").0, queued);
        // the receiver closes: its queued descriptors are released; the sender then gets EPIPE
        f.call(NET_CLOSE, s.to_string().as_bytes(), b"");
        assert_eq!(fd(f, &format!("send {c} {h}"), b"x").0, -EPIPE);
    }

    /// `rendezvous:SALLE` (réseau simulé, comme le relais de la page) : la première connexion
    /// attend, la deuxième la rejoint ; la salle sert ensuite à la paire suivante ; une connexion
    /// qui attend et se ferme libère la salle ; une salle vide ou trop longue est refusée.
    #[test]
    fn memfs_rendezvous() {
        use crate::net::*;
        let mut m = MemFs::new();
        let st = |m: &mut MemFs, id: i64| m.call(NET_STATE, id.to_string().as_bytes(), b"").0;
        let a = m.call(NET_CONNECT, b"rendezvous:salle", b"").0;
        assert!(a > 0);
        assert_eq!(st(&mut m, a) & CONNECTED, 0);
        let b = m.call(NET_CONNECT, b"rendezvous:salle", b"").0;
        assert_eq!(st(&mut m, a) & CONNECTED, CONNECTED);
        assert_eq!(st(&mut m, b) & CONNECTED, CONNECTED);
        assert_eq!(m.call(NET_WRITE, a.to_string().as_bytes(), b"ping").0, 4);
        assert_eq!(s(m.call(NET_READ, b.to_string().as_bytes(), b"100")).1, "ping");
        assert_eq!(m.call(NET_WRITE, b.to_string().as_bytes(), b"pong").0, 4);
        assert_eq!(s(m.call(NET_READ, a.to_string().as_bytes(), b"100")).1, "pong");
        // une autre salle ne rejoint pas
        let c = m.call(NET_CONNECT, b"rendezvous:autre", b"").0;
        let d = m.call(NET_CONNECT, b"rendezvous:salle", b"").0;
        assert_eq!(st(&mut m, c) & CONNECTED, 0);
        assert_eq!(st(&mut m, d) & CONNECTED, 0);
        // celle qui attend se ferme : la suivante attend à son tour
        m.call(NET_CLOSE, d.to_string().as_bytes(), b"");
        let e = m.call(NET_CONNECT, b"rendezvous:salle", b"").0;
        assert_eq!(st(&mut m, e) & CONNECTED, 0);
        let f = m.call(NET_CONNECT, b"rendezvous:salle", b"").0;
        assert_eq!(st(&mut m, e) & CONNECTED, CONNECTED);
        assert_eq!(st(&mut m, f) & CONNECTED, CONNECTED);
        // fin d'un côté : l'autre voit la fin
        m.call(NET_CLOSE, a.to_string().as_bytes(), b"");
        assert_eq!(st(&mut m, b) & EOF, EOF);
        assert!(m.call(NET_CONNECT, b"rendezvous:", b"").0 < 0);
        assert!(m.call(NET_CONNECT, format!("rendezvous:{}", "x".repeat(129)).as_bytes(), b"").0 < 0);
    }

    #[cfg(feature = "native")]
    #[test]
    fn memfs_network_and_crypto() {
        use crate::net::*;
        let mut m = MemFs::new();
        echo_round_trip(&mut m, b"", b"");
        let srv = m.call(NET_LISTEN, b"0.0.0.0:7000", b"tls").0;
        let fp = MemNet::fingerprint_of(7000);
        assert_eq!(s(m.call(NET_INFO, srv.to_string().as_bytes(), b"fingerprint")).1, fp);
        let c = m.call(NET_CONNECT, b"localhost:7000", format!("tls pin={fp}").as_bytes()).0;
        assert_eq!(m.call(NET_STATE, c.to_string().as_bytes(), b"").0 & CONNECTED, CONNECTED);
        // the real engine: TLS 1.3 with the pure-Rust provider, data both ways
        let info = |m: &mut MemFs, id: i64, k: &str| s(m.call(NET_INFO, id.to_string().as_bytes(), k.as_bytes())).1;
        assert_eq!(info(&mut m, c, "tls-version"), "TLSv1.3");
        assert_eq!(info(&mut m, c, "tls-provider"), "rust");
        assert_eq!(info(&mut m, c, "fingerprint"), fp);
        let sv = m.call(NET_ACCEPT, srv.to_string().as_bytes(), b"").0;
        assert_eq!(m.call(NET_WRITE, c.to_string().as_bytes(), &[7u8; 100_000]).0, 100_000);
        assert_eq!(m.call(NET_READ, sv.to_string().as_bytes(), b"200000").1, vec![7u8; 100_000]);
        m.call(NET_WRITE, sv.to_string().as_bytes(), b"back");
        assert_eq!(s(m.call(NET_READ, c.to_string().as_bytes(), b"10")).1, "back");
        // a clean close reaches the server as the end of the stream, without error
        m.call(NET_CLOSE, c.to_string().as_bytes(), b"");
        assert_eq!(m.call(NET_STATE, sv.to_string().as_bytes(), b"").0 & (EOF | ERROR), EOF);
        let c = m.call(NET_CONNECT, b"localhost:7000", b"tls pin=00").0;
        assert!(s(m.call(NET_INFO, c.to_string().as_bytes(), b"error")).1.contains("mismatch"));
        assert_eq!(
            m.call(NET_ACCEPT, srv.to_string().as_bytes(), b"").0,
            -EAGAIN,
            "a failed handshake is never accepted"
        );
        // a real certificate from TLS_CERT, served from MemFs files; missing files are an error
        let (st, fp2) = s(m.call(TLS_CERT, b"/certs", b"localhost,127.0.0.1"));
        assert_eq!((st, fp2.len()), (64, 64));
        assert_eq!(s(m.call(TLS_CERT, b"/certs", b"localhost,127.0.0.1")).1, fp2, "deterministic");
        let srv2 = m
            .call(NET_LISTEN, b"0.0.0.0:7002", b"tls cert=/certs/cert.pem key=/certs/key.pem")
            .0;
        assert_eq!(info(&mut m, srv2, "fingerprint"), fp2);
        let c = m.call(NET_CONNECT, b"localhost:7002", format!("tls pin={fp2}").as_bytes()).0;
        assert_eq!(m.call(NET_STATE, c.to_string().as_bytes(), b"").0 & CONNECTED, CONNECTED);
        assert_eq!(
            m.call(NET_LISTEN, b"0.0.0.0:7003", b"tls cert=/absent key=/certs/key.pem").0,
            -EINVAL
        );
        m.call(
            WRITE_FILE,
            b"/certs/bad.pem",
            b"-----BEGIN CERTIFICATE-----\n!!!!\n-----END CERTIFICATE-----\n",
        );
        assert_eq!(
            m.call(NET_LISTEN, b"0.0.0.0:7003", b"tls cert=/certs/bad.pem key=/certs/key.pem").0,
            -EINVAL
        );
        // a clear client to a TLS server: the server's session fails on the bytes
        let c = m.call(NET_CONNECT, b"localhost:7002", b"").0;
        m.call(NET_WRITE, c.to_string().as_bytes(), b"GET / HTTP/1.0\r\n\r\n");
        let c = m.call(NET_CONNECT, b"localhost:7001", b"").0;
        assert_eq!(s(m.call(NET_INFO, c.to_string().as_bytes(), b"error")).1, "connection refused");
        assert_eq!(m.call(NET_LISTEN, b"0.0.0.0:7000", b"").0, -98);
        // cryptographie : vecteurs connus (SHA-256 « abc », PBKDF2-HMAC-SHA256 RFC 7914)
        assert_eq!(
            s(m.call(CRYPTO, b"sha256", b"abc")).1,
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
        assert_eq!(
            s(m.call(CRYPTO, b"pbkdf2 1 73616c74", b"password")).1,
            "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b"
        );
        let r1 = s(m.call(CRYPTO, b"random 16", b"")).1;
        let r2 = s(m.call(CRYPTO, b"random 16", b"")).1;
        assert_eq!((r1.len(), r1 != r2), (32, true));
        assert_eq!(m.call(CRYPTO, b"random 0", b"").0, -EINVAL);
        assert_eq!(m.call(CRYPTO, b"pbkdf2 0 00", b"x").0, -EINVAL);
        // chiffrement authentifié : nonce tiré, aller-retour, deux scellés différents, altération,
        // autre clé, clé mal formée, trop court
        let key = format!("seal {}", "ab".repeat(32));
        let okey = format!("open {}", "ab".repeat(32));
        let (st, s1) = m.call(CRYPTO, key.as_bytes(), b"bonjour");
        assert_eq!((st, s1.len()), (7 + 12 + 16, 7 + 12 + 16));
        let s2 = m.call(CRYPTO, key.as_bytes(), b"bonjour").1;
        assert_ne!(s1, s2);
        assert_eq!(m.call(CRYPTO, okey.as_bytes(), &s1).1, b"bonjour");
        let mut bad = s1.clone();
        bad[20] ^= 1;
        assert_eq!(m.call(CRYPTO, okey.as_bytes(), &bad).0, -EBADMSG);
        assert_eq!(m.call(CRYPTO, format!("open {}", "cd".repeat(32)).as_bytes(), &s1).0, -EBADMSG);
        assert_eq!(m.call(CRYPTO, b"seal abcd", b"x").0, -EINVAL);
        assert_eq!(m.call(CRYPTO, format!("{key} 00").as_bytes(), b"x").0, -EINVAL);
        assert_eq!(m.call(CRYPTO, okey.as_bytes(), b"court").0, -EBADMSG);
        assert_eq!(s(RealFs::default().call(CRYPTO, b"random 8", b"")).1.len(), 16);
        let (st, fp) = s(m.call(TLS_CERT, b"/certs", b"localhost"));
        assert_eq!((st, fp.len()), (64, 64));
        assert!(s(m.call(READ_FILE, b"/certs/cert.pem", b"")).1.contains("BEGIN CERTIFICATE"));
    }

    #[test]
    fn memfs_native_openers_record_their_paths() {
        let mut m = MemFs::new();
        assert_eq!(s(m.call(EXEC, b"memfs-opened\0", b"")), (0, String::new()));
        let id = m.call(JOB_START, b"xdg-open\0/a b.pdf\0", b"merge").0;
        assert!(id > 0);
        assert_eq!(m.call(POLL, id.to_string().as_bytes(), b"").0, 0);
        m.call(JOB_START, b"open\0/d\0", b"merge");
        assert_eq!(s(m.call(EXEC, b"memfs-opened\0", b"")).1, "/a b.pdf\n/d\n");
    }

    #[test]
    fn memfs_clipboard_programs_copy_and_paste() {
        let mut m = MemFs::new();
        let paste = |m: &mut MemFs| {
            let id = m.call(JOB_START, b"wl-paste\0--no-newline\0", b"").0.to_string().into_bytes();
            (m.call(POLL, &id, b"").0, m.call(JOB_READ, &id, b"1").1)
        };
        // vide : statut 1, comme le vrai wl-paste
        assert_eq!(paste(&mut m).0, 1);
        let id = m.call(JOB_START, b"wl-copy\0", b"merge").0.to_string().into_bytes();
        m.call(JOB_WRITE, &id, "un é".as_bytes());
        m.call(JOB_WRITE, &id, b" deux");
        assert_eq!(m.call(POLL, &id, b"").0, -EAGAIN, "wl-copy lit son entrée jusqu'à la fermeture");
        m.call(JOB_CLOSE, &id, b"");
        assert_eq!(m.call(POLL, &id, b"").0, 0);
        assert_eq!(paste(&mut m), (0, "un é deux".as_bytes().to_vec()));
    }

    #[test]
    fn memfs_crash_keeps_only_synced_data() {
        let mut m = MemFs::new();
        m.call(MKDIR, b"/db", b"");
        m.call(WRITE_FILE, b"/db/log", b"abc");
        // ni le nom ni le contenu ne sont synchronisés
        m.crash(0);
        assert_eq!(m.call(STAT_KIND, b"/db/log", b"").0, -ENOENT);
        assert_eq!(m.call(STAT_KIND, b"/db", b"").0, 1);
        // contenu synchronisé, nom pas encore : perdu
        m.call(WRITE_FILE, b"/db/log", b"abc");
        assert_eq!(m.call(FSYNC, b"/db/log", b"").0, 0);
        m.crash(0);
        assert_eq!(m.call(STAT_KIND, b"/db/log", b"").0, -ENOENT);
        // nom puis contenu synchronisés ; une suite non synchronisée est coupée à `keep` octets
        m.call(WRITE_FILE, b"/db/log", b"abc");
        m.call(FSYNC, b"/db/log", b"");
        m.call(FSYNC, b"/db", b"");
        m.call(APPEND_FILE, b"/db/log", b"defgh");
        m.crash(2);
        assert_eq!(s(m.call(READ_FILE, b"/db/log", b"")), (5, "abcde".into()));
        // ce qui a survécu est sur disque
        m.crash(10);
        assert_eq!(s(m.call(READ_FILE, b"/db/log", b"")).1, "abcde");
        // réécriture non synchronisée : l'ancien contenu revient
        m.call(WRITE_FILE, b"/db/log", b"xyz");
        m.crash(10);
        assert_eq!(s(m.call(READ_FILE, b"/db/log", b"")).1, "abcde");
        // remplacement atomique : écrire, synchroniser, renommer, synchroniser le répertoire
        m.call(WRITE_FILE, b"/db/tmp", b"new");
        m.call(FSYNC, b"/db/tmp", b"");
        m.call(RENAME, b"/db/tmp", b"/db/log");
        m.crash(0);
        assert_eq!(s(m.call(READ_FILE, b"/db/log", b"")).1, "abcde", "renommage pas encore durable");
        m.call(WRITE_FILE, b"/db/tmp", b"new");
        m.call(FSYNC, b"/db/tmp", b"");
        m.call(RENAME, b"/db/tmp", b"/db/log");
        m.call(FSYNC, b"/db", b"");
        m.crash(0);
        assert_eq!(s(m.call(READ_FILE, b"/db/log", b"")).1, "new");
        assert_eq!(m.call(STAT_KIND, b"/db/tmp", b"").0, -ENOENT);
        // une suppression non synchronisée est défaite
        m.call(UNLINK, b"/db/log", b"");
        m.crash(0);
        assert_eq!(s(m.call(READ_FILE, b"/db/log", b"")).1, "new");
        assert_eq!(m.call(FSYNC, b"/absent", b"").0, -ENOENT);
        // programme simulé
        m.call(APPEND_FILE, b"/db/log", b"123");
        assert_eq!(m.call(EXEC, b"memfs-crash\x001\x00", b"").0, 0);
        assert_eq!(s(m.call(READ_FILE, b"/db/log", b"")).1, "new1");
    }

    #[test]
    fn memfs_locks_exclude_like_processes() {
        let mut m = MemFs::new();
        let a = m.call(FLOCK, b"/lock", b"sh").0;
        let b = m.call(FLOCK, b"/lock", b"sh").0;
        assert!(a > 0 && b > a, "partagés ensemble");
        assert_eq!(m.call(STAT_SIZE, b"/lock", b"").0, 0, "fichier créé");
        assert_eq!(m.call(FLOCK, b"/lock", b"ex").0, -EAGAIN);
        assert_eq!(m.call(FLOCK, b"/lock", format!("un {a}").as_bytes()).0, 0);
        assert_eq!(m.call(FLOCK, b"/lock", format!("un {a}").as_bytes()).0, -ENOENT);
        m.call(FLOCK, b"/lock", format!("un {b}").as_bytes());
        let x = m.call(FLOCK, b"/lock", b"ex").0;
        assert!(x > 0);
        assert_eq!(m.call(FLOCK, b"/lock", b"sh").0, -EAGAIN);
        assert!(m.call(FLOCK, b"/other", b"ex").0 > 0, "autre fichier");
        assert_eq!(m.call(FLOCK, b"/lock", b"bad").0, -EINVAL);
        assert_eq!(m.call(FLOCK, b"/no/dir/lock", b"ex").0, -ENOENT);
        m.crash(0);
        assert!(m.call(FLOCK, b"/lock", b"ex").0 > 0, "la coupure libère les verrous");
    }

    #[cfg(feature = "native")]
    #[test]
    fn truncate_cuts_or_extends() {
        let dir = std::env::temp_dir().join(format!("vm-trunc-{}", crate::sys::process_id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir(&dir).unwrap();
        let real = dir.join("f").to_string_lossy().into_owned();
        let mut r = RealFs::default();
        let mut m = MemFs::new();
        for (f, p) in [(&mut r as &mut dyn Fs, real.as_str()), (&mut m as &mut dyn Fs, "/f")] {
            f.call(WRITE_FILE, p.as_bytes(), b"abcdef");
            assert_eq!(f.call(TRUNCATE, p.as_bytes(), b"2").0, 0);
            assert_eq!(s(f.call(READ_FILE, p.as_bytes(), b"")), (2, "ab".into()));
            assert_eq!(f.call(TRUNCATE, p.as_bytes(), b"4").0, 0);
            assert_eq!(f.call(READ_FILE, p.as_bytes(), b"").1, b"ab\0\0");
            assert_eq!(f.call(TRUNCATE, p.as_bytes(), b"x").0, -EINVAL);
            assert_eq!(f.call(TRUNCATE, format!("{p}-absent").as_bytes(), b"0").0, -ENOENT);
        }
        // MemFs : la coupe n'est pas durable avant FSYNC
        m.call(FSYNC, b"/", b"");
        m.call(WRITE_FILE, b"/f", b"abcdef");
        m.call(FSYNC, b"/f", b"");
        m.call(TRUNCATE, b"/f", b"1");
        m.crash(0);
        assert_eq!(s(m.call(READ_FILE, b"/f", b"")).1, "abcdef");
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[cfg(feature = "native")]
    #[test]
    fn realfs_fsync_and_flock() {
        let dir = std::env::temp_dir().join(format!("vm-flock-{}", crate::sys::process_id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir(&dir).unwrap();
        let p = |n: &str| dir.join(n).to_string_lossy().into_owned().into_bytes();
        let (mut f, mut g) = (RealFs::default(), RealFs::default());
        // une prise censée réussir peut échouer un instant : un programme lancé en parallèle par un
        // autre test garde une copie du descripteur entre fork et exec (flock suit l'ouverture)
        let take = |fs: &mut RealFs, path: &[u8], how: &[u8]| {
            for _ in 0..200 {
                let r = fs.call(FLOCK, path, how).0;
                if r != -EAGAIN {
                    return r;
                }
                crate::sys::sleep(Duration::from_millis(5));
            }
            -EAGAIN
        };
        f.call(WRITE_FILE, &p("log"), b"abc");
        assert_eq!(f.call(FSYNC, &p("log"), b"").0, 0);
        assert_eq!(f.call(FSYNC, dir.to_string_lossy().as_bytes(), b"").0, 0);
        assert_eq!(f.call(FSYNC, &p("absent"), b"").0, -ENOENT);
        let a = take(&mut f, &p("lock"), b"ex");
        assert!(a > 0);
        assert_eq!(g.call(FLOCK, &p("lock"), b"sh").0, -EAGAIN, "autre VM du même processus");
        assert_eq!(f.call(FLOCK, &p("lock"), b"ex").0, -EAGAIN, "seconde prise de la même VM");
        assert_eq!(f.call(FLOCK, &p("lock"), format!("un {a}").as_bytes()).0, 0);
        let s1 = take(&mut g, &p("lock"), b"sh");
        let s2 = take(&mut f, &p("lock"), b"sh");
        assert!(s1 > 0 && s2 > 0);
        assert_eq!(f.call(FLOCK, &p("lock"), b"ex").0, -EAGAIN);
        drop(g);
        f.call(FLOCK, &p("lock"), format!("un {s2}").as_bytes());
        assert!(take(&mut f, &p("lock"), b"ex") > 0, "verrou libéré à la fin de la VM");
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[cfg(feature = "native")]
    #[test]
    fn time_is_wall_clock_or_fixed() {
        let mut m = MemFs::new();
        assert_eq!(s(m.call(TIME, b"", b"")).1, format!("{MEMFS_TIME} 0 3600"));
        m.set_time(-86_400, -18_000);
        assert_eq!(s(m.call(TIME, b"", b"")).1, "-86400 0 -18000");
        let (status, text) = s(RealFs::default().call(TIME, b"", b""));
        assert_eq!(status, text.len() as i64);
        let parts: Vec<i64> = text.split(' ').map(|x| x.parse().unwrap()).collect();
        assert_eq!(parts.len(), 3);
        // après 2026-01-01, microsecondes < 10^6, décalage à moins de 15 h
        assert!(parts[0] > 1_767_225_600 && (0..1_000_000).contains(&parts[1]) && parts[2].abs() <= 15 * 3600);
    }

    #[test]
    fn memfs_modes_links_touch_disk() {
        let mut f = MemFs::new();
        f.call(MKDIR, b"/d", b"");
        f.call(WRITE_FILE, b"/d/a", b"hello");
        assert_eq!(f.call(STAT_MODE, b"/d/a", b"").0, 0o644);
        assert_eq!(f.call(STAT_MODE, b"/d", b"").0, 0o755);
        assert_eq!(f.call(CHMOD, b"/d/a", b"493").0, 0);
        assert_eq!(f.call(STAT_MODE, b"/d/a", b"").0, 0o755);
        assert_eq!(f.call(CHMOD, b"/d/a", b"x").0, -EINVAL);
        assert_eq!(f.call(CHMOD, b"/nope", b"420").0, -ENOENT);
        assert_eq!(s(f.call(STAT_OWNER, b"/d/a", b"")).1, "user staff");
        let before = f.call(STAT_MTIME, b"/d/a", b"").0;
        assert_eq!(f.call(TOUCH, b"/d/a", b"").0, 0);
        assert!(f.call(STAT_MTIME, b"/d/a", b"").0 > before);
        assert_eq!(f.call(TOUCH, b"/d/new", b"").0, 0);
        assert_eq!(f.call(STAT_SIZE, b"/d/new", b"").0, 0);
        assert_eq!(f.call(SYMLINK, b"a", b"/d/l").0, 0);
        assert_eq!(f.call(SYMLINK, b"a", b"/d/l").0, -EEXIST);
        assert_eq!(f.call(LSTAT_KIND, b"/d/l", b"").0, 2);
        assert_eq!(f.call(STAT_KIND, b"/d/l", b"").0, 0);
        assert_eq!(f.call(STAT_SIZE, b"/d/l", b"").0, 5);
        assert_eq!(s(f.call(READ_FILE, b"/d/l", b"")).1, "hello");
        assert_eq!(s(f.call(READLINK, b"/d/l", b"")).1, "a");
        assert_eq!(f.call(READLINK, b"/d/a", b"").0, -EINVAL);
        assert_eq!(s(f.call(READDIR, b"/d", b"")).1, "a\0l\0new\0");
        assert_eq!(f.call(UNLINK, b"/d/l", b"").0, 0);
        // a folder renamed keeps the modes and times of everything under it
        f.call(MKDIR, b"/d/sub", b"");
        f.call(WRITE_FILE, b"/d/sub/x", b"x");
        assert_eq!(f.call(CHMOD, b"/d/sub/x", b"384").0, 0);
        assert_eq!(f.call(CHMOD, b"/d/sub", b"448").0, 0);
        let t = f.call(STAT_MTIME, b"/d/sub/x", b"").0;
        assert_eq!(f.call(RENAME, b"/d/sub", b"/d/moved").0, 0);
        assert_eq!(f.call(STAT_MODE, b"/d/moved/x", b"").0, 0o600);
        assert_eq!(f.call(STAT_MODE, b"/d/moved", b"").0, 0o700);
        assert_eq!(f.call(STAT_MTIME, b"/d/moved/x", b"").0, t);
        assert_eq!(f.call(UNLINK, b"/d/moved/x", b"").0, 0);
        assert_eq!(f.call(RMDIR, b"/d/moved", b"").0, 0);
        assert_eq!(f.call(STAT_KIND, b"/d/l", b"").0, -ENOENT);
        let (total, free) = {
            let t = s(f.call(DISK, b"/", b"")).1;
            let mut it = t.split(' ').map(|x| x.parse::<u64>().unwrap());
            (it.next().unwrap(), it.next().unwrap())
        };
        assert_eq!(total - free, 5);
    }

    /// Écrire par un lien, créer un répertoire sur un lien, renommer sur un lien ou un répertoire
    /// qui contient des liens : `MemFs` fait comme le vrai système (`RealFs`), et n'a jamais un
    /// fichier ou un répertoire à côté d'un lien de même chemin (fuzz, #19 : un tel état ne se
    /// réécrivait pas à l'identique par `save_files`/`load_files`).
    #[cfg(all(feature = "native", unix))]
    #[test]
    fn memfs_links_behave_like_the_real_system() {
        let dir = std::env::temp_dir().join(format!("vm-memfs-links-{}", crate::sys::process_id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let d = dir.to_string_lossy().into_owned();
        let mut mem = MemFs::new();
        mem.call(MKDIR, b"/t", b"");
        let mut real = RealFs::default();
        let mut results = Vec::new();
        for (fs, root) in [(&mut mem as &mut dyn Fs, "/t".to_string()), (&mut real, d.clone())] {
            let p = |n: &str| format!("{root}/{n}").into_bytes();
            let ops: Vec<(u64, Vec<u8>, Vec<u8>)> = vec![
                (WRITE_FILE, p("t"), b"x".to_vec()),
                (SYMLINK, b"t".to_vec(), p("l")),
                (WRITE_FILE, p("l"), b"y".to_vec()),
                (APPEND_FILE, p("l"), b"!".to_vec()),
                (READ_FILE, p("t"), Vec::new()),
                (LSTAT_KIND, p("l"), Vec::new()),
                (SYMLINK, b"absent".to_vec(), p("l2")),
                (WRITE_FILE, p("l2"), b"z".to_vec()),
                (READ_FILE, p("absent"), Vec::new()),
                (LSTAT_KIND, p("l2"), Vec::new()),
                (MKDIR, p("l"), Vec::new()),
                (WRITE_FILE, p("f"), b"f".to_vec()),
                (RENAME, p("f"), p("l")),
                (LSTAT_KIND, p("l"), Vec::new()),
                (READ_FILE, p("l"), Vec::new()),
                (READ_FILE, p("t"), Vec::new()),
                (MKDIR, p("d"), Vec::new()),
                (SYMLINK, b"../t".to_vec(), p("d/ln")),
                (RENAME, p("d"), p("e")),
                (LSTAT_KIND, p("e/ln"), Vec::new()),
                (READ_FILE, p("e/ln"), Vec::new()),
                (LSTAT_KIND, p("d/ln"), Vec::new()),
                (MKDIR, p("d2"), Vec::new()),
                (RENAME, p("d2"), p("l2")),
                (LSTAT_KIND, p("l2"), Vec::new()),
            ];
            let got: Vec<(i64, Vec<u8>)> = ops.iter().map(|(op, a, b)| fs.call(*op, a, b)).collect();
            results.push(got);
        }
        assert_eq!(results[0], results[1]);
        assert_eq!(s((results[0][4].0, results[0][4].1.clone())).1, "y!");
        // et l'état obtenu se réécrit à l'identique
        let saved = mem.save_files();
        let mut again = MemFs::new();
        assert!(again.load_files(&saved));
        assert_eq!(again.save_files(), saved);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[cfg(feature = "native")]
    #[test]
    fn realfs_modes_links_touch_disk() {
        let dir = std::env::temp_dir().join(format!("vmfs2-{}", crate::sys::process_id()));
        let d = dir.to_string_lossy().into_owned();
        let mut f = RealFs::default();
        let p = |n: &str| format!("{d}/{n}").into_bytes();
        assert_eq!(f.call(MKDIR, d.as_bytes(), b"").0, 0);
        assert_eq!(f.call(TOUCH, &p("a"), b"").0, 0);
        assert_eq!(f.call(STAT_SIZE, &p("a"), b"").0, 0);
        assert_eq!(f.call(CHMOD, &p("a"), b"384").0, 0);
        #[cfg(unix)]
        assert_eq!(f.call(STAT_MODE, &p("a"), b"").0, 0o600);
        assert!(s(f.call(STAT_OWNER, &p("a"), b"")).1.contains(' '));
        #[cfg(unix)]
        {
            assert_eq!(f.call(SYMLINK, b"a", &p("l")).0, 0);
            assert_eq!(s(f.call(READLINK, &p("l"), b"")).1, "a");
            assert_eq!(f.call(LSTAT_KIND, &p("l"), b"").0, 2);
            assert_eq!(f.call(UNLINK, &p("l"), b"").0, 0);
            assert!(s(f.call(DISK, d.as_bytes(), b"")).1.split(' ').all(|x| x.parse::<u64>().is_ok()));
        }
        assert_eq!(f.call(UNLINK, &p("a"), b"").0, 0);
        assert_eq!(f.call(RMDIR, d.as_bytes(), b"").0, 0);
    }

    #[cfg(feature = "native")]
    #[test]
    fn realfs_env_and_exec() {
        let mut f = RealFs::default();
        assert_eq!(f.call(SETENV, b"VM_TEST_VAR", b"hello world").0, 0);
        assert_eq!(s(f.call(GETENV, b"VM_TEST_VAR", b"")).1, "hello world");
        assert!(s(f.call(ENVLIST, b"", b"")).1.contains("VM_TEST_VAR=hello world\0"));
        assert_eq!(s(f.call(EXEC, b"printenv\0VM_TEST_VAR\0", b"")).1, "hello world\n");
        assert_eq!(s(f.call(EXEC, b"sh\0-c\0echo $VM_TEST_VAR\0", b"")).1, "hello world\n");
        assert_eq!(f.call(UNSETENV, b"VM_TEST_VAR", b"").0, 0);
        assert_eq!(f.call(GETENV, b"VM_TEST_VAR", b"").0, -ENOENT);
        assert_eq!(f.call(EXEC, b"printenv\0VM_TEST_VAR\0", b"").0, 1);
        assert_eq!(s(f.call(EXEC, b"cat\0", b"stdin data")), (0, "stdin data".into()));
        assert_eq!(s(f.call(EXEC, b"sh\0-c\0echo o; echo e >&2; exit 4\0", b"")), (4, "o\ne\n".into()));
        assert_eq!(f.call(EXEC, b"definitely-not-a-binary\0", b"").0, -ENOENT);
        assert_eq!(f.call(EXEC_TTY, b"sh\0-c\0exit 3\0", b""), (3, Vec::new()));
        let id = f.call(SPAWN, b"sh\0-c\0read x; echo got:$x; sleep 5\0", b"in\n").0;
        assert!(id > 0);
        let idb = id.to_string().into_bytes();
        assert_eq!(f.call(POLL, b"0", b"").0, -ENOENT);
        let (st, out) = f.call(WAIT, &idb, b"300");
        assert_eq!(st, -EAGAIN);
        assert_eq!(String::from_utf8_lossy(&out), "got:in\n");
        assert_eq!(f.call(KILL, &idb, b"").0, 0);
        assert_eq!(f.call(WAIT, &idb, b"3000").0, 143);
        let id = f.call(SPAWN, b"sh\0-c\0echo a; echo b >&2; exit 4\0", b"").0;
        let (st, out) = f.call(WAIT, id.to_string().as_bytes(), b"3000");
        assert_eq!((st, String::from_utf8_lossy(&out).into_owned()), (4, "a\nb\n".into()));
        assert_eq!(f.call(SPAWN, b"definitely-not-a-binary\0", b"").0, -ENOENT);
        assert_eq!(f.call(FORGET, &idb, b"").0, 0);
        assert_eq!(f.call(POLL, &idb, b"").0, -ENOENT);
        assert_eq!(f.call(EXEC_TTY, b"definitely-not-a-binary\0", b"").0, -ENOENT);
    }

    #[cfg(feature = "native")]
    #[test]
    fn realfs_roundtrip() {
        let dir = std::env::temp_dir().join(format!("vmfs-{}", crate::sys::process_id()));
        let d = dir.to_string_lossy().into_owned();
        let mut f = RealFs::default();
        let p = |n: &str| format!("{d}/{n}").into_bytes();
        assert_eq!(f.call(MKDIR, d.as_bytes(), b"").0, 0);
        assert_eq!(f.call(MKDIR, d.as_bytes(), b"").0, -EEXIST);
        assert_eq!(f.call(WRITE_FILE, &p("a"), b"abc").0, 0);
        assert_eq!(f.call(APPEND_FILE, &p("a"), b"d").0, 0);
        assert_eq!(s(f.call(READ_FILE, &p("a"), b"")), (4, "abcd".into()));
        assert_eq!(s(f.call(READ_AT, &p("a"), b"1 2")), (2, "bc".into()));
        assert_eq!(s(f.call(READ_AT, &p("a"), b"3 10")), (1, "d".into()));
        assert_eq!(s(f.call(READ_AT, &p("a"), b"9 10")), (0, String::new()));
        assert_eq!(f.call(READ_AT, &p("a"), b"x").0, -EINVAL);
        assert_eq!(f.call(READ_AT, &p("absent"), b"0 1").0, -ENOENT);
        assert_eq!(f.call(WRITE_AT, &p("a"), b"1 XY").0, 2);
        assert_eq!(f.call(WRITE_AT, &p("a"), b"5 !").0, 1);
        assert_eq!(s(f.call(READ_FILE, &p("a"), b"")), (6, "aXYd\0!".into()));
        assert_eq!(f.call(WRITE_AT, &p("a"), b"4294967296 x").0, -EFBIG);
        assert_eq!(f.call(WRITE_AT, &p("a"), b"x").0, -EINVAL);
        assert_eq!(f.call(WRITE_AT, &p("absent"), b"0 x").0, -ENOENT);
        assert_eq!(f.call(WRITE_FILE, &p("a"), b"abcd").0, 0);
        assert_eq!(f.call(STAT_SIZE, &p("a"), b"").0, 4);
        assert_eq!(f.call(STAT_KIND, d.as_bytes(), b"").0, 1);
        assert!(f.call(STAT_MTIME, &p("a"), b"").0 > 0);
        #[cfg(unix)]
        {
            std::os::unix::fs::symlink(&d, format!("{d}/lnk")).unwrap();
            assert_eq!(f.call(LSTAT_KIND, &p("lnk"), b"").0, 2);
            assert_eq!(f.call(STAT_KIND, &p("lnk"), b"").0, 1);
            assert_eq!(f.call(UNLINK, &p("lnk"), b"").0, 0);
        }
        assert_eq!(f.call(RENAME, &p("a"), &p("b")).0, 0);
        assert_eq!(s(f.call(READDIR, d.as_bytes(), b"")).1, "b\0");
        assert_eq!(f.call(STAT_KIND, &p("a"), b"").0, -ENOENT);
        assert_eq!(f.call(UNLINK, &p("b"), b"").0, 0);
        assert_eq!(f.call(RMDIR, d.as_bytes(), b"").0, 0);
        assert_eq!(s(f.call(RUN, b"echo out; echo err >&2; exit 3", b"")), (3, "out\nerr\n".into()));
        assert!(!f.call(CWD, b"", b"").1.is_empty());
        assert!(f.call(GETENV, b"PATH", b"").0 > 0);
    }
}
