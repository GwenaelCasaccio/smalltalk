# Outillage : commandes, CI et publication

Journal des travaux (historique, détails, mesures), tiré de l'ancien `AGENTS.md` ; les règles à garder en tête sont dans [`AGENTS.md`](../../AGENTS.md). Index : [README.md](README.md).

## VM à pile en Rust — contexte projet

Crate `vm` (edition 2024), dépendances : `memmap2`, `libc`, pour le réseau TLS `rustls` (ring), `ring`, `rcgen`, et pour le JIT `cranelift-codegen`, `-frontend`, `-jit`, `-module`, `-native` (0.131 : dernière version pour Rust 1.92 ; licences Apache-2.0 WITH LLVM-exception et Zlib autorisées dans `deny.toml`). Langue de travail : français.

## Commandes
- `cargo test` : tout tester (unitaires, intégration, doctest)
- `cargo clippy --all-targets` : doit rester sans warning
- `cargo run` : démo (factorielle de 10)
- `cargo fmt` : formatage (`rustfmt.toml` : 140 colonnes), vérifié par la CI (`cargo fmt --all --check`)
- `./bench/check.sh` : bancs comparés à `bench/baseline.txt` (échec au-delà de `BENCH_THRESHOLD` %, 3 par défaut) ; `--update` après une amélioration voulue ou un changement accepté
- `cargo deny check` : audit des dépendances (`deny.toml` : RustSec, licences autorisées, sources)
- `cargo check --target wasm32-unknown-unknown --no-default-features` (et `cargo clippy` de même) : la bibliothèque sans la feature `native` (plan WASM), vérifiée par la CI (job `wasm`)

## CI et publication (`.github/`, rien n'est poussé automatiquement)
- `workflows/ci.yml` (push sur master, PR) : fmt, clippy `-D warnings`, build release Linux + macOS (binaires en artefacts), tests `--release` Linux + macOS (macOS en `continue-on-error` tant qu'il n'a pas été vu passer), bancs (`bench/check.sh`).
- `workflows/audit.yml` : cargo-deny chaque lundi et à chaque changement de `Cargo.toml`/`Cargo.lock`/`deny.toml` (les vulnérabilités ne bloquent pas les autres vérifications).
- `workflows/release.yml` : étiquette `v*` → archives `vm-vX-cible.tar.gz` (vm, lisp, st, `docs/`, README.md, AGENTS.md) pour linux-x86_64, linux-aarch64, macos-arm64 + `SHA256SUMS`, release GitHub. `st` embarque runtime et noyau (`build.rs` → `OUT_DIR/embedded.rs`, `RUNTIME`/`KERNEL`) : il marche hors du dépôt (`--kernel DIR` pour un autre noyau).
- `dependabot.yml` : crates (groupe TLS) et actions, chaque semaine. La crate a `publish = false`.
- **Revue de la CI (2026-12-05)** :
  - `jekyll-gh-pages.yml` retiré : créé dans l'interface GitHub, c'était une copie exacte de `pages.yml`, avec le même nom et le même groupe de concurrence ; à chaque étiquette, la page était construite deux fois et un déploiement annulait l'autre.
  - **Toolchain fixée** : variable `RUST_TOOLCHAIN` (1.100) dans chaque workflow, passée à `dtolnay/rust-toolchain`. Une nouvelle stable (nouveaux lints de clippy sous `-D warnings`) ne casse plus la CI sans changement du dépôt. On la monte à la main, la même dans tous les workflows. `rust-version = "1.92"` dans le `Cargo.toml` (Cranelift 0.131 ; la crate compile avec 1.92, `cargo +1.92 check --all-targets`) ; le résolveur de cargo choisit alors des dépendances compatibles avec cette version.
  - **Dependabot** : groupe `cranelift` (les `cranelift-*` montent ensemble). Les montées mineures et majeures de Cranelift sont ignorées (0.131 → 0.132 demanderait un Rust plus récent) : on les fait à la main avec `rust-version`.
  - **Chaîne d'approvisionnement** : actions épinglées par SHA de commit (version en commentaire, que Dependabot sait suivre) ; `permissions: contents: read` par défaut dans tous les workflows. Les droits d'écriture ne sont donnés qu'au job qui en a besoin : `publish` de `release.yml` (`contents: write`) et `deploy` de `pages.yml` (`pages`, `id-token`).
  - **Nouveau workflow `variantes.yml`** : le samedi, à la demande, et sur une PR qui touche au GC (`15-gc`, `47-reflect`), au JIT des méthodes (`31-stjit`) ou aux compilateurs (`st/6*`, `st/7*`, `st/80-*`, `84-st*.st`). Il lance la suite Smalltalk sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_GC_STEP=200 ST_GC_YOUNG=65536` et `STL_COMPILER=smalltalk`, variantes exigées par AGENTS.md mais jusque-là jamais lancées par la CI. S'y ajoutent `cargo check --all-targets` en Rust 1.92 (version minimale) et clippy sur la dernière stable, pour voir venir les lints avant de monter `RUST_TOOLCHAIN`.
  - **Suite** :
    - **Publication conditionnée à la CI** : `ci.yml` est aussi `workflow_call`. `release.yml` l'appelle d'abord (job `ci`), et `build` et `web` en dépendent : une étiquette sur un commit dont la CI échoue ne produit rien.
    - **Page en ligne** : `pages.yml` n'est plus déclenché par l'étiquette. `release.yml` l'appelle après `publish`, en lui donnant `pages: write` et `id-token: write`. Il reste lançable à la main.
    - **Attestation de provenance** des archives (`actions/attest-build-provenance`, job `publish` : `id-token` et `attestations` en écriture), à vérifier par `gh attestation verify <archive> --repo <dépôt>`.
    - **Job `build` de `ci.yml` supprimé** : il refaisait la compilation release des jobs `jit` et `test`. Ses étapes (binaires, démo, artefacts) passent dans `jit`, bloquant sur les trois systèmes. `jit` et `test` partagent un cache (`shared-key: release`).
    - **Bancs** : le tableau de `bench/check.sh` est écrit dans `$GITHUB_STEP_SUMMARY`, même en cas de régression.
    - **Fuzz hebdomadaire** :
      - le corpus de cargo-fuzz est gardé en cache par cible (`actions/cache/restore` et `save`, sauvé même après un constat), donc la couverture s'accumule ;
      - un constat ouvre une issue « Fuzz : constat de … sur <cible> », sauf si une issue de même titre est déjà ouverte (`issues: write` pour ces jobs) ;
      - le commentaire de `fuzz/run.sh` désigne maintenant le bon répertoire des constats (`target/tmp/fuzz/<cible>/`).
    - **`timeout-minutes`** sur tous les jobs.
    - **Licence MIT** : fichier `LICENSE`, `license = "MIT"` dans les trois `Cargo.toml`, ajoutée aux archives (binaires et page), section du README.
    - **Tests macOS et aarch64 bloquants** (`continue-on-error` retiré) : toutes leurs étapes passent sur les quatre dernières exécutions de master.
    - **Test instable `89-vathandoff`** : échec de `Tests (ubuntu-latest)` sur `c2f7f7b`, en mode `#pool`, où la 5ᵉ ligne valait `false`. `VhHelper waitUntil:` attendait la route directe au plus 2 s virtuelles, alors que le frère `pooled` tourne sur un vrai fil à son propre rythme. Borne portée à 30 s ; l'attente s'arrête dès que la condition est vraie.
    - **Premier passage des variantes en local** :
      - `ST_GC_STEP=200 ST_GC_YOUNG=65536` : la suite passe (126 s).
      - `STL_COMPILER=smalltalk` : `88-vathostile` échoue à chaque fois. Le tableau refusé par `new-too-big?` tient juste dans l'ancien tas, mais sans la place de la promotion d'une nursery, si bien que le conteneur meurt (« tas plein ») au lieu de recevoir l'erreur ordinaire. Ça dépend de la disposition du tas.
      - `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` (245 s) : `40-stswitch`, `99-vmworld-priority` et `99-vmworld-limits` échouent à chaque fois. Le parcours de vérification est retiré du temps virtuel (`CLOCK_HIDE`), mais pas des budgets d'instructions ni des tranches des conteneurs. `99-vmworld.st` n'a échoué qu'une fois, sous charge.
    - **Corrections qui en découlent** (journal du GC) : la prim 41 échoue (erreur ordinaire) quand `gc-ensure!` n'obtient pas de bloc d'un seul tenant dans l'ancien tas, au lieu du tas plein fatal (`88-vathostile` sous `STL_COMPILER=smalltalk`) ; `CLOCK_HIDE` retire aussi la vérification des budgets, limites et parts des conteneurs (les trois programmes en échec sous `ST_GC_VERIFY`).
    - Non faits :
      - `actionlint` : son téléchargement depuis cette session a été refusé ; à lancer à la main sur `.github/workflows/` ;
      - `taiki-e/install-action` pour cargo-fuzz : l'action n'a pas de binaire de cargo-fuzz, et `rust-cache` garde déjà `~/.cargo/bin`, donc `cargo install` ne recompile que pour une nouvelle version.

## CI découpée en jobs parallèles (2026-12-12)

- Mesures (run 48975037150) : l'étape « tests » prenait 15,6 min sous Linux x86_64 et macOS (5,9 sous ARM), dont 250 s pour `tests/smalltalk.rs` (déjà parallèle à l'intérieur, `common::workers`), puis `image` 64 s, `tui` 49 s, `bootstrap` 41 s, `profiler` 37 s, `lc` 32 s, `extensions` 31 s : `cargo test` lance les binaires l'un après l'autre, sur un seul cœur pour la plupart. Le Smalltalk sous JIT à seuil 1 prenait 9 à 10 min. L'image du noyau, rebâtie par chaque binaire, ne coûte que 5 s : pas de cache commun.
- `Tests (os, smalltalk)` (harnais Smalltalk et bureau réel) et `Tests (os, autres)` (toutes les autres cibles, listées depuis `tests/*.rs` sauf `fuzz`, qui demande sa feature, puis les doc-tests et la passe sans JIT) ; `JIT (os, base)` (build, démo, binaires publiés, oracle, Lisp sous JIT, moitié `STL_SHARD=0/2` des programmes à seuil 1) et `JIT (os, stl)` (moitié `1/2`). `STL_TIMES=1` sous JIT : la durée de chaque programme dans le journal, pour qu'un programme qui ne finit pas se voie avant la limite du job. Cinq jobs macOS à la fois au plus (deux Tests, deux JIT, l'écran Cocoa). cargo-nextest écarté : un processus par test rebâtirait l'image pour chacun des 69 tests du bureau.
- Premier run (PR #48) : Tests sous Linux x86_64 en 9 min (smalltalk) et 5 min (autres) au lieu de 17 ; JIT `stl` en 4 à 7 min. Les trois `JIT (os, base)` ont atteint la limite d'une heure sans rien écrire : libtest garde stderr d'un test jusqu'à sa fin, d'où `-- --nocapture` pour que `STL_TIMES` s'affiche au fil de l'eau.

### Variante « GC vérifié » en cinq jobs (2026-12-18)

Un seul job prenait de 1 h à 2 h 30 : 2 h 23 pour les programmes et 30 min pour les suites (`proxys`, 2026-12-18). Il est découpé en quatre parts des programmes (`STL_SHARD=k/4`, `cargo test … smalltalk_programs`) et un job pour le reste (`-- --skip smalltalk_programs`). Le délai de chaque job revient à celui par défaut (120 min).

### Jobs macOS : machine absente tolérée (2026-12-18)

Le job « JIT (macos-latest, stl) » a été annulé plusieurs fois le 2026-12-18 (sur #313 et #316) sans qu'aucune étape ne commence : aucune machine macOS n'était disponible. La CI passait alors au rouge sans aucun défaut dans le code.

Les jobs macOS sont dans un workflow à part, `macos.yml`. Les étapes de compilation, du JIT et des tests sont communes à Linux et à macOS dans `systeme.yml`, appelé par `ci.yml` avec les deux Linux et par `macos.yml` avec `macos-latest`. Le job `macos` de `ci.yml` attend l'exécution de `macos.yml` pour le même commit et le même événement, puis lit ses jobs :
- un job sans aucune étape, annulé ou en échec (machine absente), est toléré ;
- une étape en échec, un délai dépassé ou une annulation en cours de route font échouer la CI ;
- sans exécution de `macos.yml` après 15 min, la CI échoue.

Première tentative, en `continue-on-error` dans `ci.yml` : le verdict était juste, mais l'exécution entière restait en échec. Un job jamais pris par une machine porte l'annotation « The job was not acquired by Runner of type hosted even after multiple attempts » : c'est une panne d'infrastructure, que `continue-on-error` ne couvre pas, et aucun réglage dans un même workflow ne la rend verte.

`release.yml` appelle `macos.yml` à côté de `ci.yml`, sans tolérance : les binaires macOS demandent une machine macOS. Une exécution de `macos.yml` relancée plus tard ne change pas le verdict déjà rendu : relancer aussi le job `macos` de la CI.

## CI plus courte, macOS optionnel (2026-12-21)

Mesures (run 50756523566, PR) : chaque job attendait une machine de 12 à 24 min avant de commencer. Une PR lançait 17 jobs Linux et 5 macOS, et plusieurs PR poussées ensemble saturaient les machines. Le job `macos` de `ci.yml` occupait en plus une machine Linux pendant toute l'attente de `macos.yml` (jusqu'à 75 min). Le chemin critique était `Tests (ubuntu-latest, smalltalk)` : 1448 s pour `tests/smalltalk.rs` seul, sur 4 cœurs. La compilation release ne prenait que 40 à 50 s, grâce au cache.

- **macOS optionnel** : le job d'attente de `ci.yml` est retiré, et `macos.yml` n'entre plus dans le verdict de la CI. Il tourne sur master, à la main (`workflow_dispatch`, n'importe quelle branche) et, sur une PR, seulement si elle porte l'étiquette `macos` (la poser lance l'exécution) ou touche du code propre aux systèmes : terminal, signaux, mémoire, réseau, fichiers, JIT, VM enfants, `ffi/`, `build.rs`, `Cargo.*`, `macos.yml` et `systeme.yml`. C'est le job `choix`, qui lit `git diff HEAD^1 HEAD` sur le commit de fusion ; l'API des fichiers d'une PR demanderait `pull-requests: read`, que `release.yml` n'accorde pas aux workflows qu'il appelle. Une autre étiquette posée a son propre groupe de concurrence, pour ne pas annuler une exécution en cours. `release.yml` reste strict : les binaires macOS demandent une machine macOS.
- **aarch64 sur une PR** : seulement les deux jobs du JIT (code natif aarch64 exécuté, programmes Smalltalk à seuil 1). Les tests complets tournent sur master et pour une version (entrée `tests-os` de `systeme.yml`).
- **Harnais Smalltalk en deux jobs** : `programmes` (`smalltalk_programs`, `runtime_programs`, `smalltalk_features`) et `suites` (le reste de `tests/smalltalk.rs` par `--skip`, puis `tui` et l'amorçage de l'étage 0). Les deux listes couvrent les 8 tests du binaire (vérifié par `--list`).
- **Moins de petits jobs** : `fmt` est fusionné dans clippy (job `lint`), et le typage dans le job du corpus d'images (même `st` en release ; ses étapes tournent même si une image échoue). Les bancs multicœurs, sans seuil, ne tournent plus sur les PR.
- Bilan par PR : 13 jobs Linux au lieu de 17 (plus `choix`, quelques secondes), aucun job macOS sans raison. Le chemin critique attendu tombe d'environ 25 min à la moitié du harnais Smalltalk ; à mesurer sur les premières exécutions.
- `actionlint` (1.7.7) : aucun problème dans les fichiers changés. Il signale `matrix.timeout` dans `variantes.yml`, déjà là avant.

### Bancs : pipefail et lancement en parallèle (2026-12-21)

- `./bench/check.sh | tee` tournait sous `bash -e` sans `pipefail` : le statut du pas était celui de `tee`, toujours 0, et une régression des bancs ne faisait jamais échouer le job. `windowmove` était à +80 % sur master depuis `505f495d` (#363) sans que la CI le signale. Le job des bancs tourne maintenant sous `shell: bash` (`-eo pipefail`).
- `bench/run.sh` lance les bancs en parallèle, un par cœur par défaut (`BENCH_JOBS=n`), et les affiche dans l'ordre des noms. La mesure est un compte d'instructions de la VM, que le rythme ne change pas : `fib`, `loop`, `gc`, `collection` et `strings` donnent en parallèle les mêmes valeurs que la CI en série. Un banc sans profil fait échouer `run.sh`, et donc `check.sh`. Avant, `run.sh | awk` rendait le statut d'awk.

### Variante « GC vérifié » : parts équilibrées par les durées mesurées (2026-12-21)

Les quatre parts des programmes duraient de 20 à 63 min : le tri par durée de `STL_SHARD` lit les durées du lancement précédent (`target/tmp/stl-times.txt`), absentes en CI, donc le tourniquet se faisait dans l'ordre des noms. Le job « suites et le reste » prenait 1 h 45, dont ≈ 50 min pour `sunit/syslisp.st` seul.

Mesures sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` (4 fils, local) : programmes 317 min de fil en tout, suites 50 min, scénarios 16 s. Les plus longs : `88-imagesnapshot.st` 64 min, `88-imagecommand.st` 38 min, `88-imagesemantic.st` 30 min, `syslisp.st` 50 min (dont 18 min pour une seule part).

**Changements** :
- `ST_SHARD=k/n` (`tests/smalltalk.rs`) : programmes, suites et scénarios pris ensemble, répartis en n parts par les durées de `tests/shard-times.txt` (« secondes genre/nom »), le plus long d'abord, chacun dans la part la moins chargée ; une unité absente de la table compte pour la moyenne. `ST_SHARD_TIMES=fichier` écrit les durées mesurées dans ce format. `STL_SHARD` reste pour les jobs JIT et `wasm/test-st.sh`.
- Une suite peut être coupée en parts : une clé `sunit/f.st#k/m` dans la table, et le harnais lance un test sur m en tourniquet (`suite_part_eval`, même rapport que `harnessRun`). `syslisp.st` est coupé en six (3 à 19 min chacune).
- `88-imagesnapshot.st` est coupé en deux programmes indépendants (`88-imagesnapshotopen.st` : snapshot ouvert, changé, repris) : 35 et 36 min au lieu de 64.
- `testRuntimeSchedAgreesWithTheLisp` (`syslisp.st`) attendait ses cinq délais par une attente fixe de 20 ms : le compte dépendait du rythme, donc de ce qui tournait avant dans la VM (4 au lieu de 5 dans une part). Il les attend maintenant par un sémaphore.
- `variantes.yml` : quatre parts (`ST_SHARD=k/4`, `cargo test … smalltalk_`) et un job pour le reste (`-- --skip smalltalk_`). Simulation sur les durées mesurées : 38, 35, 30 et 29 min, bornées par `88-imagecommand.st` (38 min, un seul enchaînement : sauvegarde, image N-1 fabriquée, migration, démarrage), au lieu de 1 h 45.
- Durées de la CI : chaque part écrit les siennes (`ST_SHARD_TIMES`), les imprime triées (étape « durées des unités ») et les publie (artefact `shard-times-k`). `tests/shard-times.txt` est refait d'après le premier run (parts 1 à 3 ; la part 4 annulée).
  - Les durées de la CI valent environ 1,9 fois celles de la table d'avant, mesurées en local. Les 129 unités sans mesure (part 4) ont été mises à cette échelle.
  - Charges des parts (somme des durées, en secondes), avec les durées de la CI :

    | Parts | 1 | 2 | 3 | 4 |
    |---|---|---|---|---|
    | Anciennes | 14 163 | 9 005 | 12 030 | 12 432 |
    | Nouvelles | 11 907 | 11 907 | 11 907 | 11 907 |

  - Les jobs avaient pris 25, 44, 50 et 49 min ; la part la plus longue devrait perdre environ 16 %.
  - Les artefacts ne se téléchargent pas depuis une session dont le réseau n'autorise pas le stockage de GitHub : les durées se relisent alors dans le journal du job.

Échecs déjà présents sous cette variante, vus en CI avant ce changement et dans la mesure : `calendar.st` (délais et vues de `AgendaToolTest`), délais de `syslisp.st` (`testRuntimeGcAgreesWithTheLisp`), sortie de `88-vathostile.st`, délai de `kernelunits.st`.

Ces échecs étaient des délais en temps virtuel trop courts pour cette variante ; le code testé n'était pas en cause.
- `calendar.st` est corrigé sur master (#378).
- Les délais de `syslisp.st` disparaissent avec le découpage en parts. Son attente des `Delay` passe par un sémaphore.
- `88-vathostile.st` : le cas du tableau refusé dans un conteneur remplit le tas en plus de 60 s virtuelles (60000 → 300000 ms, comme le cas de la récursion voisin). Sous la variante : 31 s réelles, sortie attendue.
- `kernelunits.st` : `testEveryUnitDeclaresExactlyItsFreeNames` passe de 600000 à 3600000 ms (valeur venue de master, #367). Ce test fait le parse de tout le noyau. Sans la variante, la suite prend 35 s (JIT actif) ; sous la variante, 289 s réelles. La vérification du tas à chaque collecte mineure, sur un eden de 64 Ko, en fait l'essentiel du coût.
- `remoteapp.st` (`testRelaunch`, sous `ST_GC_STEP=200 ST_GC_YOUNG=65536`) : après une relance, `waitIdle:` peut rendre vrai dès la première image de la fenêtre, avant le contenu de l'application. Le test lisait l'écran une seule fois. Il attend maintenant le texte par une boucle bornée (`waitScreen:`), comme il attend déjà les fenêtres. Le rythme avait changé avec l'objet du noyau refait.
- `syslisp.st` (`testRuntimeMiscAgreesWithTheLisp`, part 2/4 de la variante) : la sonde `lookupMiss` suivait `3 perform: #printString`. Il n'y a un événement que si `SmallInteger>>printString` n'est pas dans le cache des méthodes, ce qui dépend des tests lancés avant dans la même part et des collectes. Le découpage en parts a changé cet ordre. Une méthode est maintenant installée juste avant (`SysLispProbeTarget compile:`), ce qui vide le cache : l'échec de cache est garanti.
- `runtimepatch.st` (`testGcFunctionUpdatedValidatedAndApplied`, sous `ST_GC_STEP=200 ST_GC_YOUNG=65536`) : depuis que le runtime est servi par ses modules (10c à 10e, venus de master), la validation de `RuntimeUpdate` rejoue sa charge dans deux VM enfants en 98 s virtuelles, et en 135 s sous cette variante. Le candidat dépassait le délai par défaut de 120 s par rejeu (« temps dépassé (120000 ms) : conteneur détruit ») ; la branche `runtime-smalltalk-10f` a le même échec. Le test donne maintenant 600 s (`timeoutMs: 600000`).
- `kernelpackages.st` (`testLoadOrderIsTheFileOrder`, part 2/4 de la variante GC vérifié, 2026-12-25) : dépassait sa limite d'une heure virtuelle, déjà sur master. `KernelPackages>>loadOrder` gardait vivantes toutes les unités du noyau (`KernelUnit all` : textes et éléments, plusieurs Mo) pendant tout le calcul ; sous une jeune génération de 64 Ko, il prenait 5 673 s virtuelles, contre 320 s sans la variante. Il passe maintenant par `allDo:` et ne garde de chaque unité que son nom, ses noms définis et ses noms nécessaires (`loadInfoOf:`) : 487 s sous la variante, 319 s sans.

## Files epic #573, step 11: CI cost (2026-12-31)

- No new job. New suites run in the existing shards: `archives.st`, `filekinds.st`, `filesearch.st` (steps 8 to 10) and the scenario file `tests/features/files.feature`; the fuzz targets `trashinfo`, `mimedata`, `desktopentry` and `archive` are `*_smoke` tests of `tests/fuzz.rs`, so the `fuzz` job runs them (about 2 to 3 min each locally on a loaded machine, 300 runs); `fuzz.yml` only drives cargo-fuzz targets of `fuzz/`, unchanged.
- `tests/shard-times.txt` gains the epic's suites that had no line (they took the mean, about 80 s): times measured locally under `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, three runs in parallel on a machine with a load of 19, so pessimistic; the next `ST_SHARD_TIMES` output of `variantes.yml` should replace them. Together about 1 560 s, out of 41 500 s for the 4 parts of that variant (about 4 %); no suite is near the size that calls for a split.
- One bench line: `archive` (19 315 instructions per byte for a deflate, inflate and CRC-32 round trip of 32 KiB of text). No bench for copy or listing: benches run on the `st` binary and the real file system, and those costs are measured in the harness (journal `fichiers.md`, steps 0 to 2).

## Benchmarks: weekly workflow and AWFY ratchet (epic #654, step 7)

- `.github/workflows/benchmarks.yml`: weekly (Saturday 03:00 UTC) and by hand, outside the CI
  verdict; four jobs (`awfy`, `micro`, `system`, `startup`) run `bench/compare.py` against Pharo
  (downloaded by `bench/pharo-setup.sh`, pinned SHA-256, cached) and upload `target/bench-compare/`
  as artifacts. Details: [benchmarks.md](benchmarks.md), guide `docs/benchmarks.md`.
- Job `bench` of `ci.yml`: a step `bench/compare.py --ratchet` compares the AWFY benchmarks'
  VM instruction counts (`st-interp`, `st-jit1`) with `bench/awfy-baseline.txt` (3 %); about 30 s.
  Informational only (`continue-on-error: true`, user decision): its result is in the job summary
  and never fails the job or the PR.

## Variants workflow: eight GC-verified parts, fresh shard times (2027-01-01)

**Measured before** (`gh run view --json jobs`, four recent `variantes.yml` runs: 53060598626, 53082705573, 53090794881, 53097697075):
- GC-verified parts (`ST_SHARD=k/4`): 31 to 97, 30 to 68, 23 to 94 and 30 to 99 min in those runs. The slowest part set the run's length: 68 to 99 min.
- "The rest" (fixed points and other non-`smalltalk_` tests, GC verified): 33 to 43 min. `boot_object_is_a_fixed_point` (about 32 min) and `kernel_object_is_a_fixed_point` (about 26 min) take most of it.
- Small steps: 17 to 21 min. Threshold 1: 20 to 36 min.
- Build: 20 to 25 s (`rust-cache` hits; the test step starts the test binary at once). Queue: 0 to 23 min, depending on the other workflows. Sharing the build between jobs would save nothing.

**Cause**: the parts were unbalanced, not too few. `tests/shard-times.txt` was stale. Among the suites added since it was written, the heaviest had no line and so counted as the mean, about 80 s. According to the `shard-times-k` artifacts, the slowest are `kernelpackages.st` (3 841 to 5 845 s), `runtimebrowser.st` (2 609 to 4 921 s), `optimizerssa.st` (2 456 to 3 845 s), `glitches.st`, `sysruntime.st` and `lispmemory.st` (about 2 000 to 2 400 s each). Whichever part drew `kernelpackages.st` lasted as long as it did, up to 97 min. These are wall times under contention: three test functions with up to 4 threads each share a 4-vCPU runner. Suites also started in name order, so a long suite could start last.

**Changes**:
- `tests/shard-times.txt` is remade from the medians of the four runs' artifacts: 588 units (597 lines with the parts), about 73 000 s in total.
- Each of the six longest suites is cut with `#k/m` keys: `kernelpackages`, `runtimebrowser` and `optimizerssa` in three parts, `glitches`, `sysruntime` and `lispmemory` in two. The cut is a round-robin over the sorted test selectors. It puts the two heavy tests of `kernelpackages.st` (`testLoadOrderIsTheFileOrder`, `testRequiresCoverLoading`) in different parts. Every test still runs exactly once per variant.
- `tests/shard-times.sh RUN_ID...` downloads the artifacts of the given runs and rewrites the table (medians; keeps existing cuts; drops removed files). On the four runs above it reproduces the new table exactly. Checked with shellcheck.
- `tests/smalltalk.rs` starts the longest units of a part first. Suites are ordered by the table. Programs use the table when there is no previous local run, which is always the case in CI. The end of a part no longer waits for a long unit that started late.
- `variantes.yml`: eight GC-verified parts (`ST_SHARD=k/8`) instead of four.

**Number of parts**: each of the eight parts gets about 9 100 s of unit time. The measured parts ran about 5 s of unit time per second of wall time. That puts each part at about 30 min, about as long as "the rest" (32 to 43 min, set by one fixed-point test). More parts would not shorten the run, and fewer would make the GC-verified parts the longest jobs again: six parts at about 12 000 s each come to about 40 min.

Small steps and threshold 1 are not split. They already finish before "the rest", so splitting them would add two runners and gain no wall-clock time.

**Expected**: the run takes about 35 to 43 min, set by "the rest", instead of 68 to 99 min. The workflow has 13 jobs instead of 9 (11 Smalltalk jobs, MSRV, latest stable). Runner minutes stay about the same: the same unit time, plus about 1 min of setup and kernel image per extra part. Queueing may grow when `ci.yml` runs at the same time, since the account shares its concurrent-job limit. After a new heavy suite, refresh the table with `tests/shard-times.sh` on the last green runs.

## Rhythm races: `ST_RHYTHM` and `tests/rhythm.sh` (2027-01-01)

Many CI reds came from tests that pass for one interleaving only: the harness is deterministic, but
any kernel or runtime change moves the instruction count between two events, and the CI variants
(`ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`, small GC young space) move it further.

- **Knob.** `Vm::set_rhythm(seed)` (0 = off, the default; nothing changes then): the length of each
  slice set by `SetQuantum` (the Smalltalk timer tick: preemption, `Delay` deadlines) is drawn from a
  xorshift generator in `[q/2, 3q/2]`, and so is the slice with which `Vm::run` alternates a VM with
  its deterministic queue of child VMs (`tree_slice`, around `DEFAULT_SLICE`). Child VMs get a seed
  derived from the parent's (`child_rhythm`, splitmix64). The harnesses set it from `ST_RHYTHM` on
  every VM made from the kernel image (`StImage::vm`), never on the run that builds the image. Unit
  test: `the_rhythm_seed_moves_the_ticks_deterministically_and_zero_keeps_regular_slices`.
- **Tool.** `tests/rhythm.sh [-n RUNS] [-s SEED] [-v] [--jit] [--gc] suites|programs|features PATTERN`
  reruns a selection under seeds `SEED..SEED+RUNS-1` (`-v`: alternating with the JIT/optimizer and
  young-GC variants), keeps the logs of failed runs in `target/rhythm` and prints the environment to
  replay them. One run costs the kernel image (about 12 s) plus the selection.
- **Audit and fixes** (tests waiting for an event instead of the state they assert, single yields,
  fixed `Delay`s before a positive check):
  - `94-filewatcher.st`, a race in the code: `PollFileEvents>>watch:for:` read the folder's stamp
    at once but its names only when the polling process first ran, so a file made in between came
    as one `#changed` of the folder instead of `#created`. Both are read in `watch:for:` now;
    regression test `FileWatcherPollTest>>testAFileMadeRightAfterTheWatchIsCreated` (fails without
    the fix), and the 10 ms waits that covered it in `filewatcher.st` are gone.
  - `optimizerssa.st` `testStraightMethodTooBigForTheJitGoesThroughIr`, the open CI failure under
    `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`: reproduced by `tests/rhythm.sh --jit -s 11 suites
    optimizerssa` (seeds 12 and 13 pass). At threshold 1 the runtime's optimizer queue still holds
    the hot translations of the tests before, lowered one by one ahead of the method under test,
    which was not optimized within the test's 20000 calls. The queue is emptied first
    (`dropOptimizerQueue`, as `testQueueLowersThroughIrOnlyAVersionThatStaysHot` already did); seed
    11 passes.
  - `wmmove.st`, `wmpanel.st`, `wmhostile.st`: a client that closes its connection is seen by the
    server, then by the manager (and the panel) after a rhythm-dependent number of turns; the tests
    asserted after one `settle` (or a fixed 50 ms). New `settleUntil:` (bounded).
  - `proposals.st` `testEachCandidateConfined`: `#writesAFile` got `#budget` instead of `#failed`
    on some heads (the 20 M budget of the trial child is an instruction count). Candidates expected
    to finish get 200 M; only those expected to exhaust it keep 20 M.
  - programs: `88-vatquota` (wait for the vat to take the blocking message), `88-vatextensions`,
    `88-vathostile`, `88-vatgc`, `89-node-supervisor`, `80-shell-links`, `83-chat-refs`,
    `92-wmsg` (bounded waits on the asserted state instead of fixed `Delay`s),
    `88-vatnavigation` (yield until the process waits, not once), `89-replica-digest` (s2's eval is
    sent once s1's result is back, so the reflector orders s1's add first; a fixed 300 ms raced
    the two links).

## FFI job: Xvfb no longer resets between two GTK tests (#779, 2027-01-02)

**What.** The `ffi` job of `ci.yml` starts Xvfb with `-noreset`.

**Why.** Each test of `ffi/tests/gtk.st` starts its own helper, which is often the only client of the
display. By default an X server resets when its last client leaves; on a loaded runner the next
helper could then fail with `Failed to open display` and exit 1, which the test reports as
`rpc: the other end is gone (call)`.

**Measured.** In one CI job under CPU load (6 busy loops), the suite alternated between two Xvfb
servers, otherwise started with the same options: 26 failures in 200 runs on the default one, all
with that message, and none in 200 with `-noreset`. On an idle runner the default server gave none in
300 runs.
