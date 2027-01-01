# Fuzz

Deux outils, selon l'endroit où les octets non fiables sont lus :

- **Notre fuzzer** (`src/fuzz.rs`, `tests/fuzz.rs`, chaîne stable) pour les formats lus par du code
  exécuté dans la VM : Wire, la base objet, le parser et le compilateur Smalltalk, les données que le
  bac à sable des plans rend à l'hôte. Sa couverture est celle du code Lisp parcouru par
  l'interpréteur (adresses des instructions) et des bytecodes Smalltalk exécutés. libFuzzer, lui, ne
  verrait que les branches de l'interpréteur Rust, les mêmes pour tout le code Lisp.
- **cargo-fuzz** (libFuzzer, nightly, crate `fuzz/` à part) pour les décodeurs écrits en Rust : les
  instructions, l'interpréteur, les métadonnées LDBG1, l'image STIMAGE2, les instantanés, les
  fichiers de la page, le terminal, le compilateur Lisp et la compression des instantanés des
  répliques (`lz`), l'ouverture des messages scellés des sessions chiffrées (`aead`) et le fichier
  du code machine des régions du JIT (`native` : ce qui se décode se réécrit aux mêmes octets).
  Target `diskfs`: the disk file system of the bare-metal system (forged metadata behind a valid
  superblock mounts or fails with `DiskError`; a mounted disk commits and mounts back the same files).
  Target `tls`: the TLS engine (`src/tls.rs`) fed hostile records as a client or a server, in
  pieces of varying sizes, and the PEM loaders (never a panic, never ready without the peer's
  secrets, no plaintext before the handshake, `feed` bounded). Target `tls_pki`: anchor bundles,
  identities in PEM, pins, the DER walkers of `src/tls/cert.rs` and a hostile issuer certificate.
  Our fuzzer's target `knownhosts`: TLS known hosts files (`TlsKnownHosts parse:`).

L'historique (ce que chaque cible a trouvé, et les corrections) est dans
[journal/fuzz.md](journal/fuzz.md).

## Lancer

Notre fuzzer :

```sh
./fuzz/run.sh wire 300          # cible, secondes, [graine]
cargo test --release --features fuzz --test fuzz      # courtes campagnes de toutes les cibles (CI)
FUZZ_TARGET=dbcodec FUZZ_REPLAY=06060705 cargo test --release --features fuzz --test fuzz campaign_from_env -- --nocapture
```

Les cibles sont `wire`, `dbcodec`, `dblog`, `dbindex`, `parser`, `compiler`, `outline`, `grammar`, `sheet`, `deck`, `recipe`, `packages`, `json`, `typedecode`, `calendar`, `ics`, `places`, `trashinfo`, `mimedata`, `desktopentry`, `archive`, `shell`, `font`, `reflector`, `image`, `imageheap`, `imageverify`, `changelog`, `migrate`, `snapshot`, `proxy`, `ir`, `irlink`, `lir`, `x11`, `wm`, `netip`, `wayland`, `wlsession`. Détail : `dbindex` (index des versions sur disque de la base objet : le corps d'un point de reprise ODBIDX2, sa somme recalculée, face au journal et aux pages d'une petite base ; ouverture, versions et pages ne lèvent que `DbError`) et `sheet` (fichiers du tableur : `SheetCsv parse:separator:` et `Sheet fromBytes:` ne lèvent que `SheetFileError`, un CSV lu se réécrit et se relit en les mêmes rangées, une feuille lue est sans autorité et sa réécriture se relit octet pour octet) et `deck` (texte d'une présentation : `Deck fromString:` analyse sans rien exécuter et ne lève que `DeckError`, la présentation lue n'a pas confiance, ses exports Markdown et HTML ne lèvent rien, son écriture se relit en elle-même) et `recipe` (recette d'image : `ImageRecipe fromString:` analyse sans rien exécuter et ne lève que `ImageRecipeError`, une recette lue se réécrit et se relit en elle-même) et `packages` (manifeste des paquets du noyau : `KernelPackages fromSource:` analyse sans rien exécuter et ne lève que `KernelPackageError` ; fermetures des requis, cycles, paquet d'une unité et unités d'une recette ne lèvent rien d'autre que `ImageRecipeError`) et `json` (lecteur JSON borné : `Json parse:` ne lève que `JsonError`, un texte lu s'écrit en canonique et se relit en la même écriture) et `typedecode` (décodage par un type, `TypeCodec` : un JSON décodé selon des types variés ne lève que `JsonError` ou `TypeDecodeError`, la valeur décodée appartient au type, son encodage se relit au même encodage par JSON et par Wire) et `calendar` (texte d'un calendrier : `EventCalendar fromString:` analyse sans rien exécuter et ne lève que `CalendarError`, un calendrier lu s'écrit et se relit en la même écriture) et `ics` (iCalendar : `EventCalendar fromICalendar:` ne lève que `CalendarError`, un calendrier lu s'écrit et se relit en la même écriture) et `grammar` (notation des grammaires : `MetaGrammar` et l'amorce `GrammarBootParser` lisent le même arbre, l'écriture canonique se relit en elle-même, la compilation ne lève que `GrammarDefinitionError`). et `shell` (ligne du shell `!…!` : réécriture qui ne lève que `ShellSyntaxError` et alors seulement sur une ligne incomplète, ligne sans commande inchangée, réécriture idempotente, positions repérées dans la ligne, mots d'une commande) et `font` (police forgée, TrueType ou CFF, à partir de petites polices de `FontBuilder` : lecture, contours, rastérisation et mesure ne lèvent que `FontError`) et `reflector` (trames du réflecteur des VM répliquées : `ReflectorFrame decode:` ne lève que `ReflectorError`, un événement décodé se réécrit octet pour octet ; le réflecteur JavaScript a les mêmes refus, vérifiés par `wasm/reflector-test.mjs`) et `image` (images préservées : `ImageFile fromBytes:checked:` ne lève que `ImageFormatError`, sans allocation démesurée, une image lue se réécrit octet pour octet) et `imageheap` (graphe d'objets d'une image préservée : index, classes, processus et miroirs de chaque objet ne lèvent que `ImageFormatError`) et `imageverify` (vérificateur d'intégrité d'une image préservée, à partir de la plus petite image saine : il ne rend que des problèmes, et ce qu'il accepte, les contrôles du runtime à l'import l'acceptent) et `changelog` (texte d'un changelog de migration d'image : la lecture ne lève que `ImageMigrationError`, le texte canonique de chaque étape se relit en lui-même ; instructions des étapes 5 et 7 comprises) et `migrate` (migration de bout en bout : une petite image avec du code, section des objets forgée ; ce que le vérificateur accepte est traduit vers un contrat plus ancien, écrit, relu, ramené au contrat du runtime et recompilé depuis ses sources : seules `ImageFormatError` et `ImageMigrationError` sont permises, et l'image écrite est saine) et `snapshot` (manifestes et index de pages d'un magasin de snapshots : la lecture ne lève que `ImageFormatError`, un manifeste accepté se réécrit en lui-même avec le même ID, un index accepté a autant de pages que sa longueur en demande) et `proxy` (mandataires : une suite d'envois tirée de l'entrée, jouée sur des valeurs puis sur leurs mandataires neutres, donne à chaque pas la même écriture ou la même classe d'erreur ; différence déclarée : l'égalité par identité, `docs/proxys.md`) et `ir` (IR SSA des méthodes, épique #437 : des octets quelconques, avec les littéraux et la table de désoptimisation d'une IR valide, sont acceptés ou refusés par `SsaVerifier` avec une `SsaError` seulement ; une IR acceptée se désassemble sans erreur) et `irlink` (liaison d'une version abaissée dont l'IR est forgée : le runtime la vérifie encore à la liaison ; une version qu'il traduit donne le résultat de la méthode, une qu'il refuse reste aux bytecodes, le tas reste cohérent) and `x11` (X11 protocol, epic #560: an input read as a connection setup answer, an Xauthority file, a transcript, an X address, a stream of 32-byte server messages (every event field read, errors named, replies through every reply decoder) and as property values (`X11Property`, `X11WmHints`, `X11SizeHints`, whose size constraints must give positive integers): only `X11Error`) and `wm` (the window manager against hostile clients, epic #560 step 10: a stream of client actions from three connections on the simulated X server, then the manager still runs, has no frame without a client, keeps every client in its frame and has logged only expected notes; `docs/wm.md`) and `netip` (the TCP/IP stack in Smalltalk, #625: an input read as an Ethernet frame, an ARP packet, an IPv4 packet and an ICMP message raises only `NetFormatError`, what is read is rewritten and reads back the same, and the input given as frames to a stack on a simulated wire raises nothing and leaves it answering an echo; with #626 the UDP, DHCP and DNS parsers; with #627 the TCP segment, read back after rewriting, then given with a correct checksum to a listener and to an established connection, which must answer or reset and never break) and `wayland` (Wayland wire protocol, epic #616: an input read as protocol XML, as a message header and as a stream of messages decoded by a server-side and a client-side connection that know a set of objects: only `WaylandError`, and every accepted message encodes again to bytes that decode to the same arguments) and `wlsession` (the Wayland compositor's output on a hostile session helper, issue #672: messages of every kind with arguments of any type and range, and raw Wire bytes: only `WaylandError`, the pointer stays on the output, held keys and devices stay bounded). Une campagne affiche
le nombre d'exécutions, de transitions vues, d'entrées gardées et de constats. Chaque constat est
minimisé et écrit dans `target/tmp/fuzz/<cible>/constat-N.{bin,txt}`. `FUZZ_REPLAY` rejoue une
entrée : des octets en hexadécimal, ou le chemin d'un `.bin`.

cargo-fuzz (une fois : `rustup toolchain install nightly`, `cargo install cargo-fuzz`) :

```sh
cargo test --release --test fuzz_seeds -- --ignored   # entrées de départ dans fuzz/corpus/
cd fuzz
cargo +nightly fuzz list
cargo +nightly fuzz run image corpus/image -- -max_total_time=300 -max_len=65536
cargo +nightly fuzz run image artifacts/image/crash-…         # rejouer un crash
cargo +nightly fuzz tmin image artifacts/image/crash-…        # le minimiser
```

En CI, le job `fuzz` de `ci.yml` fait les courtes campagnes de notre fuzzer (déterministes, graine
fixe). Le workflow `fuzz.yml`, chaque semaine ou à la demande, fait cinq minutes par cible avec les
deux outils ; un constat y est gardé en artefact sans faire échouer le dépôt.

## Lire un constat

Notre fuzzer distingue cinq sortes de constats :
- `oracle` : la cible a rendu un texte, par exemple deux implémentations qui ne s'accordent pas.
- `erreur …` : une `Error` que la cible ne rattrape pas.
- `vm` : une erreur fatale de la VM, un trap, avec la fin de son texte.
- `panique` : une panique Rust.
- `boucle` : le budget d'instructions de l'entrée est dépassé.

Deux constats de même nature (même sorte, même début de message avant les données) sont un même
défaut : un seul est minimisé.

Pour corriger, rejouer l'entrée seule (`FUZZ_REPLAY`). Si elle passe seule, le défaut dépend de
l'histoire : un tampon réutilisé, une collecte, un état laissé par les entrées précédentes. Il faut
alors rendre le message de la cible plus précis, par exemple la première case qui diffère, puis
relancer la même campagne. Une campagne est rejouable : même graine, même suite d'entrées.

Chaque défaut corrigé devient un test de non-régression ordinaire, sur stable :
`tests/sunit/fuzzregressions.st` pour les formats lus dans la VM, `tests/fuzz_regressions.rs` (avec
`tests/fuzz_crashes/`) pour les décodeurs Rust. Le test doit échouer sans la correction.

## Ajouter une cible

**Notre fuzzer** : une `Target` dans `tests/fuzz.rs`, avec :
- `driver` : du texte Smalltalk chargé après le noyau, qui définit ses classes d'aide, donne ses
  entrées de départ (`Fuzz seeds: {…}`, encodées par le vrai code) et lance
  `Fuzz run: [:in | … nil ou texte du constat]` ;
- `lisp` : les préfixes des fonctions Lisp dont la couverture compte ;
- un dictionnaire (magies, opcodes, mots-clés), la taille maximale d'une entrée, le budget
  d'instructions ;
- son nom dans `target_named`, et un test `*_smoke`.

Le bon oracle compare deux implémentations du même format quand il y en a deux : primitive et code
Smalltalk de référence, parser du runtime et `StParser`, les deux compilateurs. Sinon, il vérifie
une propriété : une valeur décodée se réécrit à l'identique, une erreur est toujours celle du format
(`WireError`, `DbError`, `OutlineError`).

**cargo-fuzz** : un fichier `fuzz/fuzz_targets/<nom>.rs` et son `[[bin]]` dans `fuzz/Cargo.toml`,
et ses entrées de départ dans `tests/fuzz_seeds.rs`.

## Pièges

- Une cible ne doit pas tomber avant sa première entrée : le harnais s'arrête alors. Vérifier le
  texte du pilote avec la CLI d'abord, sans fichiers.
- Dans un pilote, un `^` dans le bloc de la cible quitte tout le do-it, et la campagne avec. Il faut
  tester et rendre `nil`.
- Réécrire deux objets avec un bloc qui numérote au fil de l'eau rend leurs écritures différentes.
  Il faut une table de numéros neuve, la même pour les deux.
- Les caractères au-delà de 255 ne sont pas uniques : les comparer par `=`.
- Une boucle sans fin est un constat (`boucle`), pas un blocage : chaque entrée a son budget.
- cargo-fuzz utilise la bibliothèque sans la feature `native` (mémoire en `Vec`, MemFs) : les
  décodeurs y sont les mêmes, sans Cranelift ni TLS sous les sanitizers.
