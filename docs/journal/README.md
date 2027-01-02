# Journal du projet

Historique des plans, détails de mise en œuvre et mesures, rangés par thème. Les règles de travail (commandes, modèle, conventions, pièges, GC et racines) sont dans [`AGENTS.md`](../../AGENTS.md) ; les guides d'utilisation sont dans [`docs/`](..).

| Fichier | Contenu |
|---|---|
| [outillage.md](outillage.md) | Outillage : commandes, CI et publication |
| [wasm.md](wasm.md) | Plan WASM : la VM dans le navigateur (étapes 0 à 5) |
| [vm.md](vm.md) | VM : organisation, modèle, instructions, convention d'appel |
| [lisp.md](lisp.md) | Lisp bas niveau et Lisp vivant |
| [performance.md](performance.md) | Performance : profileur, bancs, optimiseur, interpréteur Smalltalk |
| [benchmarks.md](benchmarks.md) | Benchmarks against other configurations and languages (Are We Fast Yet, epic #654): decisions, tables, optimization leads |
| [stack-frames.md](stack-frames.md) | Stack frames instead of heap contexts (Cog StackInterpreter style, #675): design, prototype, measurements; cheaper activation and return without frames (#678) |
| [contextes.md](contextes.md) | Cheaper sends: frames on stack pages and contexts created on demand (epic #702): design, measurements per step |
| [gc.md](gc.md) | Ramasse-miettes, become rapide, changement de forme |
| [profileur.md](profileur.md) | Profileur du code Smalltalk (callgrind) |
| [jit.md](jit.md) | JIT : instructions de la VM et méthodes Smalltalk (étapes 1 à 6) |
| [smalltalk.md](smalltalk.md) | Runtime Smalltalk : organisation, conventions, noyau, processus, exceptions |
| [compilateur.md](compilateur.md) | Compilateur Smalltalk écrit en Smalltalk, image, cache compilé |
| [types.md](types.md) | Typage structurel graduel et types dans les outils |
| [composites.md](composites.md) | Classes par composition (composants, composites, aplatissement) |
| [domaines.md](domaines.md) | Plan des domaines, unités et bords (une notion pour conteneurs, vats, membranes, composites, modules) |
| [explicite.md](explicite.md) | Plan « sans globales, primitives explicites » (liaisons par unité, capacités tenues) |
| [tests-framework.md](tests-framework.md) | Framework de tests Smalltalk (SUnit fluent, mocks, Gherkin) |
| [shell.md](shell.md) | Shell : REPL, programmes, fichiers, pipes, blocs, complétion, corbeille |
| [commandes.md](commandes.md) | Plan des commandes externes `!…!` (interpolation `@{…}`, grammaire des mots) |
| [bureau.md](bureau.md) | Bureau : écran, widgets, applications, compositeur, éditeur, outils |
| [ihm-native.md](ihm-native.md) | IHM native « Monolithe » : bureau en pixels, rendu en Smalltalk, polices et icônes vectorielles |
| [code.md](code.md) | Outils du code : miroirs, modèles, différences, bootstrap, déploiement, catégories, changesets |
| [bootstrap.md](bootstrap.md) | Bootstrap souple et images pilotées en Smalltalk (épique #203) : inventaire, paquets, recettes, constructeur |
| [conteneurs.md](conteneurs.md) | Conteneurs : mondes, VM enfants, ordonnancement, priorités, modèles, outil |
| [multicoeur.md](multicoeur.md) | Multicœur : isolats bon marché, messages sans copie, parallélisme (épique #224) |
| [vats.md](vats.md) | Vats et vats légers |
| [proxys.md](proxys.md) | Mandataires transparents : classe interceptante, sémantique, migration des mandataires (épique #259) |
| [distribution.md](distribution.md) | Distribution : nœuds à la Erlang (CapTP par le réseau, VM lancées à distance, liens, superviseurs) |
| [croquet.md](croquet.md) | VM répliquées à la Croquet : déterminisme, conteneur répliqué, réflecteur, arrivée tardive |
| [registre.md](registre.md) | Miroirs d'objets et registre de données |
| [plans.md](plans.md) | Plans (outline), agenda, sécurité des plans, bases de plans |
| [odb.md](odb.md) | Base objet transactionnelle |
| [discussion.md](discussion.md) | Réseau et discussion |
| [llm.md](llm.md) | Language model client behind a local command (the Claude CLI): `LlmClient`, cache, offline mode, journal |
| [apprendre.md](apprendre.md) | Apprendre, an adaptive learning platform (epic #753): knowledge graph, learners, exercises, computer algebra, teacher, lessons, physics, chemistry, history, audiences, class, evaluation |
| [tls.md](tls.md) | TLS everywhere (epic #587): one sans-I/O engine, providers, session ops, `TlsStream` |
| [fuzz.md](fuzz.md) | Fuzz : notre fuzzer (couverture du Lisp et des bytecodes) et cargo-fuzz |
| [memoire.md](memoire.md) | Mémoire Lisp et code de la VM : mesures, libération, arène, code mort |
| [langages.md](langages.md) | Grammaires PEG à la OMeta et petits langages |
| [primitives.md](primitives.md) | Primitives first class, ports par processus, primitives distantes, FFI distant |
| [runtime-smalltalk.md](runtime-smalltalk.md) | Runtime en Smalltalk typé (épique #299) : inventaire du Lisp, ordre de migration, critères |
| [applications-vm.md](applications-vm.md) | Applications du bureau dans leur propre VM (fenêtre distante, facette du bureau, pannes isolées) |
| [migration-image.md](migration-image.md) | Migration hors ligne des images (épique #70) : inventaire, contrat runtime ↔ image, image préservée |
| [bords.md](bords.md) | Bords et vues : un seul bord (membrane), vues déclarées par pragma, valeurs, mandataires compilés |
| [tableur.md](tableur.md) | Tableur objet (épique #168) : formules en Smalltalk, recalcul incrémental, application console et native |
| [presentation.md](presentation.md) | Présentation objet (épique #190) : diapositives d'objets vivants, DSL relu sans exécution, plein écran, diffusion répliquée, console et native |
| [os-x86.md](os-x86.md) | Bare-metal x86_64 system (epic #81): core without `std`, minimal Rust kernel, QEMU and VirtualBox |
| [os-drivers.md](os-drivers.md) | Bare metal, drivers in Smalltalk (epic #631): inventory, hand-over from Rust drivers, interrupt delivery, PS/2, the network stack plan |
| [agenda.md](agenda.md) | Agenda objet (épique #202) : calendriers en DSL, récurrences, vues, rappels, iCalendar, partage répliqué |
| [fichiers.md](fichiers.md) | File manager and asynchronous I/O manager (epic #573): jobs, chunked copies, MemFs test bed, decisions and measurements |
| [wm.md](wm.md) | Window manager in Smalltalk, X11 first (epic #560): X11 protocol over a socket, simulated X server, ICCCM/EWMH manager |
| [wayland.md](wayland.md) | Wayland compositor in Smalltalk (epic #616): descriptor passing and shared memory, protocol from the XML, simulated compositor, nested and real sessions |

Guides : [jit.md](../jit.md), [benchmarks.md](../benchmarks.md), [grammars.md](../grammars.md), [vats.md](../vats.md), [types.md](../types.md), [tests.md](../tests.md), [numbers.md](../numbers.md), [applications.md](../applications.md), [bureau.md](../bureau.md), [web.md](../web.md), [composites.md](../composites.md).
| [recherche/runtime-vivant/](recherche/runtime-vivant/README.md) | Recherche : le runtime vivant (épique #115) : état de l'art, verdicts et ordre des pistes |
| [recherche/](recherche/README.md) | Recherche : pistes d'innovation (épique #93) : état de l'art, verdicts et ordre des pistes |
