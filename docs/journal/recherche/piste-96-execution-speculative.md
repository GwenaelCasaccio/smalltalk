# Piste 2 : exécution spéculative, chaque action dans un monde jetable (#96)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Worlds (ECOOP 2011) | Spéculation au niveau du langage, dans Smalltalk : un monde enfant, `commit` ou abandon. **Le plus proche.** | Seuls les effets passés par les mondes ; primitives, interface et entrées-sorties non couvertes. |
| Speculator (Nightingale, Chen, Flinn, SOSP 2005), xsyncfs (OSDI 2006) | Point de reprise du processus, exécution sur un résultat prédit ; toute sortie externe retenue jusqu'à confirmation. Définit quand un effet devient externe. | Grain du processus ; pas de différence d'objets ; pas de décision humaine. |
| TxOS (Porter et al., SOSP 2009) | Transactions sur les appels système (copies privées des objets du noyau) ; installation transactionnelle d'OpenSSH. | Rien sur le tas d'un langage ; une partie du réseau exclue. |
| STM de Haskell (Harris et al., PPoPP 2005) ; STM pour Smalltalk (Renggli, Nierstrasz, ICDL 2007) | E/S refusées par les types ; STM par réflexion. | Mémoire seulement ; concurrence, pas exploration ; pas de différence présentée. |
| Edit Transactions (*Programming* 2017) | Changements de code testés à part avant application (Squeak). | Surtout le code ; l'état n'est pas copié en entier. |
| Flashback (USENIX ATC 2004), SnowFlock (EuroSys 2009) | Processus fantômes pour revenir en arrière ; « VM fork » en copie à l'écriture en moins d'une seconde. | Débogage ou parallélisme ; ni différence ni validation. |
| Undo for Operators (Brown, Patterson, USENIX ATC 2003), Time Warp OS (SOSP 1987) | Rembobiner, réparer, rejouer ; un effet externe vu ne se reprend pas, il se compense (anti-messages). | Un service ou la simulation. |
| A fork() in the road (HotOS 2019) | Critique de `fork` et de la copie à l'écriture comme abstraction du système. | Argument pour copier au niveau de la VM. |
| Babylonian Programming (*Programming* 2019), Variolite (CHI 2017) | Exploration et variantes du code. | N'isolent pas l'état du système. |

## Ce qui est déjà couvert

- Spéculer dans un monde isolé puis valider ou jeter : Worlds, Speculator, TxOS, Flashback, Edit Transactions.
- Le traitement des effets externes est cartographié : tamponner (Speculator, xsyncfs), refuser (STM de Haskell), compenser (Time Warp, Undo for Operators).
- La copie d'une machine en copie à l'écriture (SnowFlock).

## Ce qui reste nouveau

La piste est **reformulée** : le principe est connu, la contribution est d'ingénierie, et elle sert de base aux pistes 1 et 5.
1. **Copie à l'écriture des pages d'un tas ramassé.** Un GC copiant ou une marque posée dans les en-têtes touche toutes les pages et annule le partage. Il faut un GC compatible avec la copie : le projet a déjà un ancien tas non mobile et un segment commun jamais marqué.
2. **Remonter d'une différence de pages à une différence d'objets** présentée à l'utilisateur (objets créés, slots changés, objets devenus inatteignables).
3. **Effets externes par capacités atténuées** données au monde spéculatif : une capacité qui tamponne, refuse ou simule, au lieu des types (Haskell) ou du noyau (TxOS).

Valider dans un parent qui a changé pendant la spéculation ramène à la fusion de la [piste 1](piste-95-systeme-versionne.md). Sans elle, la piste est Worlds implémenté par pages.

## Question

Peut-on exécuter un do-it, une migration ou une installation dans une copie du système dont le coût de création ne dépend pas de la taille du tas, présenter l'effet comme une différence d'objets exacte, et reproduire exactement cet effet dans l'hôte à la validation ?

## Hypothèses

- **H1** : la copie à l'écriture existante (`Memory::cow_copy`) reste en coût constant quand la source est l'hôte en marche, pas seulement un enfant garé.
- **H2** : le GC de la copie n'écrit que dans les pages qu'il doit écrire (eden, survivants, objets marqués) ; la marque de l'ancien tas peut se tenir hors des en-têtes ou rester rare.
- **H3** : la différence d'objets se calcule sur les pages écrites, sans parcourir tout le tas.
- **H4** : la validation par rejeu déterministe de l'action dans l'hôte (même entrée, même compte d'instructions) donne le même état que la copie, si l'hôte n'a pas bougé ; sinon on retombe sur la fusion.

## Critères d'un premier prototype

- Coût de création d'un monde spéculatif mesuré pour des tas de 16 Mo à 1 Go : constant à 10 % près.
- Différence d'objets exacte sur un corpus d'actions (oracle : parcours complet des deux tas).
- Validation qui reproduit l'effet observé (empreintes égales).
- Un effet externe (écriture de fichier, envoi réseau) pendant la spéculation est tamponné, refusé ou simulé selon la capacité donnée, sans fuite (tests de refus).

## Risques

- La copie à l'écriture n'existe que sous Linux natif ; la page web et WASI copient par zones.
- Les VM enfants et les vats en cours pendant la spéculation (copier un sous-arbre de VM).

## Briques du projet

- `Memory::cow_copy` (base `memfd`, pages écrites relevées par `/proc/self/pagemap`), `CodeBuf::fork` : `src/memory.rs`, `src/vm/children.rs` ([multicœur, étape 1](../multicoeur.md)).
- Segment commun du GC jamais marqué, ancien tas non mobile ([gc](../gc.md), `docs/memoire.md`).
- Mondes et conteneurs : `VmWorld`, `World cloneOf:size:`, budgets, `sealed:` : `st/kernel/88-vmworld.st`, `99-world.st`.
- Capacités atténuées et doubles : `Fs useCapability: (Capability system attenuateTo: #output) during: […]`, `Fs useCapability: monDouble during: […]` (`docs/explicite.md`) ; ports par processus (`82-ports.st`).
- Différences de code (`93-modeldiff.st`) ; rien encore pour les différences d'objets.

## Sources

Statut : **[notice]** titre, auteurs, lieu et lien vus dans un résultat de recherche (résumé seulement).

- Warth, Ohshima, Kaehler, Kay, *Worlds: Controlling the Scope of Side Effects*, ECOOP 2011, doi:10.1007/978-3-642-22655-7_9 [notice]
- Nightingale, Chen, Flinn, *Speculative Execution in a Distributed File System*, SOSP 2005 (version TOCS 24(4)) [notice]
- Nightingale, Veeraraghavan, Chen, Flinn, *Rethink the Sync*, OSDI 2006. https://www.usenix.org/legacy/events/osdi06/tech/nightingale.html [notice]
- Porter, Hofmann, Rossbach, Benn, Witchel, *Operating System Transactions*, SOSP 2009. https://www.cs.utexas.edu/users/witchel/pubs/porter09sosp-txos.pdf [notice]
- Harris, Marlow, Peyton Jones, Herlihy, *Composable Memory Transactions*, PPoPP 2005 [notice ; traitement des E/S vu par des notes de cours]
- Renggli, Nierstrasz, *Transactional Memory for Smalltalk*, ICDL 2007, doi:10.1145/1352678.1352692 [notice]
- Mattis, Rein, Hirschfeld, *Edit Transactions: Dynamically Scoped Change Sets for Controlled Updates in Live Programming*, *Programming* 1(2), 2017. https://programming-journal.org/2017/1/13/ [notice]
- Srinivasan, Kandula, Andrews, Zhou, *Flashback: A Lightweight Extension for Rollback and Deterministic Replay*, USENIX ATC 2004 [notice]
- Lagar-Cavilla et al., *SnowFlock: Rapid Virtual Machine Cloning for Cloud Computing*, EuroSys 2009. https://www.cs.toronto.edu/~brudno/snowflock_eurosys.pdf [notice]
- Brown, Patterson, *Undo for Operators: Building an Undoable E-mail Store*, USENIX ATC 2003 [notice]
- Jefferson et al., *Distributed Simulation and the Time Warp Operating System*, SOSP 1987, doi:10.1145/37499.37508 [notice]
- Baumann, Appavoo, Krieger, Roscoe, *A fork() in the road*, HotOS 2019 [notice]
- Rauch, Rein, Ramson, Lincke, Hirschfeld, *Babylonian-style Programming*, *Programming* 3(3), 2019, doi:10.22152/programming-journal.org/2019/3/9 [notice]
- Kery, Horvath, Myers, *Variolite*, CHI 2017, doi:10.1145/3025453.3025626 [notice]
- Non vérifiés : Kanon ; SimulationStudio (Squeak, liste de diffusion, pas d'article).

## Prototype 1: a throwaway copy of the running host (2026-12-30)

The question, hypotheses and criteria above were written in step 0, before any prototype. This first
prototype measures H1 and H2 and builds the copy itself; H3, H4 and the capability criterion are not
started.

### What was built

- `VM_SPAWN` takes an opt-in word `cow` for a fork of the running VM (`src/vm/children.rs`, documented
  in `src/fs.rs`). Without it nothing changes. With it, the memory is copied by `Memory::cow_copy_with`
  instead of the live zones: the whole `[0, 8 sp)` is shared in copy-on-write, as the copies of a
  parked template already were.
- `cow::copy` can refresh its base in place (`refresh`, `src/memory.rs`). When no copy maps the base
  any more (`Arc::strong_count == 1`), the pages the source wrote since are written into the base file
  and mapped from it again. Before, a source that had written more than 1–4 MB since its base rebuilt a
  whole new base, at the cost of all its written memory. Speculative copies are short-lived and made
  one after the other, so this is the common case.
- Latent defect fixed on the way: `zero_cells` of a large range remapped its pages anonymous; over a
  copy-on-write base such pages look unwritten to `pagemap`, and the next copies saw the base there
  instead of zeros. The pages the base covers are now left to the scan, which writes them
  (`zero_cells_of_a_large_range_after_a_cow_copy_reaches_the_next_copies`). The template path could
  hit it only if a template or a copy zeroed more than 1 MB after its base was made.
- `SpeculativeWorld` (`fork`, `try:`, `evaluate:`, `discard`) in `tests/sunit/speculation.st`, outside
  the kernel: a throwaway copy of the system as it is now.

### Measurements

Real time (wall clock, µs), `bench/realtime/speculation.st`, Linux x86-64, 16 threads, a machine shared
with other jobs (±30 % noise between runs). The host first allocates LIVE collections of 8192 strings
(256 of them: about 50 MB of live old heap, 130 MB resident), then forks three times in a row,
allocating 20 000 strings between forks. "spawn" is the spawn primitive alone; the first evaluation in
the copy takes 9–30 ms in every case.

| `--heap-max` | live added | zones (today) | `cow`, rebuild only | `cow` + refresh in place |
|---|---|---|---|---|
| 1 GB (default) | +0 | 0.44–1.4 s | 29–102 ms | 27–61 ms (first fork of the run) |
| 1 GB | +16 | 0.43–0.44 s | 25–122 ms | 25–30 ms |
| 1 GB | +64 | 0.44–0.45 s | 26–145 ms | 21–31 ms |
| 1 GB | +256 | 0.47–1.3 s | 47–213 ms | 22–54 ms (54: first fork after the allocation) |
| 128 MB | +16 … +256 | 0.13–0.26 s | — | 3.7–9 ms (31 ms once, after the 256 allocation) |
| 2 GB | +16 … +256 | 2.2–3.3 s | — | 48–58 ms (90 ms once) |

Breakdown (temporary instrumentation, removed):
- **Zones (today)**: the copy reads every byte of the zones, and the old-space zone spans the whole
  reservation up to `--heap-max` (1.06 GB of the 1.13 GB copied at the default). The cost follows the
  reservation, not the live heap.
- **`cow`**: three terms.
  - Reading `/proc/self/pagemap` over `[0, 8 sp)`: about 10 ns per page of address range (21–45 ms
    for the 8.6 GB of cells at the default `--heap-max`; the stack sits at the top of the cells).
  - The new base when more than 1–4 MB were written since the last one: 40–120 ms, growing with the
    resident memory. A running host almost always hits it (the eden alone is larger).
  - The pages written since the base, copied into the child: about 1 µs a page.
- **`cow` + refresh in place**: the rebuild term goes away; what remains is the `pagemap` scan
  (proportional to the reservation) and about 1 µs per page written since the previous copy (30 ms for
  the 115 MB written while adding the 256 collections).

Pages a copy writes (`VM_COW_DEBUG=1`, `COUNT_PAGES=1`; host with about 50 MB live):

| action in the copy | pages written | MB |
|---|---|---|
| `3 + 4` | 167 | 0.7 |
| `(1 to: 100000) inject: …` | 200 | 0.8 |
| `Smalltalk gcAtOnce` (once or twice) | 10 532 | 41 |

### Results against the hypotheses

- **H1 (constant creation cost)**: false today, true with the prototype for the live heap but not for
  the reservation. Today a copy of the host costs 0.4–3 s, following `--heap-max`. With `cow` + refresh
  it no longer depends on the live heap (21–32 ms in steady state from +0 to +256 at 1 GB, within the 10 % criterion
  once the pages written since the last copy are set aside). It still grows with the reserved address
  range (4 ms at 128 MB, 26 ms at 1 GB, 50 ms at 2 GB) because of the `pagemap` scan.
- **H2 (the copy's GC writes only what it must)**: false. A full collection in the copy writes almost
  every page that holds a live object (41 MB for 50 MB live): the mark bit is in the header. Ordinary
  actions write under 1 MB (young generation only).
- **H3 (object diff from the written pages)**: not measured. The data above says the work is bounded:
  a do-it writes about 200 pages, against 12 000 pages of live heap. The base file holds the state at
  fork time, so the pre-state of each written page is at hand.
- **H4 and the capability criterion**: not started.

### Decision: continue

The throwaway copy of the running host works (`SpeculativeWorld`, 5 tests), and the prototype makes
its creation 15–50 times cheaper and independent of the live heap. Next steps, in order:
1. Scan only what can have been written: the `PAGEMAP_SCAN` ioctl (Linux 6.7+) returns ranges of
   written pages without one entry per page, or scan only the used parts of the reservation (heap up
   to `sth-end`, the stack). Target: H1 within 10 % from 128 MB to 2 GB.
2. H2: no full collection in a speculative copy (grow instead; the copy is short-lived), or mark bits
   outside the headers for a copy. Measure the pages a GC-heavy action writes.
3. H3: object diff. Walk the objects that overlap the written pages (needs object starts per page,
   or a walk of the old space limited to those pages), compare each with the base file, report
   created, changed and unreachable objects. Oracle: a full walk of both heaps.
4. Attenuated capabilities for the copy's external effects (refuse, buffer, simulate), then H4.

Tests: `src/memory.rs` (`cow_copy_refreshes_the_base_in_place_only_when_no_copy_maps_it`, which fails
without the refresh; `zero_cells_of_a_large_range_after_a_cow_copy_reaches_the_next_copies`, which
fails without the fix), `tests/sunit/speculation.st` (copy sees the host state, the host is unchanged,
successive copies see the latest host state through the refreshed base, two copies alive at once,
same result as a zone copy after a full GC in the copy).
