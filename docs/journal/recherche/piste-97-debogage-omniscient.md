# Piste 3 : débogage omniscient du système entier (#97)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| ReVirt (OSDI 2002) | Machine entière enregistrée par ses seules entrées non déterministes, rejouée à l'instruction près. Journal de 0 à 8 %. | Ni débogueur, ni remontée du temps, ni requête. Niveau octets et registres. |
| TTVM (King, Dunlap, Chen, USENIX ATC 2005) | **Le plus proche** : système entier, points de reprise, rejeu, pas arrière, points d'arrêt et de surveillance arrière dans gdb. 3 à 12 % de temps. | Sémantique machine (adresses), pas d'objets. Aucune requête sur l'historique. Le débogueur est hors de la machine observée. |
| PANDA (PPREW 2015) | Rejeu du système entier sous QEMU, journaux partageables, analyses lancées pendant le rejeu. | Pas de débogage interactif ni de pas arrière. Niveau binaire. |
| rr (USENIX ATC 2017) | Enregistrement en espace utilisateur, fils sérialisés, préemptions datées par compteur matériel. Ralentissement 1,5× à 7,9×. | Un processus ; enregistrement parallèle laissé ouvert ; points de reprise par `fork`. |
| iDNA / TTD (VEE 2006) | Trace au niveau instruction (~0,5 bit par instruction), débogueur qui avance et recule. | Mode utilisateur, émulation coûteuse ; ni système ni objets. |
| ODB de Lewis (AADEBUG 2003), TOD (OOPSLA 2007) | Débogage omniscient de Java : chaque affectation et appel tracé ; TOD range les événements dans une base interrogeable. | Trace complète, volumineuse. Un programme. |
| Unstuck (NODe 2006), Lienhard et al. (ECOOP 2008) | Smalltalk (Squeak) : historique des objets dans la VM, flot des objets (« d'où vient cette valeur ? »), historique ramassé par le GC. Lienhard : 7× au pire. | Historique stocké, pas recalculé par rejeu ; partiel. Ni entrées extérieures ni interface. |
| TARDIS (OOPSLA 2014), Node TTD (FSE 2016) | Runtime géré : instantanés appuyés sur le GC + journal des entrées. 7 % en moyenne, 0,68 s au pire pour remonter. | Un programme ; pas de requêtes ; interface extérieure. |
| ReJS (MSR-TR-2016-7) | Seul travail trouvé qui tient l'interface (DOM) synchronisée pendant la remontée. | L'interface est une boîte extérieure synchronisée, pas un objet de la même image. Rapport technique. |
| Expositor (ICSE 2013), Pernosco | Requêtes sur le passé par rejeu à la demande (trace = liste paresseuse d'états). | Niveau C, adresses ; un processus. Pernosco n'a pas d'article évalué. |
| Requêtes de remontée du temps dans Pharo (Willembrinck et al., QRS 2021 ; SeekerOC) | **Le plus proche côté objets** : « quand cet objet a-t-il été modifié ? » résolu par rejeu ; +39 % de bonnes réponses chez 34 participants. | Portée : une exécution reproductible (un test) relancée depuis le début ; ni enregistrement des entrées, ni points de reprise, ni image entière, ni interface. |
| Query-based debugging (OOPSLA 1997), object-centric debugging (ICSE 2012) | Requêtes et points d'arrêt sur des instances. | Le présent ou l'avenir seulement. |
| DejaVu (Choi, Srinivasan, SPDT 1998), Hermit/DetTrace (ASPLOS 2020) | Rejeu d'une JVM entière (GC et ordonnanceur compris) ; déterminisme par construction sous Linux. | Pas de requêtes ni de remontée ; pas un débogueur. |

## Ce qui est déjà couvert

- « N'enregistrer que les entrées, plus des points de reprise » : ReVirt, TTVM, PANDA.
- Un surcoût de quelques pour cent : TTVM, ReVirt, TARDIS. L'objectif est réaliste, mais ce n'est pas un résultat nouveau.
- Pas arrière, surveillance arrière : TTVM, rr.
- Requêtes sur le passé résolues par rejeu : Expositor, Pernosco, et au niveau objet les requêtes de Pharo.
- Le déterminisme par construction (Hermit, Croquet). Un compteur d'instructions exact au lieu d'un compteur matériel est un avantage d'ingénierie, pas une idée.

Dans le projet même, une partie est faite : une réplique de session s'enregistre (instantané + événements), se rejoue jusqu'à un événement, et deux enregistrements se comparent par dichotomie sur les empreintes (`89-replicarecord.st`, outil « Voyage dans le temps », `99-timetravel.st`). Cela couvre le rejeu d'une **réplique**, pas du système hôte.

## Ce qui reste nouveau

La piste est **reformulée** : ce n'est pas un mécanisme nouveau, c'est une réunion que la revue n'a trouvée nulle part.
1. **Requêtes objet sur le rejeu du système entier.** Sémantique objet (Lienhard, Willembrinck) + portée système (TTVM) + coût d'enregistrement de ReVirt. « Dernière écriture du slot `x` de cet objet », « quel processus a écrit ici » portent sur des slots et des processus Smalltalk. Problème propre : nommer un objet d'un rejeu à l'autre malgré le GC mobile (les machines rejouées raisonnent en adresses).
2. **Observateur dans le même système, sans perturber l'observé.** Le débogueur et le bureau rejoués sont des objets de la même image. On les inspecte depuis une autre instance (VM enfant reprise d'un point de reprise), qui n'est pas enregistrée. Aucun précédent publié trouvé.
3. **Points de reprise persistants et partageables.** Les snapshots adressés par contenu (#80) font de l'historique un objet qu'on envoie à quelqu'un. TTVM, rr et TARDIS gardent des points de reprise éphémères.

## Question

Peut-on répondre à une requête objet sur le passé du système hôte entier (« dernière écriture de ce slot avant l'instant t ») par rejeu déterministe depuis le snapshot le plus proche, avec un enregistrement limité aux entrées, et un temps de réponse borné par l'intervalle entre snapshots ?

## Hypothèses

- **H1** : les entrées du système hôte (clavier, souris, horloge, réseau, fichiers, résultats des VM enfants hors de la file déterministe) sont toutes interceptables à un petit nombre de points : les ops `Sys`, les vecteurs d'interruption, l'horloge.
- **H2** : un rejeu depuis un snapshot donne la même empreinte d'état au même compte d'instructions.
- **H3** : une requête se résout par rejeu instrumenté (sonde sur l'écriture du slot visé, à la manière d'Expositor), sans instrumenter l'enregistrement.
- **H4** : un objet se nomme d'un rejeu à l'autre par (snapshot, oid de l'image) ou par (instruction de création, rang).

## Critères d'un premier prototype

- Rejeu exact (empreinte identique) d'une session de bureau réelle de quelques minutes, sous l'horloge virtuelle puis en temps réel.
- Surcoût d'enregistrement mesuré en instructions de la VM et en temps : objectif < 5 %, comparé à TTVM et TARDIS.
- Requête « dernière écriture d'un slot » correcte sur un corpus de scénarios ; temps de réponse mesuré en fonction de l'intervalle entre snapshots.
- Abandon si l'hôte a des sources de non-déterminisme qu'on ne peut pas ramener à des entrées (fils du groupe multicœur, JIT en arrière-plan qui change le compte d'instructions).

## Risques

- Le multicœur (groupe de fils) : rr laisse l'enregistrement parallèle ouvert. Il faut rester dans la file déterministe pendant l'enregistrement, ou enregistrer l'ordre des échanges.
- Le coût se déplace vers la réponse : un rejeu depuis le dernier snapshot. À mesurer, pas seulement le surcoût d'enregistrement.

## Step 1: inventory of the host's inputs (2026-12-30)

The review made this the first task: list what makes the host non-deterministic, and see whether
each source comes down to an input. The question, hypotheses and criteria above were written before.

### What was built

- `Vm::trace_inputs` (`src/vm.rs`, opt-in): a journal of every value that enters the VM from outside,
  one line per event with the instruction count at which it enters (the instruction that reads it
  included). Points instrumented:
  - `Sys`: op, status and a digest of the result left for `FETCH` (files, environment, time, network,
    jobs, child VMs, images, code service: 96 ops, all through one instruction);
  - the instructions that read the host directly: `Clock`, `Idle` (what woke it), `ReadKey`;
  - interrupts raised from outside (signals, job and child notifications), noted when the slow path
    merges them into `pending`, and every delivery (`irq N`).
  Child VMs are not journaled: what reaches the root from them goes through `VM_RECV` and `pending`.
- In `st`: `VM_TRACE_INPUTS=FILE` writes the journal of the root VM; `VM_VIRTUAL_CLOCK=1` runs it on the
  harness clock (research knobs).
- `bench/realtime/hostinputs.st`: a loop, Delays, a forked process, a child VM in the deterministic
  queue and one in the thread pool, dictionaries; about 900 million instructions.
- Tests (`src/vm/tests.rs`): `the_input_journal_notes_sys_results_and_clock_reads_with_the_instruction_count`,
  `the_input_journal_tells_two_sys_results_apart`.

### Measurements

| runs compared | events | result |
|---|---|---|
| virtual clock, JIT on, twice | 1296 each, 900 129 138 instructions | journals byte for byte identical |
| virtual clock, JIT on vs `--no-jit` | 1296 each | 6 events differ, all the status of `JIT_HINT` (1 or 0); every instruction count and the final count are equal |
| real clock, warm image, three runs | 1341–1348 | first divergence at event 230, the first `Clock` read (70 M instructions in): a different value at the same count; the instruction counts stay equal up to event 534 (285 M instructions), where a Delay's wake-up time changes the path |
| real clock, first run after a rebuild of `st` | 8527 vs 1348 | first divergence at event 78, `STAT_KIND` on the cached image (rebuilt and written in the first run) |

Journal rate: 1.4–1.5 events per million instructions; 32 KB of text for 900 million instructions. The
time overhead could not be measured on this shared machine (run-to-run noise above 50 %); by
construction it is one test per input event.

### Results

- **Abandonment criterion** (non-determinism that does not come down to inputs: thread pool,
  background JIT): not met in this scenario. The background JIT changes no instruction count (only
  `JIT_HINT`'s answer, itself an input); the pooled child reaches the root only through journaled ops
  and `pending` bits; on the virtual clock two runs are identical.
- **H1** (all inputs at a few points): supported for a CLI run: `Sys`, `Clock`, `Idle`, `ReadKey`, and
  the slow-path merge of external interrupts. The file system (here the image cache) shows up at the
  `Sys` op that reads it. Not yet covered: a desktop session (terminal or native display helper, whose
  messages also go through `Sys` and `pending`), the network, the inputs of child VMs themselves, and the interrupt key (Ctrl-C) polled from the terminal (`poll_irq_key`), which raises `SIGINT` without going through the merge. The end-of-slice `TICK` needs no journal: it follows the instruction count.
- **H2, H3, H4**: not started. A journal only says where two runs part; replay needs a mode that feeds it
  back (the `Sys` results, clock values and `pending` bits at their instruction counts).

### Decision: continue

Next steps:
1. A replay mode: the root VM reads its journal instead of the host (results of `Sys`, `Clock`,
   `Idle`, keys, `pending` at the same instruction count), and checks that each op asked for is the one
   recorded. Criterion: the final memory digest (`MEM_DIGEST`) of a real-clock run equals that of its
   replay, for `hostinputs.st`, then for a scripted desktop session.
2. Replay from a snapshot (#80): a journal position per snapshot, and H2 on a session of a few minutes.
3. Then the queries (H3) and object naming (H4).

## Step 2: replay, and replay from a snapshot (2026-12-30)

Criterion written in step 1: the final state digest of a real-clock run equals that of its replay, for
`hostinputs.st`, then for a scripted desktop session; then replay from a snapshot (H2).

### What was built

- `Vm::replay_inputs` (`src/vm/replay.rs`, opt-in): the VM reads its journal instead of the host.
  - `Clock`, `Idle`/`IdleQuiet`, `ReadKey`, `InputReady`: the recorded value, without waiting.
  - `Sys`, three groups. **Substituted** (recorded status and result given back, nothing done on the
    host, the input bytes billed as live): every file-system op (files, environment, time, network,
    programs, sockets), `NET_EVENTS`, `POOL_STATS`, `IMAGE_SAVE`, `VM_STATE` (a pooled child's state
    follows the real pace), `INSTR_COUNT 3` (reads the clock); `JIT_HINT` compiles but answers as
    recorded. **Re-executed and checked** (status and result digest): everything the VM does itself
    (code, child VMs, boot items, `FETCH`, digests, `IMAGE_LOAD`). `VM_RECV` from a pooled child is
    asked again (200 µs waits, 10 s at most) until it gives the recorded answer.
  - External interrupts: the host's bits are dropped; the recorded merges are applied at their
    instruction count, `arm` stopping the slow path exactly there.
  - Every read checks kind, instruction count and op; the first mismatch is reported
    (`replay_report`) and the VM goes on live.
- Journal: `sys` lines carry the status and the result in hex (the step-1 field is kept); the `sys`
  count is the one before the op (`IMAGE_LOAD` sets it); waits finished after a park, `InputReady` and
  the interrupt key polled outside the merge are journaled too. `st` writes one line per `write` so a
  killed session keeps its journal.
- `st` knobs: `VM_REPLAY_INPUTS=FILE`; `VM_SNAPSHOT_AT=N VM_SNAPSHOT_FILE=F` (runs in slices up to
  instruction N, writes `Vm::snapshot` and a `snapshot` line in the journal); `VM_RESUME_SNAPSHOT=F`
  (starts from it and replays the events after that line); `VM_STATE_DIGEST=1` (digest of the memory
  below `sp` and the registers, at the end); `VM_STATE_CHUNKS=F` (digest per MB, to find where two
  states differ).
- Tests (`src/vm/tests.rs`): `a_replayed_journal_gives_back_the_host_answers_without_asking_the_host`
  (a file read recorded where the file exists, replayed where it does not),
  `a_replay_that_reaches_another_input_point_stops_and_says_where`,
  `journal_lines_parse_back_with_the_sys_result`.

### A bug found: instructions counted twice after an image load

The first replay parted at `IMAGE_LOAD`: the journal said 475 176 instructions for an op read at
237 588. `image_load` added the current arming's instructions to `retired`, then `set_if` resynced them
a second time. Every instruction since the last slow path before the load was counted twice, and how
many depended on how the run was sliced: a run in slices of 100 000 (`run_slice`, as the snapshot loop
does) and a whole run (`run`) delivered their first `TICK` at 1 221 400 and 1 221 725, and parted from
there. The load now re-arms before resyncing; after the fix both runs agree up to the first clock read,
like two whole runs. Regression: `images_keep_appended_and_patched_code` now checks the count (8, not
14), whole and in slices of 2; it fails without the fix.

### Measurements

`bench/realtime/hostinputs.st` (900 M instructions, a forked process, Delays, a deterministic child and
a pooled child), real clock, warm image:

| run | result |
|---|---|
| record, then replay (JIT on) | replay journal byte for byte identical (1 407 lines); final state digest equal; 41 substituted ops, 339 checked, 110–309 `VM_RECV` waits for the pooled child |
| record in slices with a snapshot at 600 M (69 MB), replay from the start in a whole run | digest equal |
| same, replay from the snapshot | digest equal; 3 substituted, 7 checked |
| record with JIT, replay with `--no-jit` | journal identical, every count equal; digest of the memory below `sp` equal. The memory **above** `sp` differs (only the last MB, where the stack is): native code leaves other dead cells there. No load or store reaches above `sp`, so the digest now stops at `sp`. |
| two different real-clock recordings | different digests (the digest tells runs apart) |

Time (wall clock, shared machine, three interleaved runs, noisy): plain 1.8–5.4 s, recording 1.8–2.2 s,
replay 1.8–3.3 s; in the quietest round 1.77 / 1.76 / 1.78 s. Recording overhead is below the noise; by
construction one test per input point plus one `write` per event. Reaching the end: 1.27–1.29 s from
the start (900 M instructions), 0.31–0.37 s from the snapshot at 600 M (restore included; `st` start-up
alone 0.18 s). The state digest itself reads the whole memory (2.7 s with an 8 GB reservation): it is a
check, not part of a replay.

Desktop session (terminal desktop `st --gui --no-kitty` in a pty, 25 s; the launcher opened, a
Workspace launched, `3 + 4` typed): 1.95 G instructions, 57 674 events (18 926 clock reads, 18 461
`InputReady`, 1 522 `Sys`, 12 keys, the rest deliveries), 1.6 MB of journal (64 KB/s; 136 KB of `Sys`
results in it). Replayed in the same pty without keys: the replay's journal is identical over its 57 674
lines, and the screen bytes of the recording are a prefix of those of the replay (the replay goes on
live after the journal's end). No final digest here: the session was killed, not ended.

### Results

- **H1** extended: a terminal desktop session needs nothing more than CLI runs plus `InputReady`.
  Still not covered: the native display helper (its messages go through `Sys` and `pending`, so they
  should be covered, not tried), `TermSize` (constant in the pty), the network (substituted like files,
  not tried), and the inputs of child VMs themselves (a child replays only through what the root
  receives; pooled children are re-run, not replayed).
- **H2** supported on these runs: a replay gives the same state digest at the same instruction count,
  from the start or from a snapshot, JIT on or off, and the time to reach a point follows the distance
  from the last snapshot (0.3 s for 300 M instructions against 1.3 s for 900 M).
- The criterion "exact replay of a real desktop session" holds for the journal and the screen, not yet
  for a final digest of a desktop session (needs a session that ends, or a digest at a given count).
- **Limits** of this prototype: the pooled child is re-executed and waited for (`VM_RECV`), so a
  replay needs it to be deterministic itself; snapshots exclude child VMs (taken here after the
  children are gone); the image the run loads is re-read from disk and only its status checked (a
  changed cached image would show up later as a divergence, not at the load).
- **H3, H4** not started.

### Decision: continue

The abandonment criterion (non-determinism that does not come down to inputs) is not met: the only
mismatch found was a bug, now fixed. Next: a query by instrumented replay (H3), first at the address
level with a stop at a given instruction count (`run_slice` reaches it exactly), then object naming
across the GC (H4).

## Briques du projet

- VM déterministe : instructions comptées, horloge virtuelle (1 µs pour 100 instructions), interruptions livrées au début d'une instruction (`AGENTS.md`, [vm](../vm.md)).
- Rejeu d'une réplique, dichotomie sur les empreintes : `st/kernel/89-replicarecord.st`, `99-timetravel.st` ([croquet](../croquet.md), `docs/croquet.md`).
- Snapshots adressés par contenu : `st/kernel/88-imagezsnapshot.st` (#80).
- Mode réplique de la VM (heure des entrées) : `Vm::replica`, `src/vm.rs`.
- Sondes posées depuis l'image sans coût une fois retirées ([runtime-vivant, piste 5](runtime-vivant/piste-5-sondes.md)) : mécanisme de l'instrumentation au rejeu.
- Débogueur et désoptimisation des versions optimisées : `st/kernel/99-debugger.st`, `85-optimizer.st`.

## Sources

Statut : **[lu]** page ouverte ; **[notice]** titre, auteurs, lieu et lien vus dans un résultat de recherche, résumé seulement.

- Dunlap, King, Cinar, Basrai, Chen, *ReVirt: Enabling Intrusion Analysis through Virtual-Machine Logging and Replay*, OSDI 2002. https://www.usenix.org/conference/osdi-02/revirt-enabling-intrusion-analysis-through-virtual-machine-logging-and-replay [notice]
- King, Dunlap, Chen, *Debugging Operating Systems with Time-Traveling Virtual Machines*, USENIX ATC 2005. https://usenix.org/conference/2005-usenix-annual-technical-conference/debugging-operating-systems-time-traveling [notice]
- Dolan-Gavitt, Hodosh, Hulin, Leek, Whelan, *Repeatable Reverse Engineering with PANDA*, PPREW 2015, doi:10.1145/2843859.2843867 [notice]
- O'Callahan, Jones, Froyd, Huey, Noll, Partush, *Engineering Record and Replay for Deployability*, USENIX ATC 2017. https://arxiv.org/abs/1705.05937 [lu]
- Bhansali et al., *Framework for Instruction-level Tracing and Analysis of Program Executions*, VEE 2006, doi:10.1145/1134760.1220164 [notice]
- Choi, Srinivasan, *Deterministic Replay of Java Multithreaded Applications*, SPDT 1998. https://research.ibm.com/publications/deterministic-replay-of-java-multithreaded-applications [notice ; lieu exact à confirmer]
- Chen et al., *Deterministic Replay: A Survey*, ACM Computing Surveys 48(2), 2015, doi:10.1145/2790077 [notice]
- Lewis, *Debugging Backwards in Time*, AADEBUG 2003. https://arxiv.org/abs/cs/0310016 [notice]
- Pothier, Tanter, Piquer, *Scalable Omniscient Debugging*, OOPSLA 2007. https://pleiad.cl/papers/2007/pothierAl-oopsla2007.pdf [notice]
- Hofer, Denker, Ducasse, *Design and Implementation of a Backward-In-Time Debugger*, NODe 2006. https://hal.archives-ouvertes.fr/inria-00555768 [notice]
- Lienhard, Gîrba, Nierstrasz, *Practical Object-Oriented Back-in-Time Debugging*, ECOOP 2008, doi:10.1007/978-3-540-70592-5_25 [notice]
- Barr, Marron, *Tardis: Affordable Time-Travel Debugging in Managed Runtimes*, OOPSLA 2014, doi:10.1145/2660193.2660209 [notice]
- Barr, Marron, Maurer, Moseley, Seth, *Time-Travel Debugging for JavaScript/Node.js*, FSE 2016, doi:10.1145/2950290.2983933 [notice]
- Vilk, Mickens, Marron, *A Gray Box Approach For High-Fidelity, High-Speed Time-Travel Debugging*, MSR-TR-2016-7. https://www.microsoft.com/en-us/research/publication/gray-box-approach-high-fidelity-high-speed-time-travel-debugging/ [lu ; lieu de publication non trouvé]
- Mickens, Elson, Howell, *Mugshot: Deterministic Capture and Replay for JavaScript Applications*, NSDI 2010. https://www.microsoft.com/en-us/research/?p=159078 [notice]
- Sen, Kalasapur, Brutch, Gibbs, *Jalangi*, ESEC/FSE 2013, doi:10.1145/2491411.2491447 [notice]
- Lencevicius, Hölzle, Singh, *Query-Based Debugging of Object-Oriented Programs*, OOPSLA 1997, doi:10.1145/263698.263752 [notice]
- Ressia, Bergel, Nierstrasz, *Object-Centric Debugging*, ICSE 2012, doi:10.1109/ICSE.2012.6227167 [notice]
- Khoo, Foster, Hicks, *Expositor: Scriptable Time-Travel Debugging with First-Class Traces*, ICSE 2013. https://www.cs.umd.edu/~mwh/papers/khoo13expositor.html [notice]
- Willembrinck Santander, Costiou, Etien, Ducasse, *Time-Traveling Debugging Queries: Faster Program Exploration*, QRS 2021. https://hal.archives-ouvertes.fr/hal-03463047v1 [notice] ; *Towards Object-centric Time-traveling Debuggers*, CEUR-WS 3325. https://ceur-ws.org/Vol-3325/short1.pdf [notice]
- Bousse, Leroy, Combemale, Wimmer, Baudry, *Omniscient Debugging for Executable DSLs*, JSS 137, 2018, doi:10.1016/j.jss.2017.11.025 [notice]
- Navarro Leija et al., *Reproducible Containers*, ASPLOS 2020, doi:10.1145/3373376.3378519 [notice]
- Non vérifiés : la publication de Croquet (Smith, Kay, Raab, Reed, C5 2003 : vue par la recherche de la piste 8, pas par celle-ci), Chronon, UndoDB/LiveRecorder, Pernosco (billets seulement).
