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
│ Lisp bas niveau (un seul type : le mot de 64 bits), optimiseur,      │
│ débogueur ; compilateur Lisp aussi écrit en Lisp   src/lang/, lc/    │
├──────────────────────────────────────────────────────────────────────┤
│ VM à pile en Rust : mémoire linéaire, appels, interruptions, signaux,│
│ terminal, fichiers, programmes, sockets TLS              src/*.rs    │
└──────────────────────────────────────────────────────────────────────┘
```

La VM ne connaît ni objets ni Smalltalk : tout ce qui est au-dessus du Lisp (interpréteur, GC, compilateur, bureau) est écrit dans les langages du projet lui-même. Le Smalltalk serait donc **doublement interprété** ; un **JIT** (Cranelift, actif par défaut) compile en code natif les fonctions chaudes de la VM, donc le Lisp et l'interpréteur Smalltalk lui-même, dans un fil à part, avec exactement les mêmes résultats que l'interpréteur (`--no-jit` ou `VM_JIT=0` pour s'en passer).

## Prérequis et compilation

- Rust stable récent (edition 2024), Linux ou macOS.
- Dépendances : `memmap2`, `libc`, pour le réseau `rustls`, `ring`, `rcgen`, et pour le JIT `cranelift-*`.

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

Options : `--heap N`, `--stack N`, `--spare N`, `--no-prelude`, `--no-jit`, `--disasm`, `--trace`, `--profile`, `--lisp-compiler`, `--debug`, `--debug-server` (voir [Inspecter, modifier et déboguer le Lisp](#inspecter-modifier-et-déboguer-le-lisp)).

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

Les nombres passent d'un genre à l'autre tout seuls. Un entier qui dépasse 2^62 devient un grand entier, et `7 / 2` donne la fraction `(7/2)`. Les flottants sont des doubles IEEE, pour la plupart sans objet dans le tas. Exemples : `30 factorial`, `2 sqrt`, `1 / 3 + 0.5`, `1.5e300`, `16rFFFFFFFFFFFFFFFFFFFF`. Le guide est [`docs/numbers.md`](docs/numbers.md).

Les chaînes sont des octets UTF-8 : `size` et `at:` comptent des octets. Les messages par caractère sont `utf8Size`, `characters`, `utf8At:` et `utf8CopyFrom:to:`. `reverse`, `asUppercase` et `asLowercase` travaillent par caractère, et `$é` ou `$€` sont des caractères comme les autres. Les expressions régulières comptent aussi par caractère.

Les **collections persistantes** sont immuables : une « modification » rend une nouvelle version qui partage avec l'ancienne tout ce qui n'a pas changé (comme en Clojure). `PList` (liste chaînée), `PVector` (trie de largeur 32), `PMap` et `PSet` (tables de hachage CHAMP), `PSortedMap` et `PSortedSet` (arbres AVL, parcours dans l'ordre et par intervalle) :

```smalltalk
| v w |
v := #(1 2 3) asPVector.
w := v copyAt: 2 put: 20.
{v. w. w copyWith: 4} printNl.
"(PVector (1 2 3 ) PVector (1 20 3 ) PVector (1 20 3 4 ) )"
```

Le premier lancement charge le noyau depuis ses sources (≈ 2 s) et le garde dans une **image** (`~/.st/images`, ≈ 30 Mo) : les lancements suivants démarrent en ≈ 0,1 s. Après le démarrage, les sources sont compilées par le **compilateur écrit en Smalltalk** (`st/kernel/84-st*.st`), qui produit exactement les mêmes méthodes que celui du runtime en Lisp ; les fichiers chargés sont gardés compilés dans `~/.st/cache`. Options : `--compiler lisp` (compilateur du runtime, ≈ 100 fois plus rapide), `--no-image`, `--rebuild-image`, `--bootstrap smalltalk` (noyau recompilé par le compilateur Smalltalk). `st --help` les détaille. Une image peut ne contenir qu'une partie du noyau : recettes `bureau`, `serveur`, `minimale` (`st --recipe NOM`), construites et vérifiées dans une VM enfant par `st image build` et `st image check`, dérivées par `st image derive`, identiques à l'octet d'une construction à l'autre. Guide : [`docs/bootstrap.md`](docs/bootstrap.md).

### Le shell interactif

```sh
st -i
```

Un REPL Smalltalk avec édition de ligne (historique persistant, Ctrl-R, complétion par Tab des noms, des messages du receveur et des chemins dans une chaîne, coloration), multi-ligne automatique, et des commandes de shell sous forme d'objets :

```smalltalk
ls
cd to: 'src'
grep grep: 'TODO' inAll: '.'
cat file: 'app.log' ==> grep: 'error' ==> count
ls ==> where: [:f | f size > 1000] ==> sortBy: [:f | f size] ==> last: 5
wc file: 'notes.txt'             "lignes, mots, caractères (wc matching: '*.st' : avec le total)"
head file: 'app.log' lines: 20   "tail file: … aussi ; un gros fichier n'est pas lu en entier"
sort file: 'noms.txt' options: #(#ignoreCase #unique)
cat file: 'app.log' ==> grep: 'error' ==> sortLines ==> tail: 5
run line: 'git status'
run background: 'make'          "→ un Job"
(Delay forSeconds: 5) wait &    "ligne finie par & : en arrière-plan"
out show: 3                      "résultat complet du bloc n° 3 ; _3 = l'objet"
rm path: 'vieux.log'             "à la corbeille (rm forever: pour de bon)"
trash restore: 'vieux.log'
```

`rm` met à la corbeille du système : sous Linux celle de freedesktop (`~/.local/share/Trash`, vue et restaurable par les gestionnaires de fichiers), sous macOS `~/.Trash`. `trash` liste son contenu, `trash restore:` remet un élément à sa place, `trash empty` la vide ; `rm forever:` supprime sans corbeille.

Chaque résultat est un bloc numéroté réutilisable (`_n`). `:help` liste les commandes du shell, `ls help` l'aide d'une commande. Ctrl-C interrompt l'évaluation en cours. Au démarrage, `~/.strc` est évalué ; les classes modifiées sont journalisées dans `~/.st_changes` et rejouées.

### Le bureau

```sh
st -i --gui          # ou :gui depuis le REPL
```

Un bureau plein écran dans le terminal, au clavier et à la souris, avec des fenêtres flottantes ou en pavage. F1 affiche l'aide, F10 ou Alt-M le menu principal (une entrée se choisit par son initiale), Ctrl-Q quitte. Un terminal avec le protocole clavier kitty (kitty, WezTerm, Ghostty, iTerm2) donne accès à toutes les combinaisons ; sinon `--no-kitty`. Dans chaque outil, `?` ou le menu de la fenêtre (clic droit) liste ses commandes.

## Les outils du bureau

Chaque application du bureau a son propre processus : une application occupée ne fige qu'elle-même (son titre indique « ne répond pas », Ctrl-C l'interrompt, un clic droit la ferme de force) ; le bureau et les autres applications restent utilisables.

| Outil (initiale) | Rôle | Depuis un shell du bureau |
|---|---|---|
| **Workspace** (W) | éditeur de code : Ctrl-D do it, Ctrl-P print it, Ctrl-O inspect it ; Ctrl-C interrompt ; volet de l'historique (Alt-H) | — |
| **Navigateur de classes** (N) | Browser façon navigateur internet : catégories de classes (volet à gauche, `<category: …>`), adresse `Foo>>bar` (Ctrl-L), historique (Alt-, / Alt-.), recherche (Ctrl-F), volets des modifications et des résultats, Ctrl-S compile (et vérifie les types) | `typecheck class: Foo` |
| **Transcript** (T) | sortie des programmes | — |
| **Shell** (S) | commandes en arrière-plan, résultats en blocs cliquables (`_n`, `out show: n`) | — |
| **Historique des évaluations** (H) | toutes les évaluations des Workspace (base objet `~/.st/workspace`) : par date, contenu ou nombre ; sessions à rouvrir avec leur brouillon ; effacer, purger, fenêtres privées | — |
| **Editeur de texte** (E) | UTF-8 (caractères larges), annulation, recherche et remplacement, curseurs multiples, sélection verticale ; gros fichiers lus à la demande ; menu « Déboguer ce fichier Lisp » | `edit file: 'notes.txt'` |
| **Plans** (P) et **Agenda** (A) | outlines à la org-mode en objets, tâches, tableaux, code, exports Markdown / HTML / Org ; rangés dans des bases de plans nommées (base objet), agenda filtré par base et mis à jour en direct | `plans`, `outline plan: 'Projet' in: 'travail'`, `agenda base: 'perso'` |
| **Discussion** (D) | client du serveur de chat (voir plus bas) | `chat` |
| **Objets (base)** (O) | une base objet : clés de la racine, vérifier, compacter, sauvegarder | `odb browse: 'base'` |
| **Lisp (runtime)** (L) | le Lisp du runtime : fonctions, globales, structures, sources, désassemblage, appelants, pile ; modifier et tracer à chaud | — |
| **Mise au point Lisp** (M) | sessions de débogage de programmes Lisp (VM imbriquée ou autre processus) | — |
| **Conteneurs** (C) | mondes Smalltalk isolés : création, évaluation, inspection, erreurs, navigateur | — |

Le guide [`docs/bureau.md`](docs/bureau.md) présente chaque outil en détail : utilisation, raccourcis, limites. Chaque outil est une application (menus, raccourcis et dialogues construits depuis ses actions) ; [`docs/applications.md`](docs/applications.md) explique comment en écrire une, et la galerie des composants (initiale G) en est un exemple.

L'**inspecteur** s'ouvre depuis un Workspace (Ctrl-O), un shell ou un résultat. Le **débogueur** Smalltalk s'ouvre tout seul quand une évaluation lancée depuis un outil échoue : pile, source avec la ligne courante, variables ; Ctrl-G reprendre, Ctrl-R redémarrer le cadre choisi, Échap abandonner.

## Faire évoluer le code Smalltalk

Plusieurs approches, de la plus directe à la plus prudente :

1. **Directement dans le système vivant** : Browser (Ctrl-S), `Foo compile: 'bar [ ^1 ]'`, classes tapées au REPL. Les modifications sont journalisées (`~/.st_changes`) et rejouées au démarrage suivant ; `fileOut` écrit une classe en syntaxe GNU.
2. **Dans un modèle** : « Copie du système (modèle) » dans le menu du Browser, ou `ModelEnvironment fromFiles: #('a.st')`. On modifie un modèle statique sans toucher au système qui tourne, puis : « Vérifier le modèle », « Différences avec le système vivant » (un changeset), « Appliquer au système vivant… » (vérifié avant, avec migration des instances si la forme d'une classe change), ou « Bootstrap » (écrit le noyau modifié et démarre un autre `st --kernel` dessus pour l'essayer).
3. **Dans un conteneur** : voir [Conteneurs](#conteneurs) ; on y essaie du code sur une copie du système, sans risque pour la session.

Les changesets sont des fichiers de commandes `Changes …` relus sans rien exécuter (`ChangesTool`, « Ouvrir un changeset… »).

## Typer du Smalltalk

Un typage **structurel et graduel** à la TypeScript, vérifié par un outil et **sans effet à l'exécution**. Les types s'écrivent dans des pragmas ; le code non annoté vaut `any`.

```smalltalk
deposit: n [ <args: #('Integer') returns: 'Integer'> balance := balance + n. ^balance ]
ownerSize [ <returns: 'Integer'> owner isNil ifTrue: [^0]. ^owner size ]   "owner : String | nil"
```

Le système a des unions, `nil` strict (`String | nil`), des protocoles structurels, des génériques (`Array<T>`, `<R> collect: [:T | R] -> Array<R>`, inférence à l'appel), et un rétrécissement par `isNil`, `isKindOf:`… Le noyau est typé par des déclarations à part (`st/kernel/84-typeskernel.st`). La vérification se fait dans le Browser à chaque Ctrl-S, ou par `typecheck class: Foo` / `typecheck file: 'x.st'` dans un shell. Guide complet : [`docs/types.md`](docs/types.md).

## Conteneurs

Un conteneur (`World`) est un monde Smalltalk isolé **dans la même VM** : son tas, ses classes, ses globales. Rien n'est partagé avec l'hôte : les échanges se font par copie de données (entiers, chaînes, symboles, tableaux…). Une erreur, une boucle sans fin ou un tas plein n'atteignent que lui. On peut limiter sa mémoire Lisp, son temps par évaluation, sa sortie, la taille des réponses et des sources, et le **sceller** (plus de modification de classes, de méthodes ni de globales). Le terminal, les fichiers, le réseau et les programmes y sont refusés.

**Depuis le code** :

```smalltalk
| w |
w := World new: 8388608.                 "clone de la session ; World fromTemplate: = modèle propre du démarrage"
w load: 'Object subclass: Foo [ bar [ ^42 ] ]'.
w timeLimit: 1000; sealed: true.
(w evaluate: 'Foo new bar') printNl.     "42"
[w evaluate: 'nil foo'] on: WorldError do: [:e | e messageText displayNl].
(w evaluate: '[true] whileTrue' budget: 100000) printNl.   "nil : suspendu (w resume: n)"
w output displayNl                       "sortie capturée"
```

`World bootFrom: fichiers size: n` démarre un monde à vide depuis des fichiers du noyau (noyau réduit) ; `WorldSpec` décrit une recette (base + extensions) dont on tire des mondes. Les plans ouverts depuis un fichier sont évalués dans un conteneur scellé : un plan hostile ne voit ni la session ni les fichiers.

**Depuis le bureau** : l'outil **Conteneurs** (C).

- `n` crée un conteneur : base `clone` (copie de la session), `modele` (modèle propre, sans les données de la session) ou `bac` (noyau réduit), taille du tas, puis limites sous la forme `lisp=16777216 temps=0 sortie=1048576 réponse=0 source=0 scellé=non priorité=5` (`l` pour les changer ensuite ; 0 = aucune ; `temps` vaut pour toute l'évaluation, reprises comprises).
- `p` change la **priorité** (1 à 9, 5 par défaut) : la part du processeur parmi les conteneurs, doublée à chaque cran, sans famine (partage pondéré, comme le *nice* de Linux). Depuis le code : `w priority: 7`, ou `VmWorld spawn: 'priority=7'`.
- Entrée, puis du code dans la ligne du bas : l'évaluation tourne en tâche de fond (Ctrl-C l'interrompt) ; au-delà de 30 s elle est suspendue, `c` la reprend.
- `e` montre la dernière erreur avec sa pile, relevée dans le conteneur ; `i` inspecte la dernière valeur, `g` une expression (dans l'inspecteur, Entrée descend dans un champ, ← remonte).
- `b` ouvre le Browser **sur le conteneur** : Ctrl-S y compile la méthode, pas dans la session.
- `f` charge un fichier source, `r` remet à zéro depuis la base, `d` oublie le conteneur.

Pas de pas à pas dans un conteneur : une erreur donne son message et sa pile.

### Vats : objets qui se parlent entre conteneurs

Un `VmWorld` est une VM à part, une tâche du groupe de fils du processus (quelques fils système pour tous les conteneurs, partage pondéré par la priorité de chacun ; sous horloge virtuelle, la file déterministe de l'arbre) ; ses objets se parlent avec ceux de l'hôte par **envois différés** (à la E) : un envoi à une référence lointaine rend tout de suite une **promesse**, le message est traité dans un tour de l'autre vat.

```smalltalk
| w r c |
w := VmWorld new.
r := w root.                                       "référence vers l'objet d'amorce de l'enfant"
(r evaluate: '3 + 4') wait printNl.                "7 ; wait est interdit pendant un tour"
c := (r evaluate: 'OrderedCollection new') wait.   "l'objet reste dans l'enfant : une FarRef"
(c add: 5; yourself) size then: [:n | n printNl]   "pipelining, rappel dans un tour"
```

Valeurs simples copiées, objets passés par référence (une `FarRef` qui revient redevient l'objet), erreurs lointaines en `RemoteError`, pipelining, libération explicite ou par le GC (références faibles), membranes révocables pour donner une capacité réduite à un conteneur scellé, frères qui se parlent par le parent puis par un lien direct. Guide : [`docs/vats.md`](docs/vats.md).

**Vats légers** : `Vat light` crée un vat dans la même VM (création en µs, envoi sans copie) pour structurer du code de confiance. Le runtime protège sa structure (méthodes vérifiées et gelées, champs du runtime en lecture seule, miroirs de structure par capacité). Chaque vat ne nomme que ce que sa **vue** lui donne et n'envoie que les sélecteurs qu'il importe (table de symboles par vat) ; il instancie des **modules** en classes privées (extensions sous sélecteur privé, rechargement avec migration des instances) et **publie** ce qu'il veut rendre au système par une capacité `SystemChanges`. Application « Vats légers » et Browser sur la vue d'un vat. Guide : [`docs/vats.md`](docs/vats.md#vats-légers--des-vats-dans-une-même-vm).

## Inspecter, modifier et déboguer le Lisp

Le Lisp est vivant lui aussi : chaque programme garde ses métadonnées de débogage (fonctions, lignes, variables, structures), on peut y ajouter et redéfinir du code pendant qu'il tourne, et le déboguer pas à pas. Plusieurs approches :

**En ligne de commande**, sur un programme Lisp :

```sh
lisp --debug prog.lisp          # invite (lisp) : step, next, finish, continue, break prog.lisp:12,
                                # break nom-de-fonction, bt, locals, print x, list, restart…
lisp --debug-server prog.lisp   # même protocole pour un autre programme (réponses terminées par @end)
```

Une erreur d'exécution affiche toujours une pile `#n fonction+décalage (fichier:ligne) x=…`.

**Depuis le Lisp lui-même** (`src/lang/debug.lisp`, dans le prélude) : `(dbg-backtrace)`, `(dbg-describe adresse "struct")`, `(dbg-disasm "fonction")`, `(dbg-function-named "f")`, `(dbg-eval "nom" "(define (f x) …)")` (compile et installe du code à chaud ; une fonction redéfinie est suivie par tous ses appels, ceux qui l'avaient inlinée sont recompilés), `(dbg-trace! "f" 1)` / `(dbg-untrace! "f")`.

**Depuis Smalltalk, sur le runtime en cours** : la globale `Lisp` donne des miroirs du Lisp qui fait tourner le Smalltalk.

```smalltalk
(Lisp functionNamed: 'floor-div') source displayNl.
(Lisp functionNamed: 'floor-div') callers printNl.
Lisp backtrace printNl.
Lisp evaluate: '(define (double x) (* 2 x)) (double 21)'.     "42"
(Lisp functionNamed: 'floor-div') trace.                     "compte les appels ; untrace"
Lisp useLispCompiler: true      "unités compilées par le compilateur Lisp écrit en Lisp"
```

Le code compilé à l'exécution passe par défaut par le service de la VM, écrit en Rust (≈ 5 fois plus rapide). Le compilateur Lisp écrit en Lisp (`src/lang/lc`) produit exactement le même code, octet pour octet, et se choisit au démarrage par `st --lisp-compiler lisp` ou `lisp --lisp-compiler`, ou en cours de route par `Lisp useLispCompiler: true` / `(lc-use!)`. Le compilateur Rust compile toujours les programmes au démarrage.

Dans le bureau, l'outil **Lisp (runtime)** (L) parcourt fonctions, globales et structures (d source/désassemblage, c appelants, e appelés, r références, p pile) ; la source d'une fonction s'y modifie et Ctrl-S l'installe à chaud, `t` la trace. Les fichiers `~/.st/extensions/*.lisp` sont compilés dans le runtime au démarrage.

**Déboguer un programme Lisp depuis Smalltalk**, de deux façons :

- dans une **VM imbriquée** (un conteneur Lisp : sa mémoire et son code, rien de partagé) : `Lisp debug: source named: 'prog'`, `Lisp debugFile: 'prog.lisp'` ;
- dans **un autre processus** (`lisp --debug-server`) : `Lisp debugRemote: 'prog.lisp'`.

Les deux rendent un objet au même protocole (`step next finish continue break: backtrace locals: print: output…`). Dans le bureau :

- l'outil **Mise au point Lisp** (M) liste les sessions : `n` nouvelle session sur un fichier en VM imbriquée, `p` dans un autre processus, Entrée ouvre le débogueur, `r` redémarre, `d` ferme, `x` oublie ;
- dans l'**éditeur de texte**, le menu « Déboguer ce fichier Lisp » débogue le texte en cours d'édition ;
- la fenêtre du **débogueur** montre la source avec la ligne en cours, la pile, les variables du cadre choisi et la sortie : `s` step, `n` next, `f` finish, `c` continue, `i` stepi, `r` restart, `b` point d'arrêt sur la ligne du curseur, `a` sur une fonction. La fermer garde la session.

## Base objet

Une base objet transactionnelle, transparente et partagée entre processus `st`, entièrement en Smalltalk : on y range des objets ordinaires, chargés à la demande, avec des transactions isolées par instantané (sérialisables sur demande).

```smalltalk
| db |
db := ObjectDB open: 'ma-base'.
db transaction: [db at: #compteur put: 1].
(db at: #compteur) printNl.
```

`PersistentDictionary`, `PersistentSet` et `PersistentList` (B-arbres) ne chargent et n'écrivent que les nœuds touchés. Les collections persistantes (`PVector`, `PMap`…) s'y rangent aussi : elles se chargent par morceaux, et ranger une nouvelle version n'écrit que ses nœuds neufs. Commande des shells : `odb stats: 'ma-base'`, `verify:`, `compact:`, `backup:to:`, `browse:` ; outil **Objets (base)** (O).

## Serveur de discussion

Une discussion façon Slack (canaux, messages directs, fils, réactions, modification et suppression, présence, historique), entièrement en Smalltalk, sur un protocole binaire maison (ni HTTP ni JSON). Elle passe par TLS avec épinglage du certificat, et les mots de passe sont stockés côté serveur (PBKDF2).

Le serveur se pilote depuis le bureau, ou se lance sans interface :

- **Bureau** : application **Forum (serveur de discussion)** (menu F). On y démarre et arrête le serveur, on règle répertoire, adresse, port, TLS, inscription libre, base objet, débit, itérations PBKDF2 et messages gardés. On y voit l'empreinte du certificat à donner aux utilisateurs. On y gère aussi les **utilisateurs** (login, mot de passe, courriel) : création, changement du courriel ou du mot de passe, suppression, déconnexion, avec qui est en ligne. Les comptes se gèrent aussi quand le serveur est arrêté. Les réglages sont gardés dans `~/.st/chat/server`.
- **Sans interface** :

```sh
ST_CHAT_ACCOUNTS='alice:secret1 bob:secret2' st --chat-server
```

| Variable | Rôle | Défaut |
|---|---|---|
| `ST_CHAT_DIR` | comptes, canaux, journal, certificat | `~/.st/chat-server` |
| `ST_CHAT_HOST` | adresse d'écoute | `0.0.0.0` |
| `ST_CHAT_PORT` | port (0 = choisi par le système) | `7443` |
| `ST_CHAT_OPEN` | `1` : inscription libre | `0` |
| `ST_CHAT_ACCOUNTS` | comptes à créer s'ils manquent | — |
| `ST_CHAT_PLAIN` | `1` : sans TLS | `0` |
| `ST_CHAT_DB` | `1` : données dans une base objet | `0` |
| `ST_CHAT_RATE` | requêtes par connexion et par 10 s (0 : sans limite) | `30` |
| `ST_CHAT_ITER` | itérations PBKDF2 des mots de passe | `100000` |
| `ST_CHAT_KEEP` | messages gardés en mémoire par conversation | `1000` |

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
| `tests/smalltalk.rs` | runtime (`tests/st/*.lisp`), programmes Smalltalk (`tests/stl/*.st` + `.out`/`.txt`/`.err`) et tests écrits avec le framework (`tests/sunit/*.st`) |
| `tests/shell.rs`, `tests/tui.rs` | REPL et bureau, touches injectées, horloge virtuelle |
| `tests/bootstrap.rs`, `tests/extensions.rs`, `tests/chat.rs`, `tests/signals.rs`, `tests/image.rs` | vrai binaire `st` : bootstrap du noyau, extensions, chat TLS entre processus, signaux POSIX, image sur disque |

Les tests Smalltalk utilisent un système de fichiers simulé (`MemFs`). Un seul programme : `STL_ONLY=nom cargo test --release --test smalltalk smalltalk_programs` ; `STL_BLESS=1` enregistre la sortie obtenue. `STL_COMPILER=smalltalk` fait passer les programmes, le REPL et le bureau des tests par le compilateur écrit en Smalltalk (mêmes résultats attendus).

### Écrire des tests Smalltalk

Le noyau a un framework de tests (guide : [`docs/tests.md`](docs/tests.md)) : sous-classes de `TestCase`, vérifications fluentes, tests paramétrés, isolation en conteneur.

```smalltalk
TestCase subclass: StackTest [
  testPush [ | s | s := OrderedCollection new. s addLast: 3. (self expect: s) to haveSize: 1 ]
  testPop [ (self expect: [OrderedCollection new removeLast]) to raise: Error ]
]
```

```sh
st --test stack-test.st                       # rapport, code de sortie 0 si tout passe, 1 sinon
st --test --test-filter '*>>testPush' stack-test.st
st --test --junit rapport.xml stack-test.st   # JUnit XML pour la CI
st --test                                     # tous les tests du système
```

Des scénarios Gherkin (`.feature`, mots-clés anglais) se lancent de la même façon, avec leurs définitions d'étapes : `st --test cart-steps.st cart.feature`.

Dans un shell : `test class: StackTest`, `test all`, `test failed`. Les tests du dépôt écrits ainsi sont dans `tests/sunit/*.st` (`SUNIT_ONLY=nom`, `SUNIT_VERBOSE=1`) et `tests/features/*.feature` (`FEATURE_ONLY=nom`).

## Performances

Les bancs (`bench/*.st`) comptent les **instructions de la VM** par unité de travail. La mesure est déterministe (elle passe par l'interpréteur pas à pas, JIT ou non) ; l'interpréteur exécute environ 100 millions d'instructions par seconde, le JIT deux à trois fois plus sur les calculs longs (`compile` : 2,3 → 0,8 s).

Le JIT (`src/vm/jit.rs`) compile les fonctions chaudes (1 000 entrées) dans un fil à part, et partage le code compilé entre les VM d'un même processus. Réglages : `VM_JIT=0` (sans JIT), `VM_JIT_THRESHOLD=n`, `VM_JIT_SYNC=1` (compilation sans fil à part), `VM_JIT_STATS=1` (statistiques sur stderr). Il tourne sur Linux x86_64, Linux aarch64 et macOS arm64 (vérifiés en CI ; aarch64 aussi sous `qemu-aarch64`). Guide : [`docs/jit.md`](docs/jit.md).

Au-dessus, le **JIT des méthodes Smalltalk** (`st/31-stjit.lisp`) traduit une méthode très utilisée (10 000 activations ou sauts arrière) en une fonction Lisp, compilée à chaud puis en code natif : plus de décodage ni d'aiguillage par bytecode, pile à des places connues, arithmétique sur les SmallIntegers et comparaisons en ligne. Les contextes qui ne s'échappent pas (ni `thisContext`, ni closure, ni processus suspendu) sont recyclés au retour : beaucoup moins d'allocations et de collectes. Les envois du code compilé passent par un cache en ligne, activent le contexte en une fois et appellent directement le code compilé de l'appelé. Les contextes restent ceux de l'interpréteur (débogueur, exceptions, processus inchangés). Gain ≈ 1,4 à 1,7 fois sur les calculs longs ; `st --st-jit N` règle le seuil (0 = coupé).

```sh
./bench/run.sh [nom...]       # mesure
./bench/check.sh              # comparaison à bench/baseline.txt (échec au-delà de 3 %)
./bench/check.sh --update     # nouvelle référence
st --profile prog.st          # instructions par fonction du runtime (stderr)
lisp --profile prog.lisp
```

### Profiler du code Smalltalk (KCachegrind)

Le profileur échantillonne la pile Smalltalk toutes les 10 000 instructions de la VM, compte exactement les appels, mesure exactement les primitives et les collectes, et écrit le résultat au **format callgrind**, avec les sources des méthodes profilées : KCachegrind (ou qcachegrind, ou `callgrind_annotate`) montre l'arbre d'appels, les coûts par fonction et le code annoté ligne par ligne. Événements : `Instr` (instructions de la VM) et `Alloc` (octets alloués).

```smalltalk
r := Profiler spyOn: [MonCalcul new run].   "ProfileResult"
r reportString.                             "coût propre, appels, arbre"
r writeCallgrind: 'calcul.callgrind'.       "+ calcul.callgrind.sources/"
profile run: [MonCalcul new run]            "commande des shells : rapport"
profile run: [MonCalcul new run] to: 'calcul.callgrind'
profile view                                "dernier profil dans KCachegrind"
```

```sh
st --st-profile calcul.callgrind prog.st     # profil du chargement de prog.st
kcachegrind calcul.callgrind
st --profile-callgrind rt.callgrind prog.st  # profil du runtime Lisp (st/*.lisp)
lisp --profile-callgrind p.callgrind prog.lisp
```

Dans le bureau : « Profile it » (Alt-P) du Workspace, et la fenêtre « Profil » (arbre et liste des fonctions, sources annotées) pour ceux qui n'ont pas KCachegrind.

## Dans le navigateur

Le système entier tourne aussi dans une page web (WebAssembly) : bureau natif dès le chargement, image téléchargée
(démarrage ≈ 0,6 s), fichiers gardés entre deux visites, JIT qui produit du WebAssembly,
conteneurs dans des Web Workers, réseau par un relais WebSocket.

- **Essayer sans rien installer** : [la page en ligne](https://gwenaelcasaccio.github.io/smalltalk/)
  (GitHub Pages, déployée par [`pages.yml`](.github/workflows/pages.yml) après chaque release ; « bureau »
  puis « Démarrer »).
- **Page, module WASM et image à servir soi-même** :
  [`vm-web.tar.gz`](https://github.com/GwenaelCasaccio/smalltalk/releases/latest/download/vm-web.tar.gz)
  de la dernière [version](https://github.com/GwenaelCasaccio/smalltalk/releases/latest) (page,
  `vm_web.wasm`, image `st.img.gz`, relais `relay.mjs`) : `node relay.mjs`, ou n'importe quel serveur
  de fichiers (`python3 -m http.server`).
- **Le code** : [`web/`](web/) (la crate du module et la page, [`web/www/`](web/www/)),
  [`wasm/`](wasm/) (construction, image, relais, tests sous Node), et dans la VM la feature `native`
  désactivée ([`src/vm/wasmjit.rs`](src/vm/wasmjit.rs) : JIT qui produit du WebAssembly).

Pour la construire depuis les sources :

```sh
./wasm/build-web.sh && node wasm/relay.mjs     # http://localhost:8000/
```

Voir [docs/web.md](docs/web.md).

## Intégration continue

`.github/workflows/` contient six workflows.

- **`ci.yml`** :
  - formatage et clippy ;
  - build et tests en release sur Linux (x86_64, aarch64) et macOS, JIT, page web sous Node ;
  - bancs comparés à la référence (tableau dans le résumé de l'exécution), courte campagne de fuzz.
- **`variantes.yml`** : suite Smalltalk sous les variantes du GC et avec le compilateur Smalltalk, Rust minimal (1.92), clippy de la dernière stable ; chaque semaine et sur les PR qui touchent au GC ou aux compilateurs.
- **`fuzz.yml`** : campagnes plus longues chaque semaine (corpus gardé en cache, une issue par constat).
- **`audit.yml`** : `cargo deny` (vulnérabilités RustSec, licences, sources), chaque semaine et à chaque changement de dépendances.
- **`release.yml`** : une étiquette `v*` relance la CI complète, puis produit les archives `tar.gz`, leurs `SHA256SUMS` et une attestation de provenance (`gh attestation verify archive.tar.gz --repo GwenaelCasaccio/smalltalk`), attachées à une release GitHub ; la page en ligne est déployée ensuite.
- **`pages.yml`** : la page en ligne (appelée par `release.yml`, ou à la demande).

```sh
git tag v0.1.0 && git push origin v0.1.0
```

Dependabot propose les mises à jour des crates et des actions.

## Organisation du dépôt

```
src/            VM (vm.rs, memory.rs, instr.rs, asm.rs, term.rs, signal.rs, fs.rs, net.rs…)
src/lang/       compilateur Lisp (lexer, reader, analyze, opt, codegen, stdlib.lisp, debug.lisp),
                compilation incrémentale, débogueur ; lc/ = compilateur Lisp écrit en Lisp
src/bin/        CLI lisp et st
st/*.lisp       runtime Smalltalk (objets, GC, bytecodes, interpréteur, primitives, parser,
                générateur de code, chargeur, ordonnanceur, conteneurs…)
st/kernel/*.st  noyau Smalltalk et outils du bureau, chargés par ordre alphabétique
bench/          bancs d'essai et référence
tests/          tests d'intégration
build.rs        embarque st/*.lisp et st/kernel/*.st dans le binaire st
```

## Documentation

[`docs/bureau.md`](docs/bureau.md) est le guide du bureau et de ses outils, [`docs/applications.md`](docs/applications.md) celui de l'écriture d'une application du bureau, [`docs/types.md`](docs/types.md) celui du typage, [`docs/tests.md`](docs/tests.md) celui des tests Smalltalk, [`docs/vats.md`](docs/vats.md) celui des vats (objets qui se parlent entre conteneurs), [`docs/parallelisme.md`](docs/parallelisme.md) celui du parallélisme sur plusieurs cœurs (isolats, `parallelCollect:`, tampons partagés, rejeu), [`docs/numbers.md`](docs/numbers.md) celui des nombres (entiers, grands entiers, flottants, fractions), [`docs/web.md`](docs/web.md) celui de la VM dans le navigateur. [`docs/fuzz.md`](docs/fuzz.md) décrit le fuzz : notre fuzzer, guidé par la couverture du code Lisp et des bytecodes, pour les formats lus dans la VM, et cargo-fuzz pour les décodeurs Rust. [`AGENTS.md`](AGENTS.md) résume les règles de travail : commandes, modèle de la VM, conventions du Lisp et du runtime (valeurs taguées, primitives, GC et racines), tests, pièges connus, et où trouver quoi. [`docs/journal/`](docs/journal/README.md) est la référence détaillée, par thème : jeu d'instructions, Lisp, runtime, chaque partie du noyau et du bureau, historique des plans, choix de conception, mesures et limites connues.

Limites principales :
- grands entiers bornés à 32 Ko (≈ 79 000 chiffres) ;
- pas d'image sur disque pour les conteneurs ;
- pas de pas à pas pour le Smalltalk (le débogueur reprend et redémarre des cadres), ni dans un conteneur ;
- typage graduel et non sûr (comme TypeScript) : il signale, il n'empêche rien.

## Licence

MIT : voir [LICENSE](LICENSE).
