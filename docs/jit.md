# Le JIT

La VM exécute des instructions simples (pile, mémoire, sauts, appels) ; le Lisp est compilé vers
elles, et tout le reste (interpréteur Smalltalk, GC, compilateur, bureau) est écrit en Lisp ou en
Smalltalk. Sans JIT, le Smalltalk est donc **interprété deux fois** : ses bytecodes par
l'interpréteur Smalltalk, lui-même fait d'instructions de la VM interprétées par Rust.

Le JIT a deux étages, sur un seul compilateur de code machine ([Cranelift](https://cranelift.dev)) :

1. **les instructions de la VM** (`src/vm/jit.rs`) : les régions chaudes du code de la VM — donc le
   Lisp, et l'interpréteur Smalltalk lui-même — deviennent du code natif ;
2. **les méthodes Smalltalk** (`st/31-stjit.lisp`) : une méthode très utilisée est traduite en une
   fonction Lisp, compilée à chaud en instructions de la VM, que l'étage 1 compile à son tour.

**L'interpréteur est l'oracle.** Avec ou sans JIT, un programme donne les mêmes sorties, les mêmes
erreurs (même pile d'appels) et **le même compte d'instructions de la VM** : les tranches de temps,
l'horloge virtuelle des tests et la livraison des interruptions ne dépendent pas du JIT.

## Réglages

| réglage | effet |
|---|---|
| `VM_JIT=0`, `--no-jit` (`lisp`, `st`) | sans JIT (interpréteur seul) |
| `VM_JIT_THRESHOLD=n` | entrées avant compilation d'une région (1 000) |
| `VM_JIT_SYNC=1` | compilation dans le fil de la VM (sinon un fil à part ; tests déterministes) |
| `VM_JIT_STATS=1` | statistiques sur stderr à la fin (régions, échecs, appels natifs, temps de compilation, régions reprises du fichier du code machine et temps de leur installation : `disk`, `disk_us`…) |
| `st --st-jit n`, `ST_JIT_THRESHOLD` (tests) | seuil du JIT des méthodes Smalltalk (10 000 ; 0 = coupé) |
| `st --st-opt n`, `ST_OPT_THRESHOLD` (tests) | optimiseur adaptatif : une méthode traduite entre dans sa file à sa 4 n-ième activation (binaire `st` : 10000 par défaut ; harnais et page : 0 = coupé ; 1 = tout de suite) |

Mise au point : `VM_JIT_DUMP=1` (IR Cranelift de chaque région), `VM_JIT_VERIFY=1` (vérificateur
de Cranelift), `VM_JIT_REGION=n` (taille des régions), `VM_JIT_ROOTS=lo-hi` (seules ces racines),
`VM_JIT_NOCALL`, `VM_JIT_NOHELPER`, `VM_JIT_NOCACHE`, `VM_JIT_NOFUSE` (sans les accès fusionnés), `VM_JIT_OPT=none`. Pour le JIT des méthodes :
`Lisp globalNamed: 'stjit-dump'` (fichier où écrire chaque méthode traduite), `stjit-compiled`,
`stjit-failures`.

## Étage 1 : instructions de la VM

- **Régions** : depuis une entrée chaude (cible d'appel, retour d'appel, cible d'un saut arrière),
  les instructions atteintes sans suivre les appels, 2 000 au plus, prises dans l'ordre des adresses à
  partir de la racine (puis celles d'avant elle) ; une fonction native par région,
  avec une entrée par début de bloc. Un saut hors de la région reprend par le trampoline,
  en conservant la pile et le compte d'instructions.
- **Compte exact** : à l'entrée d'un bloc de n instructions, le compte à rebours de la tranche est
  vérifié puis diminué de n d'un coup ; s'il ne suffit pas, l'interpréteur reprend la main.
- **Checks once per loop iteration** (#759): a block's entry also checks the countdown, stack depth and
  stack room of the blocks reached from it by forward jumps and fall-throughs of the region
  (`Gen::plan_checks`), which are then entered after their own checks. A loop checks once, at its head
  (the target of its back jump). If a check fails, the interpreter resumes at the start of that block,
  so the slice ends or the error is raised at exactly the same instruction. Entries of a region, call
  returns, helper continuations and back jumps always reach the checks; a target needing more than 256
  instructions of countdown or 65,536 cells keeps its own.
- **Gardes** : débordement, division par zéro, adresse hors de la mémoire, décalage invalide… rendent
  la main à l'interpréteur **avant** l'instruction, état exact : c'est lui qui signale l'erreur.
- **Instructions rares** (appels système, terminal, interruptions) : exécutées par l'interpréteur
  sans quitter le code natif (`jit_step`).
- **Fenêtre d'interruption `Sti; Cli`** (après chaque gestionnaire lent de l'interpréteur Smalltalk,
  et dans les méthodes traduites) : une petite fonction Rust (`jit_sti_cli`) dit si la paire n'aurait
  aucun effet que son compte (rien de livrable, ni signal ni notification, pas de touche
  d'interruption, pas de couverture, ni fin de tranche ni de quantum sur elle : `Vm::sti_cli_quiet`) ;
  le code natif ôte alors 2 au compte à rebours et continue, sinon chemin ordinaire. Mêmes points de
  livraison qu'avant.
- **Copies et remplissages courts** (`MemCopy` de moins de 64 octets, `MemFill` de moins de 8 mots :
  rien à facturer ; activations de l'interpréteur Smalltalk) : une petite fonction Rust (`jit_bulk`,
  `Vm::bulk_quiet`) les fait si les opérandes sont valides et que le compte à rebours ne finit pas sur
  elles ; sinon chemin ordinaire (mêmes erreurs). `VM_JIT_NOBULK=1` coupe ce chemin (mesure).
- **Appels** natifs directs entre régions (au plus 200 niveaux, sinon trampoline) ; pile de la VM
  à des décalages connus dans un bloc.
- **Écritures de pile différées** : une valeur empilée reste dans un registre ; elle n'est écrite
  dans la mémoire de la VM qu'avant une sortie (chemin froid de la garde), un saut, une aide ou un
  appel, jamais si elle est dépilée avant (la mémoire au-dessus de `sp` n'est pas observable). Un
  `Load`/`Store` qui viserait une cellule gardée en registre, un `LoadLocal`/`StoreLocal` qui
  désignerait une cellule empilée dans le bloc (jamais pour le code du compilateur Lisp : locaux
  réservés à l'entrée, sous les opérandes) : l'interpréteur fait l'instruction ou le bloc.
- **Compilation en arrière-plan**, par un groupe de fils partagé par toutes les VM du processus ; la
  VM interprète en attendant. Le code compilé est **partagé entre VM** (cache par contenu de la
  région) et **relogeable** quand il vient de code ajouté à l'exécution (une même traduction de
  méthode sert à toutes les VM, à des adresses différentes).
- **Code machine gardé d'un lancement à l'autre** (CLI `st` seulement : `native_cache_open`,
  `native_cache_save`) : `<répertoire des images>/<empreinte>.native`. Le code d'une région n'a
  aucune relocation (les aides sont appelées par des adresses lues dans `JitCtx`, les autres régions
  par la table des entrées) : ses octets sont repris tels quels par `define_function_bytes`, sans
  Cranelift. Une région déjà compilée par un lancement précédent (même clé, instructions comparées en
  entier, comme le cache du processus) sert dès sa sonde. Empreinte : le programme `st`, l'ISA et ses
  options (dont les extensions détectées du processeur), les variables `VM_JIT_*` qui changent le code
  (pas `VM_JIT_STATS`, `VM_JIT_DUMP`, `VM_JIT_SHOWREGION`). Format `VMNAT3` : un en-tête (index des
  régions) vérifié à l'ouverture, ignoré en entier s'il est abîmé ; les données projetées en mémoire
  et vérifiées région par région au moment de servir (une région abîmée est refusée et recompilée) :
  ouvrir un fichier de 45 Mo prend environ 50 µs. 64 Mo de code au plus (les régions du lancement
  d'abord, puis les plus récemment utilisées ; une région sans usage depuis 16 lancements est
  retirée) ; `ST_NO_NATIVE_CACHE=1` : sans. Deux lancements qui écrivent ensemble ne perdent rien :
  chacun relit le fichier et garde les régions de l'autre. Ce fichier est du code exécuté
  (`cache_dir_prepare`, `cache_file_trusted`, `cache_file_write`) :
  - le répertoire des images est créé en 0700, ramené à 0700 s'il est ouvert au groupe ou aux
    autres, et refusé (plus aucun cache) s'il n'appartient pas à l'utilisateur ;
  - un `.native` ou un `.code` qui n'est pas un fichier ordinaire de l'utilisateur, ou que d'autres
    peuvent écrire, n'est jamais lu ;
  - ils sont écrits en 0600, sous un nom temporaire neuf (jamais un lien existant), puis renommés.

  Le format est dans `src/vm/nativefile.rs` (cible cargo-fuzz `native`). Les harnais ne l'ouvrent
  jamais.
- **Niveau de processeur** : par défaut, les régions sont compilées pour les extensions détectées
  du processeur. `VM_JIT_CPU=x86-64|x86-64-v2|x86-64-v3` (`aarch64` sur ARM ; `native` : par défaut)
  les compile pour un niveau nommé : ce code tourne sur toute machine qui a ce niveau, et son fichier
  `.native` (clé à part : elle porte les extensions) peut servir ailleurs. Un niveau inconnu, ou que
  la machine n'a pas, coupe le JIT (dit une fois, avec les niveaux de la machine). Coût mesuré du
  niveau de base contre le code de la machine : nul, aux erreurs de mesure près (le code de la VM
  n'utilise presque aucune extension).
- **Code livré** : les archives de publication emportent `native/<clé>.native`, à côté de `st`,
  prérempli par `st --warm` pour le niveau de base de la cible (`x86-64`, `aarch64`). `st` l'ouvre en
  lecture seule, en plus du cache de l'utilisateur : celui du niveau le plus haut que la machine a
  (`VM_JIT_CPU` s'il est posé). Ses régions servent quand le cache de l'utilisateur ne les a pas ; il
  n'est jamais réécrit (les régions compilées sur place vont dans le cache de l'utilisateur). Il doit
  appartenir à l'utilisateur ou à root, sans droit d'écriture pour d'autres (sinon ignoré, note
  `not trusted`). La clé porte les octets du programme : un autre `st` ne le reprend pas.
- **Préremplissage** : `st --warm` lance d'abord une préparation (runtime compilé et image, sans le
  cache natif : les régions de la construction du noyau ne servent pas aux lancements qui reprennent
  l'image), puis quelques programmes représentatifs embarqués (`WARM_PROGRAMS` : bancs `stcompile`,
  `grammar`, `composite`, `desktop`, `windowmove`), chacun dans un processus, sur `MemFs` et sans
  extensions. Chacun ajoute ses régions au fichier (fusion). Environ 12 s, 585 régions, 45 Mo ;
  le premier lancement d'un programme part ensuite déjà en natif, y compris pour les programmes
  qui ne sont pas dans la liste. `ST_WARM_ONLY=a,b` : seulement ces programmes (tests).
- Le code natif est jeté quand le code de la VM change (redéfinition à chaud, image).
- **Without files** (#585, the bare-metal system): the entries, lookup, merge and aging are in
  `src/vm/nativecache.rs`, compiled wherever the JIT is; `jitdisk.rs` keeps the files. A host
  without files hands the bytes itself: `native_memory_open(salt, shipped, own, collect)` and
  `native_memory_take(max)`. Those bytes carry a key (`native_memory_key`: the program, the ISA,
  its flags and extensions, the target): a cache made for anything else is ignored whole; the
  index and each region are checked as for files. The cache shipped with the bare-metal system is
  made on a host in the **bare-metal target mode** (`set_bare_metal_target()` or
  `VM_JIT_TARGET=bare-metal`: ISA `x86_64` at a named level without AVX, `x86-64-v2` by default or
  `VM_JIT_CPU`; the module of its own; float operations whose result is a NaN leave native code),
  checked against the interpreter like the default (`VM_JIT_TARGET=bare-metal cargo test --test
  jit`, `tests/jitcache.rs`) and against the kernel's own compilation (`set_cache_check`, kernel
  word `cache-check`). The hash in a region's key is `core`'s SipHash on every target. The kernel
  keeps the regions it compiles in an area of the disk outside the file system (`docs/os.md`).

## Étage 2 : méthodes Smalltalk

Une méthode activée 10 000 fois, ou dont une boucle fait 2 500 tours (a back jump counts for four
activations: `stjitLoopWeight`, #763), est traduite en une fonction Lisp :
plus de décodage ni d'aiguillage par bytecode, pile à des places connues, arithmétique des
SmallIntegers et comparaisons en ligne, envois par un cache en ligne avec activation directe et
appel direct du code compilé de l'appelé. Les **contextes restent ceux de l'interpréteur** :
débogueur, exceptions, retours non locaux, processus préemptés et pas à pas sont inchangés. Une
méthode dont le code est trop gros ou inhabituel reste interprétée. Gain ≈ 1,4 à 1,7 fois sur les
calculs longs. Les blocs de la traduction se suivent dans l'ordre du code, chacun gardé par un test
du pc (un local de la fonction : `ip-pc` n'est écrit qu'aux fenêtres d'interruption, aux sorties et
avant les fonctions du runtime qui le lisent) : passer au bloc suivant ou sauter en avant continue
dans le même tour. Une boucle (saut arrière à la fin d'un bloc, régions emboîtées) est une boucle de
la fonction : son saut arrière revient directement à son premier bloc, après une fenêtre
d'interruption (faite seulement si l'instruction `IrqWanted` dit qu'une interruption attend, comme le
sondage d'un point sûr de HotSpot ou V8) ; une boucle faite de séquences, de tests et de
`whileTrue:` emboîtés est traduite en boucle du Lisp sans test du pc, ses temporaires dans des
locaux ; les autres sauts arrière reviennent au début. Un envoi sans argument dont le cache en
ligne désigne un accesseur (`^ivar`) lit le champ sur place.

### Sends and returns: the fast paths (epic #702)

The interpreter and translated code share one pair of fast paths for a send and a return; anything
unusual falls back, before changing any state, to the generic path, which is what ran before.

- **Interpreted send** (`SysRtInterp>>sendFast:s:ctx:code:`, inlined in the `SEND` and `SEND_SPECIAL`
  arms of `run-fast!`): a hit in the global method cache with no collection due (`om-free <=
  om-mark`, so `gc-check!` would do nothing), no profiler and no stepping (the folded invariants
  `inv-no-profiler` and `inv-no-stepping`), then either a method without primitive activated on a
  context taken from the free list while its JIT state counts down, or a quick method (`^self`,
  getter) answered in place. It runs on the registers of `run-fast!` (`p`, `s`, `ctx`, `code`):
  `ip-pc`/`ip-sp` are not written, no `op-table` call. A method found with a primitive goes to
  `send-method!` without a second cache probe.
- **Translated send** (`stjitSendFast:pc:sp:ic:ej:`, inlined at the start of `stjit-send!`): the same
  conditions on the site's inline cache; a method without primitive is activated in place (no
  `ctx-save!`, `ctx-touch!` or `oopAt:`) and a translated callee is called directly, nested; quick
  methods (`^self`, getter, constant, setter of a receiver neither frozen nor watched) are answered
  in place and primitives run as the generic path runs them (`stjit-prim!`).
- **Return** (`SysRtInterp>>returnFast:ctx:`, used by `RETURN_TOP`, `RETURN_SELF`, `BLOCK_RETURN` in
  `run-fast!` and by `stjit-return!` for translated code): a young sender that is not the bottom of
  a run, not a dead optimized version, no stepping; the callee is recycled when `ctx-recyclable?`
  allows it. A translated sender gets `ip-jit` and the JIT trap set, as `stjit-enter!` does.
- **Interrupt window: the `IrqWanted` check.** A fast send or return never opens `Sti; Cli` by
  itself. It tests `Sys interruptWanted` (the `IrqWanted` VM instruction, deterministic), and only
  when an interrupt is pending writes the registers back, opens the window and reloads them. The
  back jump of `run-fast!` does the same when it counts the method's JIT state down (`stjit-loop!` is
  called only when the count ends). `stjit-return!` takes the fast path only when no interrupt is
  pending; otherwise it runs `do-return!`, so the translated caller leaves to the interpreter, which
  delivers the interrupt (without it, a translated caller returned into could run on in native code
  with an interrupt waiting: `TlsStreamTest>>testReaderAndWriterInTwoProcesses` stalled). So a
  recursion made only of sends and returns stays preemptible, interpreted or translated
  (`tests/stl/70-fast-sends.st`, `70-fast-jit-sends.st`).
  In VM code translated by Cranelift, `IrqWanted` itself is in line: `pending & handled` is read
  from the VM (`IrqWords`, `repr(C)`: native code is kept in caches and never reads a struct with the
  Rust layout), and the helper `jit_irq_wanted` is called only when an interrupt key is armed (#761).

Cost of a send and return (VM instructions, loop subtracted; `docs/journal/contextes.md`): full
activation 493 interpreted, 574 translated at threshold 1, quick method 152 and 204. A translated
send still goes through two runtime calls (`stjit-send!`, `stjit-return!`) and a nested call of the
callee, where the interpreter's stays inside `run-fast!`; inlining the fast path into translated code
(through the LIR) is the open lead.

## Étage 3 : optimiseur adaptatif (épique du JIT adaptatif)

Actif par défaut dans le binaire `st` (`--st-opt 10000` ; aucun banc ne ralentit de plus de 1,4 %), coupé dans les harnais (rythme des tests inchangé ; variante de la CI au seuil 1) et dans la page (sans JIT des méthodes). Le runtime compte les activations de chaque traduction (une table à accès direct, `opt-sample!`) ; une
méthode traduite entre à sa 4 n-ième activation (à la première au seuil 1) dans une file que lit un processus Smalltalk (`Optimizer`,
`st/kernel/85-optimizer.st`, priorité 7 ; après 20 ms de travail d'affilée il dort 5 ms, pour que les processus moins prioritaires avancent : `Optimizer class >> budgeted:do:`, #475). Il lit le **profil des envois** de la traduction
(`CompiledMethod>>sendProfile` : classes vues par chaque site) et produit une **version optimisée**,
une CompiledMethod ordinaire vérifiée, **liée** à l'originale hors des dictionnaires de méthodes
(`StructureMirror>>linkOptimized:for:dependencies:`) : les envois qui trouvent l'originale par
recherche exécutent la version, que l'étage 2 traduit à son tour. Optimisations : un site vers une ou
deux classes dont la méthode est courte et simple (sans bloc, sans primitive sauf retour rapide, sans
`super` ni `thisContext`) est **inliné** derrière une garde de classe par classe ; si aucune garde ne
passe, l'envoi normal. Les **blocs littéraux** passés à un itérateur (`do:`, `collect:`, `select:`,
`inject:into:`, `detect:ifNone:`, `keysAndValuesDo:`…) sont inlinés avec lui quand ils ne s'échappent
pas : `value…` devient le corps du bloc, ses variables des cases de la méthode optimisée, un `^` un
retour ; dans l'itérateur, un envoi à `self` qui passe le bloc (`self do: […]` d'`inject:into:`) est
inliné lui aussi. Un bloc qui s'échappe (gardé, passé à un envoi qui reste, rendu) fait abandonner le
site. Gain : 2 à 3,5 fois moins d'instructions par appel d'un itérateur sur une collection de 10
éléments. **Objets temporaires** : un `basicNew` inliné (classe exacte : `Point x:y:`, `new`, l'`Interval`
de `(a to: b) do:`) dont l'objet ne s'échappe pas devient des cases de la version (ses variables
d'instance) ; ses méthodes sont inlinées sans garde. S'il s'échappe (gardé, passé à un envoi qui
reste, rendu, joint à une autre valeur), le site recommence sans ce remplacement. À la garde d'un site
dont la suite garde un tel objet, une autre classe est un **piège** : l'activation se désoptimise à
l'envoi et la version est déliée (le profil, qui voit alors la nouvelle classe, ne refera pas le même
choix). La désoptimisation recrée l'objet (`basicNew`, puis ses variables), une seule fois même s'il
paraît dans plusieurs cadres. Une classe lue dans une globale sert de profil à l'envoi qui la reçoit,
sous une garde. Gain : un constructeur dans une boucle, 5,8 fois moins d'instructions ; `(i to: i + 2)
do:`, 2,8 fois. Bytecodes réservés aux versions optimisées (refusés ailleurs par le
vérificateur) : `TEST_CLASS`, `PUSH_IVAR_OF`, `STORE_IVAR_OF`, `PUSH_CONTEXT`, `INT_ARITH` (un
`SEND_ARITH` dont les opérandes sont des entiers attendus — compteurs, résultats de `size` : même
effet, repli exact compris, mais pas de point de reprise dans la traduction, le repli passant par
l'interpréteur). Aucun de ces bytecodes ne lit la mémoire sans contrôle : une erreur de
l'optimiseur donne un repli lent ou une erreur du runtime, jamais un accès hors d'un objet.

**Invalidation** : installer ou retirer une méthode d'un sélecteur inliné (ou de celui de
l'originale), un changement de forme, un `become:` d'une classe ou d'une méthode défont le lien. Les
activations en cours se **désoptimisent** (`Deoptimizer`) : au retour d'un envoi (le runtime piège la
version défaite et lit sa carte, `DeoptMap`), au contrôle d'un saut arrière, ou par le parcours de la
pile (`Deoptimizer class>>deoptimizeChainFrom:`). La désoptimisation reconstruit les activations des
méthodes d'origine (la méthode, les méthodes inlinées, les blocs inlinés et leurs fermetures), chaque
cadre vérifié par la primitive
`StructureMirror>>deoptimize:above:frames:`. `Optimizer stats`, `Optimizer optimize: uneMéthode`,
`Optimizer versionOf:` (sans lier), `Optimizer stop`.

**Outils** : `Smalltalk optimizer` rend un rapport (`OptimizerReport` : versions vivantes et leurs
méthodes, liens faits, invalidations, désoptimisations, méthodes mises en file, comptes de
l'optimiseur). Le débogueur désoptimise la pile qu'il montre : il ne voit que des méthodes d'origine,
et pas à pas comme redémarrage s'y font. Le profileur attribue un échantillon pris dans une version
optimisée aux méthodes d'origine, inlinées comprises (table de la carte : pc optimisé → portée et pc
d'origine, chaîne des portées). **Mémoire du code** : les traductions ne sont jamais rendues, donc une
méthode (classe et sélecteur, redéfinitions comprises) n'est optimisée que 4 fois
(`Optimizer maxOptimizations`) ; ensuite `Optimizer isExhausted:` répond vrai et elle reste à l'étage 2.
Couper l'optimiseur : `st --st-opt 0`, `BENCH_ST_OPT=0` pour les bancs, ou `Optimizer stop`. Une version liée est traduite par l'étage 2 dès sa première entrée (une méthode neuve attendrait sinon le seuil du JIT, interprétée).

**Primitives d'accélération** : gardées. Le banc `bench/realtime/fallbacks.st` compare chaque
primitive dont le repli fait le même calcul à ce repli seul, chauffé puis optimisé. Les replis sont
des boucles sur des octets ou des chiffres, sans envoi à inliner : l'optimiseur n'y gagne presque
rien, et ils coûtent de 1,2 à 50 fois les instructions de la primitive (`printString:` d'un grand
entier : +20 % ; d'un petit entier : ×25 ; `hexToBytes`, `primCommonSuffix:`, `primSpan:…` : ×20 à
×50). Aucune ne tient sous le seuil des bancs (3 %). Une primitive longue reste bornée par sa taille :
au-delà, elle échoue et le repli fait le travail par appels bornés.

**Démarrage à chaud et outil.** Avant l'écriture d'une image (préservée ou celle du binaire), les
méthodes optimisées sont notées avec leurs profils d'envois ; au démarrage, l'optimiseur les
réoptimise en tâche de fond d'après ces profils (`Optimizer rememberForImage`, `warmStart`,
`reoptimizeRemembered`). L'outil « Optimiseur » du bureau (catégorie Développement) montre les
versions liées (gardes, arbre des portées inlinées), les versions défaites et leur cause, les refus
avec leur raison (`Optimizer events`) ; le Browser marque « (optimisée) » une méthode liée. Sous
chaque version liée, ce qu'elle doit aux optimisations décrites plus bas (`OptimizerEvent>>shape`) :

    FB>>fillChars:n:
      gardes d'entrée :  t TypedArray
      gardes sur une valeur : 1 site(s)

puis le décompte des raisons de l'optimiseur, de la plus fréquente à la moins fréquente
(`Optimizer reasons` : sites inlinés, refus par cause, `#entryGuard`, `#customBody`, `#factSite`…).

**Gardes d'entrée.** Self, ou un argument (jamais réaffecté), qui est le receveur de sites de la
racine n'ayant vu qu'une seule et même classe, sur au moins deux sites ou un site dans une boucle,
est gardé une fois en tête de la version. Ses sites, et ceux des appelées inlinées où il passe en
argument, sont alors inlinés sans garde. Si la garde échoue, la version est déliée et l'activation
reprend l'originale au début ; la version suivante voit les deux classes au profil et garde chaque
site. Les lectures et écritures de champs restent vérifiées à l'exécution. Compté dans
`Optimizer reasons` sous `#entryGuard`.

**Corps par classe de self.** Une méthode dont un envoi à self, dans une boucle, a vu de deux à
trois classes (méthode héritée par plusieurs classes concrètes) a, dans la même version, un corps
par classe. Self y est de cette classe, et ses envois sont inlinés sans garde. Le corps ordinaire
sert à toute autre classe et aux envois à `super`. Une garde par classe en tête choisit le corps ;
rien ne change dans le runtime (une seule version liée). Si le tout dépasse la taille d'une version,
elle est refaite sans eux (`#customTooBig`). Compté sous `#customBody`. Exemple mesuré : `total`,
héritée par trois classes, qui envoie `self itemAt: i` à chaque tour, passe de 59 900 à 44 870
instructions par appel.

**Garde sur une valeur.** Une appelée trop grande pour l'inlining ordinaire (jusqu'à 120 octets),
sans boucle ni bloc, qui compare par `==` une seule variable d'instance de self à des symboles
littéraux (au plus trois : une stratégie de représentation, comme `kind` d'un `TypedArray`), est
inlinée une fois par valeur. Une garde sur la valeur (`PUSH_IVAR_OF`, `==`) choisit la copie ; aucune
valeur connue : l'envoi ordinaire. Dans chaque copie, la variable est une constante : les tests sont
pliés et le code mort n'est pas émis. La connaissance tombe au premier envoi ou à la première
écriture. La garde est faite à chaque passage : une bascule de représentation pendant une boucle
est vue au tour suivant, sans invalidation. Un littéral passé en argument rend sa case de classe
connue (ses envois dans l'appelée, sans garde). Exemple mesuré : remplir un `TypedArray` de
caractères coûte 1,36 fois une `String` (2,84 fois avant).

**Types prouvés par les faits.** Avec des faits de type installés (`TypeSpeculation install:`),
un site non prouvé autrement dont le receveur n'a, d'après les faits, qu'une classe possible (une
référence à une classe sans sous-classe : ni nil, ni protocole, ni métaclasse, ni `Boolean`)
est inliné **sans garde**. Les faits supposent un monde clos : la version porte la dépendance
`#'*facts*'`, que le runtime défait à toute installation ou tout retrait d'une méthode. Les faits
se savent alors périmés (`TypeSpeculation isFresh`, une version témoin défaite de la même façon) et
ne prouvent plus rien jusqu'au prochain `install:` ; les autres sites typés restent derrière leurs
gardes. Raison comptée : `#factSite`.

**Raisons comptées.** `Optimizer reasons` rend, du plus fréquent au moins fréquent, les raisons
notées à chaque optimisation essayée : un compte par site du profil, `#inlined` ou la raison qui
l'a laissé en envoi (`#megamorphic`, `#tooManyClasses`, `#coldSite` : jamais exécuté, `#noMethod`, appelée refusée :
`#calleePrimitive`, `#calleeTooBig`, `#calleeHasBlocks`, `#calleeSuper`…, abandon pendant
l'émission : `#codeTooBig`, `#tooDeep`, `#objectEscapes`, `#closureToRefused`…), et pour une
méthode refusée entière `#method…` (`#methodNoSelector` : un do-it), `#noProfile`, `#noSends`. `Optimizer resetReasons` les
remet à zéro. Banc des boucles typiques : `bench/realtime/optimizer.st` (temps, instructions par
tour, raisons ; à comparer avec `--st-opt 0`).

## IR SSA des méthodes (épique #437)

L'épique #437 remplace, pas à pas, le texte Lisp des traductions par une IR SSA en Smalltalk
(`st/kernel/85-optimizerssa.st`). Cette IR est connue de la VM, abaissée directement en code natif et
gardée dans l'image.

**Étape 0** : format, vérificateur, interpréteur de référence. Rien ne s'en sert encore hors des tests.
- `SsaMethod` : un `ByteArray` (blocs de base à paramètres, une valeur typée par instruction), ses
  littéraux, sa table de désoptimisation et la méthode d'origine.
- Types des valeurs : objet, entier brut, booléen de condition.
- Opérations au niveau objet : envoi, garde de classe ou d'entier, champ, arithmétique entière qui
  désoptimise au débordement, sauts, retour. Le format est décrit en tête du fichier.
- `SsaVerifier` est le juge, et une IR refusée l'est par une `SsaError` :
  - la SSA est bien formée et les valeurs bien typées ;
  - chaque lecture de champ est dominée par une garde de classe qui le couvre, chaque entier brut par
    une garde d'entier ;
  - les états de désoptimisation sont complets : cadres `#(méthode pc receveur cases pile)` dont les
    valeurs sont définies au point, avec la profondeur de pile calculée par le vérificateur des
    bytecodes.
- `SsaInterpreter` est l'oracle des abaissements. `SsaMethod>>link` lie à la place de la méthode
  d'origine une méthode tremplin, comme une version optimisée. Elle passe son activation à
  l'interpréteur, et une désoptimisation la remplace en place par les cadres d'origine
  (`Optimizer mirror deoptimize:above:frames:`).
- `SsaBuilder` écrit une IR, et `SsaMethod>>disassembly` la rend lisible.
- Tests : `tests/sunit/optimizerssa.st`. Cible de fuzz : `ir`.

**Étape 2, traduction** : `SsaTranslator translate: uneMéthode` traduit les bytecodes de n'importe
quelle méthode, ou méthode de bloc, sans profil.
- Les temporaires deviennent des valeurs SSA passées en paramètres d'un bloc à l'autre. Une case
  partagée avec un bloc reste dans l'activation (`LOADSLOT`/`STORESLOT`).
- Chaque envoi a un état de désoptimisation « pendant l'envoi » : -1 au sommet de la pile désigne la
  valeur qu'il rend.
- Un saut conditionnel teste un booléen, et désoptimise au saut sinon (le `mustBeBoolean` de
  l'origine).
- Toutes les méthodes du noyau se traduisent en une IR acceptée par le vérificateur, sauf celles qui
  utilisent `thisContext`.
- Le tremplin crée les fermetures des blocs littéraux (`PUSH_BLOCK`) et les range dans ses
  temporaires : une par littéral, seule leur identité diffère de l'origine.

**Étape 2, abaissement** : `uneIR lowered` produit une méthode optimisée, liée à l'originale par
`uneIR linkLowered` comme une version de l'optimiseur. L'interpréteur, le JIT de l'étage 2 et la page web
l'exécutent sans rien de nouveau.
- Constantes, receveur et arguments sont repoussés à chaque usage. Les autres valeurs ont une case,
  attribuée par balayage linéaire sur la vivacité ; les cases de l'origine restent à leur place pour
  les blocs.
- Une valeur lue une seule fois, par la première poussée de l'instruction suivante, reste sur la pile.
- Un saut copie ses arguments dans les paramètres par la pile (copie parallèle).
- Une garde devient `TEST_CLASS` puis `JUMP_TRUE`, avec `PUSH_CONTEXT`, `PUSH_LIT point`,
  `SEND #deoptimize:` à l'échec. Chaque envoi note son point de reprise dans la `DeoptMap`.
- Les blocs sont disposés en ordre postfixe inverse : seules les boucles sautent en arrière, comme
  dans le code du compilateur (le JIT de l'étage 2 prend tout saut arrière pour une boucle).
- Le constructeur retire les paramètres triviaux (un paramètre qui reçoit partout la même valeur).
- Les classes de l'IR ne sont pas dans le modèle des conteneurs (`World hostOnlyFileNames`).

**Étape 1** : l'optimiseur produit de l'IR. `SsaTranslator translateVersionOf: uneMéthode` rend l'IR
de la version que l'optimiseur en ferait, avec ses dépendances (nil s'il n'en fait pas).
- L'optimiseur garde son émission de bytecodes optimisés. Sa version est traduite en IR : ses
  `DeoptPoint` deviennent les états de l'IR.
  - `TEST_CLASS` suivi d'un saut devient `ISCLASS` puis `BRANCH`, sans booléen en objet.
  - `PUSH_IVAR_OF` et `STORE_IVAR_OF` deviennent `FIELD` et `SETFIELD`, `INT_ARITH` un envoi.
  - `==` (scellé) devient `IDENT`.
  - `PUSH_CONTEXT` suivi d'une désoptimisation devient `DEOPT`. Le piège `#deoptimizeUncommon`
    devient `DEOPTUNCOMMON`, qui délie la version avant de reprendre dans l'originale.
- `SsaMethod>>layout` : la méthode dont l'IR a la disposition des cases et les blocs littéraux (ici, la
  version). Les cadres des états et la liaison restent ceux de la méthode d'origine
  (`SsaMethod>>method`).
- Références d'état nouvelles (`SsaRef`) :
  - `#(#aslot k)` : case de l'activation, partagée avec un bloc ;
  - `#(#object id classe refs)` : objet remplacé par des cases, recréé à la reprise ;
  - `#(#closure méthodeDeBloc n)` : fermeture recréée ;
  - un sixième élément de cadre : l'indice du cadre englobant d'un bloc.
- Le vérificateur tient une garde par arête : un `BRANCH` sur `ISCLASS` garde la valeur dans son
  bloc vrai, s'il n'a pas d'autre prédécesseur.
- L'optimiseur note un point à chaque saut conditionnel de l'origine qui n'en avait pas (pas déjà
  derrière un envoi). C'est l'état de `TOBOOL`, et aussi la reprise d'une activation arrêtée dans
  `mustBeBoolean`.
- Refus : une lecture de champ d'un site que l'optimiseur a prouvé sans garde (`PUSH_IVAR_OF` vérifie
  à l'exécution, l'IR veut une garde qui domine).

**Étape 3** : de l'IR au code de la VM, sans texte Lisp. La version abaissée porte, dans sa table des
points (`DeoptMap>>ssaMethod`, cinquième champ), la `SsaMethod` dont elle vient : les octets de l'IR
vérifiée et leur placement (`SsaPlacement`), calculé à l'abaissement.
- La primitive de liaison (`linkOptimized:`, miroir racine) la traduit (`SysRtJit ssaTranslate:opt:`)
  directement en LIR (`SysRtLir`, voir plus bas) : elle devient la traduction de la
  version (`jitState`). Aucune primitive nouvelle, le runtime reste seul à écrire `jitState`, et une
  méthode quelconque qui porterait une telle table n'y gagne rien.
- Avant d'émettre, le runtime vérifie tout ce qu'il va lire (`isSsaOk:opt:`) : formes et tailles des
  tableaux, chaque indice qui deviendrait une adresse (case dans le cadre de la version, littéral de
  la version, argument, variable d'instance du receveur), en-tête, longueur et opérandes de chaque
  instruction des octets de l'IR, numérotation des valeurs. Une `SsaMethod` refusée laisse la
  traduction ordinaire des bytecodes de la version.
- Le placement dit pour chaque valeur sa case (ou aucune), sa valeur de base et son expression
  (local, `self`, argument, littéral) ; pour chaque bloc son pc, ses vivants à l'entrée, son segment,
  s'il est émis ou sauté (relais), ses boucles et ses paramètres ; pour chaque instruction le pc où
  commence son code, la valeur en sommet de pile, sa reprise et ses vivants ; les entrées et les
  chemins rapides des envois.
- Les valeurs SSA sont des locaux, dans la représentation de la version (objets, entiers étiquetés,
  `true`/`false`).
  - Les opérations sur les entiers ont leur chemin rapide (`+?`, `-?`, `*?`, comparaisons).
  - Avant un envoi (`stjit-send!`, cache en ligne sauf pour `super`), les valeurs vivantes après lui
    sont rangées dans leurs cases de la version.
- Ce que la traduction ne fait pas elle-même lui fait rendre la main (`return 0`) au pc où commence
  le code de l'instruction, et l'interpréteur la refait :
  - garde qui échoue, débordement, booléen attendu ;
  - objet gelé ou surveillé à l'écriture ;
  - fermeture, contexte englobant, retour non local ;
  - désoptimisation.
- On entre au début d'un bloc et à la reprise d'un envoi, en relisant les cases.
- `LOOPCHECK` porte un état : l'interruption est livrée sur place (`sti`, `cli`), et la suite continue
  si l'activation et les objets n'ont pas bougé.
- Répartition : une boucle `while` sur le numéro de segment. Chaque boucle de la méthode (de la tête au
  dernier bloc qui y revient, contigus dans l'ordre des octets) a son propre `while` sur l'intervalle
  de ses segments.
- Mise au point : `LispEnvironment runtime swapGlobal: 'stjit-dump' with: 1` fait écrire par le runtime
  le texte de chaque traduction sur la sortie standard. Aucune autre partie du JIT n'écrit de texte
  (étape 6).
- L'abaissement par l'IR (ouvert par défaut depuis #441 ; `Optimizer lowersThroughIr: false` le coupe) se
  fait en deux temps, car sa traduction coûte de l'ordre de 0,2 s par méthode (#440). À sa première entrée
  dans la file, une méthode reçoit la version de l'optimiseur sans l'IR. Si cette version reste
  chaude, le runtime la remet dans la file après 8 × `opt-countdown` de ses activations (environ
  320 000 aux seuils du binaire : la traduction, environ 150 millions d'instructions, doit s'amortir). Elle est alors abaissée (`Optimizer class >> lowered:dependencies:`) et
  liée à sa place (compte `#relowered`). Un appel direct d'`Optimizer optimize:` abaisse tout de
  suite. Une IR refusée, par le juge ou par le runtime, laisse la version telle quelle (raison
  `#irRefused`).
  La version abaissée reçoit sa propre association de validité (`Optimizer class >> renewValidityIn:`).
  La traduction reprend les littéraux de la version de l'optimiseur, et la lier à la place de
  celle-ci passe l'association de l'ancienne à false (`opt-unlink-at!`). Partagée, elle rendait la
  nouvelle version invalide dès sa liaison (#441).

**Étape 2c** : les méthodes que l'étage 2 ne traduit pas. Une méthode sans boucle de plus de 400
octets (#427) reste à l'interpréteur. Quand l'optimiseur tourne, le runtime la met dans sa file une
fois, au seuil du JIT. Sans profil, l'optimiseur n'a rien à y inliner : il la traduit par l'IR telle
quelle (`Optimizer class >> plainLowered:`, jusqu'à 600 octets), la vérifie, l'abaisse et la lie comme
une version. Le runtime traduit alors sa `SsaMethod`. Compté dans `Optimizer stats` (`#plain`) et
noté comme événement `#plain`.

**Étape 4** : la page. L'IR n'a pas d'abaissement à elle vers WebAssembly : le runtime en tire du code
de la VM, que compile le JIT de la cible, Cranelift en natif, le JIT WASM dans la page et sous Node.
Aucun code Rust ne connaît le modèle objet. La suite de l'IR passe sous Node (job `wasm` de la CI). La
page garde le JIT des méthodes et l'optimiseur coupés. Mesure sous Node, parseur de MetaGrammar : 1,95 s
sans JIT des méthodes, 2,26 s avec, 2,17 s avec l'optimiseur et l'IR.

**Étape 5** : l'IR dans l'image. Avant l'écriture d'une image, `Optimizer rememberForImage` (ou
`remember:` pour quelques méthodes) garde pour chaque méthode liée ses profils, et la version abaissée
par l'IR quand elle en porte une, avec le contrat de l'image. Au démarrage, `reoptimizeRemembered`
lie cette version telle quelle (`relinkRemembered:`), sans profiler ni optimiser, si toutes ces
conditions tiennent :
- sa `SsaMethod` est celle de la méthode ;
- elle vient du même contrat ;
- les méthodes inlinées sont encore installées ;
- le juge (`SsaVerifier`) l'accepte : une IR de l'image n'est pas fiable, et le runtime la vérifie
  encore à la liaison.

Sinon la méthode est réoptimisée d'après ses profils (raisons `#imageIrStale`, `#imageIrRefused`).
Compté dans `#relinked`, événement `#image`. Trois versions liées depuis l'image coûtent 125 millions
d'instructions, contre 329 pour les réoptimiser.

**Étape 6** : plus de texte. Le JIT des méthodes n'appelle aucun compilateur Lisp. Ses traductions,
celles des bytecodes comme celles de l'IR, sont écrites en LIR (épique #455, section suivante). Le texte VM écrit en Smalltalk depuis l'IR (`SsaVmText`) est retiré : il n'en reste que
le calcul de la forme de la traduction (`SsaPlan`), rangée dans le placement.

**Étape 7** : outils. Le Browser montre l'IR d'une méthode (menu Optimiseur, « Version abaissée
(IR) », `Optimizer irTextOf:`) : celle de sa version liée si elle a été abaissée par l'IR, sinon sa
traduction, ou la raison du refus. L'outil Optimiseur range les versions `#plain` et `#image` avec les
versions liées, avec leur note et la taille de leur IR. Cible de fuzz `irlink` : une IR forgée glissée
dans une version abaissée, liée ; le runtime la refuse, ou sa traduction donne le résultat de la méthode.

## Passes de l'IR SSA (épique #467)

Entre la vérification et l'abaissement d'une version, `SsaOptimizer` transforme l'IR
(`st/kernel/85-optimizerssa.st`, `Optimizer class >> lowered:dependencies:`). Le juge (`SsaVerifier`)
revérifie le résultat. Une passe qui échoue, ou une IR refusée, rend l'IR d'entrée (raison
`#irOptRefused`). `Optimizer optimizesIr: false` coupe les passes ; `SsaOptimizer optimize: ssa passes:
#(…)` en choisit.

Passes (`SsaOptimizer class >> passes`) :
- `fold` : pliage et propagation des constantes, branches connues, fusion des blocs, code mort.
  - Les envois de `+ - * < > <= >= = ~=` sur deux constantes se plient : leurs méthodes sont scellées.
  - `bitAnd: bitOr: bitXor: \\ // rem: quo: bitShift: min: max:` se plient aussi (#465), mais la version
    dépend alors du sélecteur et se délie si une méthode de ce nom est installée.
  - Pas de pliage d'une division par zéro ni d'un décalage de plus de 64.
- `promoteInts` : un envoi arithmétique dont le profil n'a vu que des SmallInteger devient une
  opération entière (`iadd`…) gardée. Un paramètre de boucle reste brut d'un tour à l'autre (#464).
- `indexArrays` : `size`, `at:`, `at:put:` (et `basic…`) envoyés à un Array deviennent des accès
  directs (`isize`, `iat`, `iatput`) derrière un test de classe (#473). Quand le profil du site n'a vu
  que des Array, l'autre classe devient une sortie rare au lieu d'un envoi (#474).
- `inlineAllocations` : `new` ou `basicNew` envoyé à une classe que la garde de sa métaclasse fixe
  devient `new` dans l'IR (#476). Le code natif prend l'objet dans l'eden et le remplit de nil ; quand
  la forme a changé ou que l'eden est plein, il reprend l'envoi dans les bytecodes. Le bloc de l'envoi
  pour une autre classe devient une sortie rare si le profil n'y a vu que celle-ci, et la classe du
  résultat est alors connue (ses tests de classe se plient).
- `hoistInvariants` : sortie des boucles des lectures et calculs invariants (#462).
- `numberValues` : valeurs communes sur l'arbre des dominateurs. Une lecture de la mémoire n'est
  partagée que dans un même bloc, et jusqu'au premier envoi.
- `narrowRanges` : intervalles des entiers et faits entre valeurs (`a < b`) ; une branche décidée
  devient un saut (#463, raison `#rangeBranch`).

À l'abaissement, les envois des sélecteurs spéciaux (`at:`, `size`…) ont un chemin en ligne qui suit le
cache du site, et un accesseur envoyé à self est inliné sans garde de classe.

Une méthode récursive que l'optimiseur refuse (rien à inliner, comme `fib`) passe par l'IR avec ses
passes quand elles y mettent des opérations entières (`Optimizer class >> intLowered:`, #470, compté
`#intLowered`). Un receveur qui n'est pas un SmallInteger désoptimise.

Mesures (`bench/realtime/irlowering.st`, millions d'instructions de la VM). Colonnes : avant l'épique
#467 ; avec les passes à la fin de #467 ; avec les passes après l'épique #480 ; sans les passes après
l'épique #480 :

| | avant #467 | passes (#467) | passes (#480) | sans passes |
|---|---|---|---|---|
| `sum:n:` (boucle, `dot:` inliné) | 46,5 | 22,8 | 22,8 | 51,6 |
| `pts:` (allocations) | 782,7 | 775,5 | 669,0 | 778,9 |
| `inj:` (`inject:into:`) | 264,3 | 50,4 | 47,1 | 55,2 |
| fib 24 | pas de version | 109,8 | 108,9 | 113,5 (JIT seul) |

Le gain d'`inj:` vient surtout des envois spéciaux en ligne, qui servent aussi sans les passes. Celui
de `pts:` vient de l'allocation en ligne (#476).

Un appel de natif à natif coûte encore environ 725 instructions (#477) : environ 15 % pour l'envoi et
l'activation, 11 % pour le retour, 13 % pour le code natif (`perf`, fib). Le réduire nettement demande un
appel direct, sans repasser par `stjit-send!`.

## LIR : IR de bas niveau du JIT des méthodes (épique #455)

Les deux étages du JIT des méthodes écrivent la même représentation, la LIR (`SysRtLir`,
`st/kernel/99-xsystemzruntime.st`) :
- l'étage 2, celui des bytecodes (`SysRtJit slEmit:len:`) ;
- l'étage 1, celui de l'IR SSA d'une version abaissée (`SysRtJit ssaEmit:`).

Il n'y a plus de texte intermédiaire. Le module `SysRtAsm` (texte Lisp lu, plié puis assemblé) est retiré.

- **Format** : une instruction est `[op + 256n][dst ou -1][opérandes…]`. Un opérande est un registre
  (`k << 2`), un immédiat (`(v << 2) + 1`, 62 bits), une globale (adresse de sa cellule, `+ 2`) ou une
  étiquette (`+ 3`). Opcodes : `mov load loadb store storeb setg call ret jump brt brf label sti cli
  irq`, les opérations binaires et comparaisons, `neg not`, `addo subo mulo` (saut au débordement),
  `konst` (mot brut). La liste est dans `SysRtLir`, dans un ordre fixe, celui des octets des tests et
  du fuzz.
- **Registres** : un registre écrit une fois et lu une fois, dans l'ordre de la pile, reste sur la pile
  de la VM ; les autres prennent une case du cadre. Un registre déclaré local (`lir-local!`) a toujours
  sa case. Les opérandes se calculent dans l'ordre des opérandes : une feuille calculée avant un
  temporaire est copiée (`lpre:`). Une violation rétrograde le registre fautif et relance la passe.
- **Vérification** : `lir-verify` contrôle les opérandes, les étiquettes, les registres définis avant
  usage et les noms connus (fonctions du runtime avec leur arité, globales). La voie 3
  (`ST_JIT_EMIT=3`, job `jit`) vérifie chaque LIR ; si une LIR est refusée, elle l'écrit puis s'arrête.
  Hors voie 3, une LIR refusée laisse la méthode à l'interpréteur (`stjit-asm-refused`).
- **Étage 2** : chaque bloc et chaque point de reprise a son étiquette. Un saut avant est un `jump`.
  A back jump opens the interrupt window; it stores `ip-pc` and `ip-sp` only when an interrupt is
  pending. An integer `+` or `-` writes its result straight to the register of its cell, and an
  overflow branches straight to the send (#760). Le cache de la pile garde une valeur
  poussée comme opérande jusqu'à ce qu'elle soit rangée. Dans une méthode à boucle, les temporaires
  chauds sont en registre, écrits aussi en mémoire et relus après chaque envoi.
- **Inline parts of sends and returns (#756)**: a send whose site has an inline cache tests the cache
  inline: a pointer receiver of the cached class, the entry, the epoch. On a hit:
  - without argument, `^self` or a getter is answered in place (no profiler, no stepping, no forwarded
    object);
  - anything else calls `stjit-send-hit!` (three arguments), which does not test the cache again: it
    activates a translated callee (or one still counting down) and calls its translation, runs a
    primitive, or stores for a setter. It answers 2 when it cannot (a collection due, an interpreted
    callee, no free context, a constant...), and the site then calls `stjit-send!`, as on a miss.
  Super sends and the sends of arithmetic fallbacks call `stjit-send!` directly.
  Each translation has one return tail: with no interrupt pending and a translated sender, it does
  what `returnFast:ctx:` does inline; otherwise it calls `stjit-return!`.
- **Writing LIR in the generator's stack order**: a temporary read twice, or an operand left on the
  stack after one that is not (a global, a local), breaks the stack order; the generator then puts
  that register in a local and starts the whole pass again, once per register. Use a declared local
  (`RV`...) in such places: `bench/realtime/jitcost.st` shows the difference.
- **Étage 1** : les valeurs SSA sont en registre. Elles sont écrites dans le contexte, d'après les
  cartes, aux sorties, avant un envoi et quand une interruption est vraiment livrée. Après un point sûr,
  une collecte qui a déplacé des objets les fait relire de leurs cases (`ssaReload:live:`) sans quitter
  la traduction.
- **Mise au point** : `stjit-dump` écrit le désassemblage (`lir-text`). La suite `tests/sunit/lir.st`
  donne la LIR en octets, et la cible de fuzz `lir` fait de même avec des octets aléatoires.

Mesures (`bench/realtime/jitcost.st`, `--st-jit 1 --st-opt 0`) : le coût du lancement passe de 179,6
à 58,5 millions d'instructions, et le code ajouté de 224 246 à 142 342 instructions. Pour une version
abaissée liée, la traduction coûte de 38 à 44 % d'instructions en moins qu'avec le texte, et son code
est de 13 à 20 % plus court.

## Plateformes

| plateforme | statut | vérifié par |
|---|---|---|
| Linux x86_64 | principal | suite complète, en local et en CI |
| Linux aarch64 | code natif exécuté | job `jit` de la CI (`ubuntu-24.04-arm`) ; en local sous `qemu-aarch64` (ci-dessous) |
| macOS arm64 | code natif exécuté | job `jit` de la CI (`macos-latest`) |

Le JIT ne contient rien de propre à une architecture : `cranelift-native` choisit l'ISA de l'hôte,
la convention d'appel est celle de l'ISA, et `cranelift-jit` gère la mémoire exécutable (W^X par
`mprotect`) et la cohérence du cache d'instructions entre cœurs (la compilation a lieu dans un autre
fil que l'exécution). Les accès à la mémoire de la VM sont faits sans hypothèse d'alignement.

**Portabilité vérifiée partout** : `tests/jit.rs` compile chaque région des programmes de
`tests/lang` et de tout le runtime Smalltalk pour **aarch64** et x86_64 (`vm::vm::jit::cross_compile`,
vérificateur de Cranelift actif), sans l'exécuter : une instruction d'IR qu'un backend ne sait pas
abaisser échoue sur n'importe quelle machine. Le backend aarch64 n'est activé que pour les tests
(dépendance de développement) : les binaires n'embarquent que celui de leur hôte.

**Exécuter les tests aarch64 sous émulation** (Linux x86_64 ; paquets `qemu-user`,
`gcc-aarch64-linux-gnu`, `libc6-dev-arm64-cross`, cible `rustup target add aarch64-unknown-linux-gnu`) :

```sh
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER=aarch64-linux-gnu-gcc
export CC_aarch64_unknown_linux_gnu=aarch64-linux-gnu-gcc AR_aarch64_unknown_linux_gnu=aarch64-linux-gnu-ar
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_RUNNER="qemu-aarch64 -L /usr/aarch64-linux-gnu"
cargo test --release --target aarch64-unknown-linux-gnu --test jit --test executor --test vmchildren
VM_JIT=1 VM_JIT_SYNC=1 VM_JIT_THRESHOLD=2 cargo test --release --target aarch64-unknown-linux-gnu --test lang --test programs
ST_JIT_THRESHOLD=1 cargo test --release --target aarch64-unknown-linux-gnu --test smalltalk smalltalk_programs
```

Sous émulation, les tests qui lancent un binaire du projet (`tests/golden.rs`, `tests/bootstrap.rs`…)
échouent sans binfmt pour aarch64, et lancer un programme absent y rend 127 au lieu d'une erreur
`ENOENT` (deux tests de `src/fs.rs`) : ce sont des limites de l'émulateur, pas du JIT.

## Tests

- `tests/jit.rs` : chaque programme de `tests/lang` sous le JIT à seuil 1 et 3, et avec de petites
  régions (sorties partout), comparé à l'interpréteur (journal des sorties, erreur, instructions,
  `sp`, `ip`) ; erreurs et comptes exacts ; tranches de temps et interruptions ; code redéfini à
  chaud ; code ajouté partagé entre VM ; portabilité aarch64 et x86_64.
- `tests/executor.rs`, `tests/vmchildren.rs` : tranches rendues et VM enfants, interprétées et sous
  le JIT, mêmes résultats.
- La suite Smalltalk tourne avec le JIT par défaut ; la CI la rejoue avec `ST_JIT_THRESHOLD=1`
  (presque toutes les méthodes traduites) et les programmes Lisp avec `VM_JIT_SYNC=1
  VM_JIT_THRESHOLD=2` (presque tout en natif).

## Limites

- Native profiles of short runs mislead (#764): `perf record` at the usual
  `perf_event_max_sample_rate` of 1,000 gives about 600 samples, mostly startup and the SHA-256 of the
  image; callgrind is exact only with `VM_JIT=0`. For a loop, compare `perf stat -e instructions:u` at
  two lengths.
- La compilation coûte cher (≈ 26 µs par instruction de la VM) : d'où les seuils et le fil à part ;
  sur une machine saturée, un seuil bas ralentit les programmes courts.
- Les bancs (`bench/check.sh`) comptent les instructions par l'interpréteur pas à pas : ils ne
  mesurent pas le JIT (les mesures en temps réel sont dans [`docs/journal/jit.md`](journal/jit.md)).
- Un seul fil exécute une VM ; plusieurs VM (conteneurs) tournent en parallèle sur le groupe de
  fils du processus.
