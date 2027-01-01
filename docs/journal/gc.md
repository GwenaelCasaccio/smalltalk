# Ramasse-miettes, become rapide, changement de forme

Journal des travaux (historique, détails, mesures), tiré de l'ancien `AGENTS.md` ; les règles à garder en tête sont dans [`AGENTS.md`](../../AGENTS.md). Index : [README.md](README.md).

- **becomeForward: vers un objet partagé (décembre 2026)** : le remplaçant prenait toujours le
  hachage d'identité du remplacé (`become-forward!`, comme `copyHash: true`), même gelé : `a
  becomeForward: #new` réécrivait le hachage du symbole `#new` (écriture dans un objet gelé), que
  les dictionnaires de méthodes ne retrouvaient plus ; chaque `new` finissait en
  `doesNotUnderstand:` en boucle, jusqu'au tas plein (trap 2). Un remplaçant partagé (gelé :
  symbole, littéral, méthode ; nil, true, false, une classe : `hash-copyable?`) garde maintenant le
  sien (`copyHash: false`) ; seules les tables par identité qui contenaient le remplacé perdent
  cette entrée. Les remplaçants ordinaires (base objet : stubs remplacés par les objets chargés)
  prennent toujours le hachage du remplacé. Test : `tests/stl/47-become.st` (aussi sous les
  variantes du GC, du JIT et du compilateur Smalltalk).
- **Ramasse-miettes générationnel et incrémental** (plan `plan-gc` : jeune génération copiante, eden + survivants ; ancienne génération non mobile, mark & sweep incrémental). Étape 0, **mesures** : `Smalltalk gcStats` (prim 265 `primGcStats` → Dictionary `collections totalMicroseconds maxMicroseconds lastMicroseconds copiedBytes liveBytes heapBytes freeBytes` ; durées par `(clock)`, horloge virtuelle dans les harnais ; globales `gc-time-total gc-time-max gc-time-last gc-bytes-total gc-live-last`, `gc-note-time!`) ; bancs `bench/gc.st` (300 000 tableaux de 30 cases de courte durée) et `bench/gcpause.st` (les mêmes avec un dictionnaire de 50 000 chaînes vivant). Avant le plan (Cheney, CLI, tas de 64 Mo) : 5,8 Mo vivants après le noyau, recopiés par **chaque** collecte (≈ 10 ms au mieux ; 180 ms pendant le chargement du noyau) ; avec 200 000 entrées de dictionnaire vivantes, 22 Mo vivants et 42 ms par collecte ; avec `--heap 8388608`, 1 million de tableaux courts = 71 collectes, 0,66 s sur 2,9 s (25 %). Test : `tests/stl/15-gcstats.st`. Étape 1, **parcours du tas abstrait** (`15-gc.lisp`) : hors du GC, plus aucun code ne lit `om-base`/`om-free`/`om-other` ; `(heap-first)` / `(heap-after o)` (0 à la fin ; un objet alloué pendant un parcours peut être vu ou non : relever d'abord ce qu'on modifie), `(heap-contains? p)`, `(gc-full!)` (collecte complète : `Smalltalk gc`, `allInstances`, changement de forme, `becomeForward:`, clonage d'un monde, image), `(heap-lo)` / `(heap-hi)` (tous les objets dans cette plage contiguë après `gc-full!` : clonage), `(gc-image-skips! b)` (zones que l'image n'écrit pas), `heap-next` déplacé de `47-reflect.lisp`. `heap-verify`, prim 189 `allInstances` (le tableau rendu n'est pas compté), `reshape-collected!` (objets à migrer relevés d'abord dans le vecteur `reshape-found` : les nouvelles instances, de la même classe, ne sont pas migrées à leur tour), `lm-object-at` (miroirs du Lisp), `world-clone!`, `boot-image-save!` passent par elle. Comportement inchangé. Étape 2, **marquage et balayage sans déplacement** (`15-gc.lisp`, remplace Cheney) : un seul tas `[sth-base, sth-end)` (le bloc `om-base` de `om-size` octets : `--heap N` = taille du tas, toute utilisable), toujours parcourable : objets, blocs libres (format 3 `fmt-free` : `[suivant][0][taille << 8 | 3]`), bouche-trous de 8 octets (mot 1) et zone d'allocation `[om-free, om-limit)` (`oop-alloc` alloue par incrément comme avant ; zone épuisée → `region-refill!` : le reste rendu aux listes, une zone d'au moins `region-min` (64 Ko) prise dans les listes, sinon tas plein (`trap 2`, ou mort d'un monde) : jamais de collecte hors d'un point sûr). Listes libres par classes de taille (puissances de 2 en mots, `fl-bins` : 40 têtes au début du second bloc `om-other`, dont le reste est la réserve d'un monde mort ; `fl-free!`, `fl-take!` (premier bloc assez grand), `fl-total`). **Marquage** par pile explicite (`gc-stack`, `gc-mark-val`, `gc-mark-fields!`, racines par `gc-map-roots!` = `roots-map!` + `st-roots` + symboles) ; bit 4 de la méta = marqué (`meta-mark` ; c'était « copié ») ; un objet remplacé (bit 5 : `becomeForward:`, changement de forme) n'est pas marqué, toute référence vers lui est réécrite vers son remplaçant. **Balayage** (`gc-sweep!`, `hp-kind`) : marques effacées, morts et place libre fusionnés, listes refaites, la plus grande zone libre devient la zone d'allocation. Points sûrs : `gc-check!` compare toujours `om-free` à `om-mark` (`gc-set-mark!` : `om-mark` = `om-limit` − (place visée − `fl-total`)), `gc-check-slow!` collecte si `gc-free-bytes` (listes + zone) < `gc-want` (réserve `gc-reserve` = max(8 Ko, taille / 8), ou moitié de la place restante quand le vivant l'entame ; un monde qui ne retrouve pas sa réserve meurt) ; `gc-ensure! n` : zone d'au moins n octets d'un seul tenant (collecte, puis compactage si besoin). **Compactage par glissement** (`gc-compact!`, `cg-gaps` = fins des zones libres et place libre cumulée, `cg-new` par dichotomie ; références relogées puis objets reculés) : clonage d'un monde (le monde reçoit `[heap-lo, heap-hi)` contigu, `heap-setup!`), écriture de l'image ; les objets ne bougent plus à une collecte ordinaire (une globale Lisp d'objet survit à `gc!` mais pas à `gc-compact!` : la règle des racines reste). `heap-verify` : parcours jusqu'à la fin exacte du tas, classes et champs vers des débuts d'objets, aucune marque restante, listes = `fl-total`. Mesures (CLI, tas de 64 Mo) : chargement du noyau 0,84 → 0,25 s de GC (plus de recopie) ; mais une collecte balaie tout le tas, morts compris : allocation courte 10 → 25 ms par collecte, 22 Mo vivants 42 → 99 ms, tas de 8 Mo 0,66 → 1,05 s (étape intermédiaire : la jeune génération de l'étape 3 ne laissera presque rien de mort au balayage) ; bancs `gc` +3 %, `gcpause` +1,3 %. Test : `tests/st/50-gc.lisp` (objets non déplacés par `gc!`, compactage : racines et graphe relogés, place libre d'un seul tenant, blocs libres réutilisés). Étape 3, **jeune génération** (`15-gc.lisp`) : nursery dans le second bloc `om-other` (disposition : têtes des listes libres, bits de l'ensemble mémorisé, ensemble mémorisé, eden, survivants A et B, réserve d'un monde mort) ; `oop-alloc` alloue par incrément dans l'eden (`[om-free, om-limit)`) ; eden épuisé entre deux points sûrs, ou objet de plus de `young-max` (un huitième de l'eden) : ancien tas (`old-alloc`, zone `[ol-free, ol-limit)`, objet mémorisé : son initialisation ne passe pas par la barrière). Eden par défaut : un seizième du tas, 2 Mo au plus (un tas de moins de 512 Ko garde jusqu'à la moitié de sa taille, 256 Ko au plus : les tests du runtime gardent des objets dans des globales Lisp et ne doivent pas collecter plus tôt qu'avant) ; survivants : un huitième de l'eden chacun. **Collecte mineure** (`gc-minor!`, `gc-minor-inner!`, Cheney) : racines (`gc-map-roots!`), ensemble mémorisé (ou tout l'ancien tas s'il a débordé, ensemble refait), puis survivants recopiés et promus jusqu'à épuisement ; un objet de l'eden va dans l'espace survivant libre (`mn-to`), un survivant qui survit encore ou qui ne tient pas est promu (`old-alloc-raw`, `mn-promoted`) ; bit 4 de la méta = recopié pour un jeune (marqué pour un ancien) ; un jeune remplacé (`becomeForward:`) est suivi vers son remplaçant. Promotion impossible : tas plein (`gc-heap-full!` : trap 2 ; dans un monde, mort et arrêt propre de la collecte). **Barrière d'écriture** `wb!` dans `oop-at-put!` (et `set-oop-class!`, `mark-replaced!`, copie de pointeurs de la prim 96, réécriture d'une référence par le marquage, `STORE_IVAR` et `STORE_GLOBAL` du code traduit par le JIT) : un pointeur jeune écrit dans un objet de l'ancien tas mémorise l'objet (`remember!` : bit dans `rs-bits`, un bit par mot, et adresse dans `rs-data` ; au-delà de `rs-cap` (max(1024, taille / 512)) : `rs-overflow`, la collecte mineure suivante parcourt tout l'ancien tas). `ctx-at-put!` = écriture sans barrière : contextes (empilements, temporaires, `new-context`, `stjit-activate!`), objets qu'on vient d'allouer, entiers ; **un contexte ancien reste toujours mémorisé** (promu ou alloué dans l'ancien tas ; gardé par le filtrage de l'ensemble ; retiré seulement s'il meurt) ; après un clonage de monde, `rs-remember-contexts!`. **Collecte complète** (`gc!`) : collecte mineure, puis marquage de l'ancien tas depuis les racines et les survivants (qui restent dans la nursery, non marqués ; un remplaçant jeune n'est pas marqué), ensemble mémorisé filtré (`rs-keep-marked!` : vivants, contextes ou qui désignent encore un jeune), balayage. Le compactage vide d'abord toute la nursery (`gc-minor-inner! 1` : tout est promu). Points sûrs : `gc-check!` compare `om-free` à `om-mark` (eden presque plein, `gc-set-mark!`) ; `gc-check-slow!` : collecte complète si l'ancien tas ne pourrait pas recevoir toute la nursery en gardant sa réserve (`old-free-bytes` < `gc-want` + taille de la nursery), sinon mineure ; `gc-ensure! n` : n octets dans l'eden (mineure) ou d'un seul tenant dans l'ancien tas. Parcours du tas : ancien tas, eden, survivants (`heap-first`/`heap-after`). Image : la nursery n'est pas écrite (vide après le compactage), l'ensemble mémorisé si. `heap-verify` contrôle aussi la nursery et l'invariant de la barrière (tout ancien objet qui désigne un jeune, et tout contexte ancien, est mémorisé). **Vérification** : `gc-verify` / harnais `ST_GC_VERIFY=1` (avant chaque collecte mineure, tout ancien objet qui désigne un jeune doit être mémorisé, sinon « GC : barrière manquante, objet de classe … ; champs jeunes : … » et trap 9) ; `ST_GC_YOUNG=octets` (taille de l'eden) ; `gc-configure! verify young` (pilote des harnais, après l'image). Statistiques : `minorCollections minorMicroseconds minorMaxMicroseconds promotedBytes edenBytes` dans `Smalltalk gcStats`. Barrières manquantes trouvées en route : `mark-replaced!` (remplaçant jeune d'un ancien objet), réécriture par le marquage vers un remplaçant jeune ; débordement de l'ensemble perdu par le filtrage (corrigé : l'indicateur reste). Mesures (CLI, tas de 64 Mo, eden de 2 Mo) : 1 million de tableaux courts = 55 collectes mineures, **0,3 ms** la dernière (avant : 10 à 25 ms par collecte complète) ; avec 200 000 entrées de dictionnaire vivantes ≈ 3 ms par collecte mineure (avant : 42 à 99 ms) ; bancs inchangés (barrière évitée sur les contextes : avec elle, +5 à +8 %). Validation : suite entière, aussi avec `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` (sauf `99-worldtool`, dont une requête dépasse sa limite de temps virtuel : la vérification compte comme du temps) et `ST_JIT_THRESHOLD=1 ST_GC_YOUNG=65536`. Tests : `tests/st/50-gc.lisp` (jeune recopié puis promu, ancien non déplacé, compactage), `tests/stl/15-gcstats.st`. Étape 4, **cycle incrémental de l'ancien tas** (`15-gc.lisp`) : `gc-phase` 0 repos, 1 marquage, 2 balayage ; un cycle part après une collecte mineure quand la place libre de l'ancien tas passe sous `gc-trigger` (la moitié du tas au départ, puis la moitié de la place libre à la fin de chaque cycle, au moins réserve + 2 × nursery) ; ensuite **chaque collecte mineure fait une tranche** (`gc-incremental-work!` : `gc-mark-budget` = 20 000 objets gris parcourus, ou `gc-sweep-budget` = 4 Mo de tas balayés), et le processus idle aussi (prim 165, `gc-idle-work!` : marquage ou balayage, jamais la remarque). **Marquage** : `gc-start-cycle!` grise les racines et ce que désignent les survivants (pile de marquage `gc-stack`, **propre à chaque monde** : `world-gc-stack`, préallouée, reprise à la remise à zéro — un vecteur partagé avec l'hôte vidait son marquage en cours) ; **barrière d'insertion** : pendant le marquage (`gc-marking`), `wb!` grise toute valeur ancienne écrite (`gc-shade!`) ; la prim 96 reparcourt l'objet (`gc-regray!`) ; un objet arrivé dans l'ancien tas pendant le marquage (alloué, promu) est gris (`gc-color-new!`). **Remarque** (`gc-remark!`, à l'arrêt, ≈ 0,6 ms) : collecte mineure, puis ce qui ne passe pas par la barrière est reparcouru — racines, objets mémorisés **déjà marqués** (contextes : empilements sans barrière ; un contexte mort de l'ensemble ne retient rien), survivants — jusqu'à ce que plus rien ne soit gris ; ensemble mémorisé filtré. **Balayage par tranches** (`gc-sweep-step!`, curseur `sw-pos`, zone libre en cours `sw-run`) : listes vidées à la remarque et refaites derrière le curseur ; la zone d'allocation de l'ancien tas est sautée ; un objet arrivé devant le curseur est noir (il ne sera pas libéré), derrière lui blanc ; une zone d'allocation rendue devant le curseur reste hors des listes (`fl-format!`, le balayage la reprendra) ; faute de place pendant le balayage, l'allocation finit d'abord le balayage (il ne déplace rien : possible hors d'un point sûr). `gc-finish-cycle!` finit un cycle d'un coup (collecte complète, compactage, `heap-verify`) ; **collecte complète** `gc!` = cycle en cours fini, collecte mineure (survivants frais : des survivants d'avant, morts depuis, retiendraient leurs références), puis un cycle complet d'un coup. Points sûrs : place insuffisante dans l'ancien tas (`gc-check-slow!`) → cycle en cours fini, puis collecte complète si cela ne suffit pas. Corrigés au passage : un contexte de l'ancien tas n'est plus recyclé (`ctx-recycle!` : seulement les jeunes ; `ctx-alloc` réécrit la méta, donc la marque) ; `world-dead` est partagée entre l'hôte et ses mondes et restait à 1 dans l'hôte après la mort d'un monde : l'hôte ne collectait plus jusqu'à l'entrée suivante dans un monde (le compactage d'un clonage était sauté) — seul un monde mort courant (`world-cur`) ne collecte plus. Les contextes sont parcourus en entier, pile au-dessus de `sp` comprise : ses vieilles valeurs sont gardées valides par toutes les collectes (limiter à `sp` serait faux : un `run!` imbriqué laisse le `c-sp` de l'appelant en retard). Statistiques : `cycles remarkMaxMicroseconds`. Harnais : `ST_GC_STEP=n` (tranches de n objets et 64 n octets, cycles enchaînés sans attendre ; `gc-configure!` prend un troisième argument, `gc-eager`). Mesures : 400 000 entrées de dictionnaire qui vieillissent puis 1 million de tableaux courts : 83 collectes mineures, un cycle incrémental, remarque 0,65 ms ; limite : un gros tableau ancien mémorisé (stockage du dictionnaire) est reparcouru en entier à chaque collecte mineure (jusqu'à 44 ms ici) — à traiter par un marquage par cartes. Bancs : +0,7 à +1,6 % (drapeau du marquage dans la barrière). Validation : suite entière, aussi sous `ST_GC_STEP=200 ST_GC_YOUNG=65536` et `ST_JIT_THRESHOLD=1 ST_GC_STEP=200 ST_GC_YOUNG=65536`. Test : `tests/st/50-gc.lisp` (valeur blanche écrite dans un objet noir gardée par la barrière, échoue sans elle ; balayage par tranches pendant des allocations). Étape 5, **cartes, compactage, fragmentation** (`15-gc.lisp`) : **marquage par cartes** des gros objets — table `ct-base` dans le second bloc (après l'ensemble mémorisé), un octet par 512 octets de l'ancien tas ; un objet à pointeurs de `ct-min` (256) champs ou plus, pas un contexte (`ct-big?`), mémorisé, n'est relu par la collecte mineure que dans ses cartes marquées (`mn-scan-cards!` : huit cartes propres sautées d'un mot ; une carte entière de l'objet sans jeune après la collecte est effacée, celles des bords, partagées avec un voisin, restent) ; barrière en deux formes : `wb-at! o p v` (case p : sa carte marquée, `remember-at!` ; `oop-at-put!`, `STORE_IVAR` du JIT, réécriture par le marquage) et `wb!` (mot de classe ou petit objet : `rs-add!` seul ; `set-oop-class!`, `mark-replaced!`, `STORE_GLOBAL`) ; `remember!` = mémorisé avec toutes ses cartes (promotion, débordement, compactage) ; `remember-range!` (copie de pointeurs : prim 96, `shallowCopy`). Un objet alloué dans l'ancien tas est mémorisé par `oop-alloc` **après** l'écriture de son en-tête (avant : `old-alloc` lisait la taille d'un en-tête pas encore écrit), sauf un gros objet tout à nil (ses cases ne s'écrivent que par la barrière) — **mais nil est jeune tout au début** (premier objet de l'eden, avant la première collecte mineure) : alors mémorisé aussi. Une entrée de l'ensemble est oubliée dès son parcours si elle ne désigne plus de jeune (plus de second parcours de chaque objet mémorisé, `gc-has-young?`) ; `rs-keep-marked!` lit les cartes (`gc-has-young-any?`) ; la remarque ne relit plus les gros objets mémorisés (seules les écritures de la barrière, qui grise la valeur, les atteignent). Vérification : « GC : carte non marquée » (`ct-missing?`, aussi `heap-verify` −7) ; les morts devant le curseur du balayage ne sont plus contrôlés (faux « contexte ancien non mémorisé » sous `ST_GC_VERIFY=1` seul, déjà présents à l'étape 4). **Compactage de l'ancien tas seul** `gc-compact-old!` (`gc-compact-inner! 0` : la nursery garde ses survivants, leurs champs sont relogés aussi, `cg-reloc-fields!`) : `Smalltalk compact` (prim 266), `gc-ensure!` d'un gros objet sans bloc assez grand, et **fragmentation** : au repos (`gc-phase` 0), assez de place au total mais aucun bloc libre (`fl-largest` : plus haute classe de taille non vide) ni reste de zone d'allocation de `young-max` octets (`gc-fragmented?`, essayé par `gc-check-slow!`) ; `gc-compact!` (nursery vidée d'abord) reste pour le clonage d'un monde et l'image. Promotion sans bloc assez grand : un survivant reste jeune s'il tient encore dans l'espace survivant (avant : tas plein). Statistiques : `compactions largestFreeBytes` dans `Smalltalk gcStats`. Mesure (CLI, tas de 64 Mo ; 400 000 entrées de dictionnaire vieillies, puis 1 million de tableaux courts dont un sur mille rangé dans le dictionnaire) : 134 collectes mineures 1,78 s → 0,04 s (≈ 13 → 0,3 ms chacune) ; programme 3,9 → 2,5 s ; plus longue mineure 53 → 19 ms (agrandissement du dictionnaire : nouveau stockage relu une fois), remarque 46 → 11 ms. Étape 6, **cache de méthodes** : une collecte mineure ne vide plus le cache global ni les caches en ligne du JIT (`mc-epoch`) que si une entrée y désigne un jeune (classe, sélecteur ou méthode : `mc-young`, posé par `mc-store!` et le remplissage d'un cache en ligne) ; rien d'ancien ne bouge à une collecte mineure ; vidé à la remarque (les morts de l'ancien tas vont être libérés et leur place réutilisée), par la collecte complète et le compactage (`gc-after!`). Effet en temps réel non mesurable sur les bancs (`compile`, `dbtree`, `collection`, `fib`, fib 27 + Dictionary : identiques à 1 % près) : avec un eden de 2 Mo les collectes mineures sont rares et une recharge du cache coûte une recherche. Bancs (instructions) : ±0,8 %. Validation : suite entière, aussi sous `ST_GC_VERIFY=1` (programme par programme), `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_GC_STEP=200 ST_GC_YOUNG=65536` et `ST_JIT_THRESHOLD=1 ST_GC_STEP=200 ST_GC_YOUNG=65536`. Tests : `tests/st/50-gc.lisp` (cartes : seule la carte écrite marquée, case relogée, objet oublié une fois le jeune promu ; cache gardé par une mineure, vidé s'il désigne un jeune ; compactage de l'ancien tas avec un survivant qui désigne un objet déplacé), `tests/stl/15-gcstats.st`. **Le plan du GC est terminé** (étapes 0 à 6).

- **becomeForward: rapide** (plan `plan-become`). Étape 1, **mesures** (`bench/realtime/become.st`, temps réel, CLI) : `become-forward!` (`47-reflect.lisp`) marque les anciens remplacés (`mark-replaced!` : bit 5, remplaçant dans le mot de classe, hachage d'identité copié) puis fait **une collecte complète** (`gc-full!`) et vide le cache de méthodes : le coût ne dépend pas du nombre d'objets — 18 ms avec le noyau seul (8 Mo vivants), 80 ms avec 32 Mo vivants, pour 1, 64 ou 1 000 objets, jeunes ou anciens. Base objet : un par lot chargé ou évincé (relecture de 1 000 messages de la discussion par lots de 64 : 741 becomeForward:, 97,6 % du temps).
  Étape 2, **tous jeunes : collecte mineure** (`become-forward!`) : si chaque objet remplacé est dans la nursery, une collecte mineure suffit (toute référence vers un jeune est dans une racine, un objet mémorisé — dont tous les contextes anciens — ou la nursery ; `mn-copy` suit un jeune remplacé) : 18-80 ms → 0,4 ms (1 objet) à 1,3 ms (1 000). Test : `tests/stl/47-become.st` (tableau ancien, temporaires, pile et receveur d'un processus suspendu, bloc, dictionnaire par identité, référence faible, argument d'une primitive, tableau remplacé ; jeunes puis anciens, nombre de collectes complètes ; aussi sous `ST_GC_VERIFY=1`, `ST_GC_STEP=200`, `ST_JIT_THRESHOLD=1`).
  Étape 3, **transfert paresseux** (à la Spur) : un ancien remplacé reste un **transféré** (bit `meta-replaced`, remplaçant dans le mot de classe, champs d'origine intacts) ; `become-forward!` fait une collecte mineure qui réécrit aussi les références vers les transférés anciens (`mn-fix` dans `mn-fwd` : racines, objets mémorisés — donc tous les contextes anciens, receveurs compris —, nursery) et pose **`fwd-live`** (15-gc) ; le reste (champs d'anciens objets non mémorisés) est réécrit par le marquage suivant (`gc-mark-val` suit déjà les remplacés) et, d'ici là, suivi par l'exécution là où elle pourrait rencontrer un transféré : **recherche de méthode** (`lookup` rend -1 quand `fwd-live` et que la « classe » n'en est pas une : le mot de classe d'un transféré n'est jamais une classe, donc jamais un succès des caches, global ou en ligne ; `send!` et `stjit-send!` suivent alors la pile, `fwd-fix-stack!`, et refont l'envoi), **primitives** (`run-prim-dispatch!` : receveur et arguments suivis avant), **`==`** (`SEND_ARITH` de l'interpréteur et du code traduit : comparaison fausse refaite sur les remplaçants, `fwd-same?`), **receveur d'un bloc** activé (`activate!` : `fwd`). **Barrière du marquage** : un transféré écrit dans une case pendant le marquage est remplacé par son remplaçant (`gc-shade-at!` dans `wb-at!` ; `STORE_GLOBAL` du code traduit passe par `wb-at!`) ; `fwd-live` revient à 0 à la fin d'un marquage commencé après le dernier remplacement (`fwd-count`, `fwd-cycle-base`, `gc-remark!`). **Garde-fou** (`fwd-lazy-ok?`, sinon collecte complète comme avant) : aucun ancien que le runtime lit à même la mémoire (contexte, méthode, bloc, symbole, association des globales, caractère, processus, sémaphore, classe) ; aucun remplaçant entier, nil, booléen, caractère ou classe (sauts conditionnels, `ifNil:` en ligne et caches ne suivent pas). Limite : un tableau tenu par une classe ou une méthode (variables d'instance, littéraux) et remplacé serait lu tel quel par le runtime jusqu'au marquage suivant. Mesures : anciens 18-80 ms → 0,4-0,9 ms (le coût d'une collecte mineure ; dans les harnais une mineure coûte ≈ 6,6 ms virtuelles : table des symboles) ; base objet par lots de 64 : 1 000 lectures dans une PersistentList 979 → 328 ms, 1 000 messages 1 683 → 472 ms, relecture des derniers messages de la discussion 26 → 1,5 s ; bancs (instructions) +0,5 à +1,2 % (test de `fwd-live` à chaque primitive). Corrigés au passage (courses révélées par le changement de rythme) : `WeakRegistry>>finalize` (sélection des morts puis des vivants en deux passages : un objet mort entre les deux était retiré sans son action) et `WeakRegistry class>>default` (créé sans masquer : le processus de finalisation et le programme en créaient chacun un, une inscription se perdait) ; `82-chat-presence` (borne des trames élargie), `99-vmworld-nested` (état d'un conteneur qui démarre). Tests : `tests/stl/47-become.st` (référence restée vers l'ancien : `class`, `perform:`, `isNil`, argument d'une méthode, `instVarAt:`, `==` dans les deux sens, `fwd-live` remis à 0 par une collecte ; épreuve : 60 tours de remplacements pendant des copies de références et des allocations, toute référence à jour, `heap-verify`) ; suite entière aussi sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_GC_STEP=200 ST_GC_YOUNG=65536` et `ST_JIT_THRESHOLD=1`.
  Étape 4, **`become:` dans les deux sens** (prim 298 `Array>>primBecome:`, `elementsExchangeIdentityWith:`, `Object>>become:` ; `93-modelpush.st` ; `become-check`, `become-both!` dans `47-reflect.lisp`) : chaque objet échange son identité avec celui de même rang (toute référence vers l'un désigne ensuite l'autre). **Même taille et même format** : contenus (mot de classe et champs) échangés sur place, sans collecte (`become-swap!` : écritures notées par la base objet (`barrier!`), objet ancien mémorisé s'il désigne un jeune (gros objet : toutes ses cartes), regrisé pendant le marquage) ; le **hachage d'identité et les bits du GC restent à l'adresse**, donc à la référence (comme Squeak : une table par identité reste juste). **Formes différentes** : deux copies puis `become-forward!` croisé (a → copie de b, b → copie de a, chaque copie reprend le hachage de l'objet remplacé ; transfert paresseux de l'étape 3, ou collecte complète si le garde-fou le refuse). Refusés : entiers, nil, booléens, classes, objets du runtime (contexte, méthode, bloc, symbole, association, caractère, processus, sémaphore), transférés, un objet deux fois (marque provisoire : bit `meta-escaped`, qui ne sert qu'aux contextes). Mesures (après la compilation du code par le JIT) : 1 000 paires de même forme 4,3 ms, de formes différentes 5,9 ms ; une paire 0,1 / 0,5 ms. Piège (vu dans le test) : un littéral échangé l'est pour toutes les exécutions de la méthode qui le contient. Test : `tests/stl/47-become-both.st` (références des deux côtés : tableau ancien, temporaires, bloc, processus suspendu ; dictionnaire par identité ; chaînes et tableaux de tailles différentes ; classes différentes ; refus ; épreuve : 60 échanges d'objets anciens pendant des copies de références et des allocations, `heap-verify` ; aussi sous `ST_GC_VERIFY=1`, `ST_GC_STEP=200`, `ST_JIT_THRESHOLD=1`, `STL_COMPILER=smalltalk`). **Le plan du become rapide est terminé** (étapes 1 à 4).
- **Changement de forme sans collecte** (suite du become rapide). Étape 1, **mesures** (`bench/realtime/become.st`, `Deployer>>defineClass:…` avec une variable de plus) : `reshape!` (`47-reflect.lisp`, prim 186) fait une collecte complète, parcourt le tas, migre les instances (`reshape-one!` : remplaçant marqué), puis une seconde collecte complète ; 71 ms avec le noyau seul (8 Mo vivants), 230 ms avec 32 Mo, que la classe ait 10 ou 10 000 instances.
  Étape 2, **migration sans collecte** : `reshape!` finit le balayage s'il est en cours (ensuite tout objet du tas, mort ou vivant, ne désigne que des objets alloués : migrer aussi les morts est sans risque), relève et migre les instances, puis les transfère paresseusement (`fwd-forward-lazily!`, partagé avec `become-forward!` : collecte mineure `mn-fix`, `fwd-live`) au lieu de la seconde collecte complète ; classes du runtime (`reshape-lazy-ok?`, `fwd-class-ok?`) : collecte complète ; place insuffisante : collecte complète et nouvel essai. Les transférés d'un changement précédent sont sautés par le parcours (leur mot de classe n'est pas une classe). 71 → 33 ms (noyau seul), 230 → 60 ms (32 Mo vivants). `tests/st/97-reshape.lisp` lit la mémoire : il suit les transférés (`fwd-chase`). Test : `tests/stl/97-reshape-lazy.st` (instances anciennes et jeunes, références restées dans un tableau ancien, valeurs par nom, hachage, dictionnaire par identité, méthodes recompilées sur une ancienne référence, sous-classe, deux changements de suite, aucune collecte complète, `heap-verify` ; aussi sous `ST_GC_VERIFY=1`, `ST_GC_STEP=200`, `ST_JIT_THRESHOLD=1`, `STL_COMPILER=smalltalk`).
  Étape 3, **parcours rapide des instances** : le profil d'un changement de forme (32 Mo vivants) ne montrait plus de collecte, mais le parcours du tas (85 %, ≈ 136 instructions par objet : `heap-after`, `old-skip`, `reshape-index`) ; `reshape-scan!` parcourt directement l'ancien tas (zone d'allocation, bouche-trous et blocs libres sautés), l'eden et les survivants, et compare le mot de classe tout de suite (une seule classe : sans boucle). 32 Mo vivants : 60 → 30-35 ms ; il reste surtout le travail du `Deployer` (vérification des méthodes, recompilation). **Changement de forme sans collecte terminé** (étapes 1 à 3).
- **Collecte complète sans népotisme** (décembre 2026) : `gc!` commençait par une collecte mineure ordinaire, puis le marquage partait des survivants, supposés vivants. Or une mineure prend l'ensemble mémorisé pour racine, morts compris (un contexte échappé promu, par exemple, y reste toujours). Un jeune tenu seulement par un ancien mort survivait donc à `Smalltalk gc`, selon le moment des collectes. Symptôme : `81-weak.st` (finalisation) échouait sous `ST_GC_YOUNG=4194304` dès `HEAD`, et avec la taille par défaut après un changement sans rapport du noyau. `gc!` vide maintenant la nursery dans l'ancien tas (`gc-minor-inner! 2` : tout promu si l'ancien tas a un bloc, sinon le survivant reste jeune, sans tas plein ; `1` reste « nursery vidée exigée », pour le compactage) : le marquage ne part plus que des racines. Test : `tests/stl/81-weak-nepotism.st` : le porteur est promu par trois collectes mineures (`Smalltalk compact` ne promeut pas, c'est `gc-compact-old!`), puis meurt. Deux porteurs, un contexte échappé (toujours mémorisé) et un tableau (mémorisé par la barrière), plus une finalisation (dans des `Eval` à part). Après une seule collecte complète, la référence faible est vidée et l'action exécutée. Le test échoue sur les trois cas sans le changement. `81-weak` sous `ST_GC_YOUNG=4194304` échoue encore sur une autre ligne, comme sur `HEAD` : avec un eden aussi grand, `churn` ne déclenche pas les collectes mineures que le test attend.
- **Tests unitaires du GC en Lisp** (décembre 2026) : l'état du tas construit exactement, sans dépendre du moment des collectes comme les tests Smalltalk ; vivant ou mort lu par une cellule faible. `tests/st/51-gc-full.lisp` (collecte complète) : népotisme (jeune, et jeune déjà survivant, derrière un ancien mort de l'ensemble mémorisé : mort en une seule `gc!` ; échoue avec l'ancien `gc-minor-inner! 0`), témoins vivants (promus, plus mémorisés), nursery vide après `gc!`, cycle mort ancien ↔ jeune, place rendue. `tests/st/52-gc-incremental.lisp` (cycle incrémental) : blanc inaccessible mort, barrière d'une case (blanc écrit dans un noir), `weak-get` qui grise pendant le marquage, copie en bloc + `gc-regray!`, jeune écrit dans un noir (remarque), déchet flottant (survit au cycle, meurt au suivant), allocation ancienne pendant le marquage et le balayage (`gc-color-new!`), marquage par tranches d'un objet entrelacé avec des déplacements de maillons entre deux listes. `52` : aussi un contexte ancien déjà parcouru qui reçoit une valeur blanche sans barrière (relu par la remarque). `tests/st/53-gc-limits.lisp` : ancien tas plein (objets alloués directement dans l'ancien tas avec `young-max` à 0) : `gc!` laisse jeune le survivant sans « tas plein », promu par la collecte mineure qui suit la place rendue (la promotion, au début de `gc!`, ne profite pas de ce que la collecte libère) ; ensemble mémorisé débordé (`rs-cap` réduit) : collecte mineure qui reparcourt l'ancien tas, porteurs morts et vivants, débordement pendant le marquage. `tests/st/54-gc-random.lisp` : test différentiel, mutateur pseudo-aléatoire (allouer, relier, descendre, détacher ; tailles variables) entrelacé avec collectes mineures, tranches du cycle (`gc-configure! 0 8192 4`) et `gc!`, à côté d'un modèle du graphe par identifiants ; toujours : graphe du tas = modèle, cellule faible de chaque atteignable = l'objet ; après `gc!` : morts = inatteignables du modèle exactement, `heap-verify`. Tableau des racines à cartes (`ct-min` cases : la remarque ne le relit pas, seule la barrière protège). 3 × 10 000 pas, < 1 s. Sensibilité vérifiée par mutation de `15-gc.lisp` (11 pannes) : `gc-shade!`, grisage de `weak-get`, `gc-regray!`, `gc-color-new!`, `gc!` sans vider la nursery, repli de `mn-copy` sans place, débordement ignoré, barrière des jeunes absente, ensemble mémorisé vidé après le marquage, remarque sans relire les mémorisés, balayage qui ne coupe pas un bloc libre devant un vivant : chacune fait échouer au moins un test ; le test aléatoire seul en attrape 6 (pas le népotisme, dont la fenêtre est trop étroite : test dirigé de `51`). Remarque : la collecte mineure au début de `gc-remark!` oublie un objet mémorisé qui ne désigne pas de jeune et n'est pas un contexte ; un objet initialisé sans barrière n'est donc protégé que s'il n'y a pas de point sûr entre son allocation et son initialisation (le commentaire de `gc-remark!`, qui citait les « objets initialisés sans barrière » parmi les objets relus, est corrigé : ils sont gris jusque-là).
- **`gc-ensure!` et les gros objets** (décembre 2026) : `oop-alloc` met tout objet de plus de `young-max` octets (un huitième de l'eden) directement dans l'ancien tas, mais `gc-ensure!` ne regardait que la place dans l'eden (et son chemin lent comparait à la taille de l'eden, pas à `young-max`) : un `Array new: 100000` (800 Ko, eden de 1 Mo encore assez libre) partait dans un ancien tas morcelé (1,96 Mo libres, plus grand bloc 670 Ko) → tas plein (trap 2). Symptôme : `88-vatquota.st` sous `ST_JIT_THRESHOLD=1` (job `jit` de la CI), à chaque fois en local ; le JIT ne changeait que le moment des collectes, donc le morcellement. `gc-ensure!` passe maintenant par le chemin lent aussi quand `bytes > young-max` et que la zone d'allocation de l'ancien tas est trop petite ; le chemin lent fait la collecte de l'eden s'il manque de place (comme avant) et, pour un gros objet, garantit une zone d'un seul tenant (listes, sinon `gc!`, sinon compactage — seulement si la place libre totale suffit : un tas qui se remplit n'est pas compacté à chaque objet, l'allocation échoue tout de suite). Même défaut dans `new-too-big?` (prim 41 : un gros objet qui ne tiendrait pas, même après `gc!`, est refusé — erreur ordinaire « cannot instantiate with this size » — au lieu du trap 2) : il comparait à toute la place libre, eden compris, alors qu'un objet de plus de `young-max` va dans l'ancien tas ; le refus ne venait donc que selon le remplissage de l'eden (`88-vathostile.st` : conteneur mort de tas plein normalement, refus sous `ST_GC_STEP=200 ST_GC_YOUNG=65536`). `new-room` : place de l'ancien tas pour un gros objet. Le refus vient maintenant dans tous les modes : `88-vathostile` (tableaux de 800 Ko dans un vat d'un conteneur : promesse rompue, le conteneur survit) et `54-outline-sandbox` (plan refusé, « cannot instantiate with this size ») mis à jour, ainsi que `tests/tui.rs` (`outlines_that_used_to_crash_the_session_are_refused` : même plan, message du refus) ; `54-outline-sandbox` garde 3000 ms (la collecte complète avant le refus parcourt les tableaux déjà alloués : ≈ 380 ms). `date.st` (`testConsecutiveDays`, 2400 jours) dépassait son délai de 5 s sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` (10 à 20 s : chaque collecte mineure vérifie tout l'ancien tas), aussi avant ces changements : `<timeout: 40000>` (retiré ensuite : entrée suivante). Vérifié : `cargo test --release` entier, suite Smalltalk sous `ST_JIT_THRESHOLD=1` et `ST_GC_STEP=200 ST_GC_YOUNG=65536`, bancs. Restent sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, antérieurs (mêmes échecs avec l'ancien `15-gc.lisp` et l'ancien `40-prims.lisp`), non traités : `assistant.st` (5 tests au-delà de leur délai) et `99-worldtool.st` (trap 9) — corrigés ensuite (entrée suivante). Test : `tests/st/53-gc-limits.lisp` (ancien tas en morceaux de 1624 octets, un sur deux vivant ; eden libre ; `gc-ensure!` puis un objet de 4824 octets : compactage, morceaux suivis), qui s'arrête par trap 2 sans la correction.
- **`ST_GC_VERIFY` hors du temps virtuel** (décembre 2026) : sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `gc-verify-remembered!` parcourt tout l'ancien tas avant chaque collecte mineure (plusieurs Mo, des millions d'instructions, à chaque remplissage d'un eden de 64 Ko) ; l'horloge virtuelle des harnais compte les instructions de la VM : ce contrôle faisait dépasser les délais (`assistant.st` : 5 tests au-delà de 5 s ; `99-worldtool.st` : la requête `sendersOf:` du conteneur au-delà de `WorldSession maxMs`, 30 s, puis trap 9 par l'erreur non rattrapée ; `date.st` : 10 à 20 s). Nouvelle op `Sys` `CLOCK_HIDE` (89, traitée par la VM) : `l1` = 1 arrête le temps virtuel de la VM (`Vm::timed` = instructions moins `hidden` et le retrait en cours `hide_from`), `l1` = 0 le reprend ; le temps de l'arbre (`foreign` de la racine, `total` de la file déterministe : `det_add`, `run_det`, `det_round`) ne compte que `timed` ; le compte d'instructions, les budgets (`consume`, `charge`, tranches, limites) et le JIT n'en savent rien ; sans effet en horloge réelle. `gc-verify-remembered!` encadre son parcours (`gc-verify-scan!`) par 89/1 et 89/0. Une première version retirait après coup les instructions faites depuis un `INSTR_COUNT` : un parcours plus long qu'une tranche (10 millions d'instructions dans un conteneur de 16 Mo) avait déjà été compté dans le temps de l'arbre à la fin de la tranche précédente, et la requête de `99-worldtool` dépassait encore ses 30 s ; d'où l'arrêt / reprise. Refusée au Smalltalk (`st-sys-args-ok?`, prim 134 : repli -38) : un programme ne cache pas son temps. `date.st` revient au délai par défaut. Tests : `clock_hide_stops_the_virtual_clock_but_not_the_instruction_count` (`src/vm/tests.rs` : temps arrêté, instructions comptées, valeur refusée, tranche finie pendant le retrait), `tests/stl/50-fs-clockhide.st` (refus côté Smalltalk ; échoue sans la garde). Suite entière verte sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`.
- **Gros tableau refusé à temps** (décembre 2026, trouvé par le workflow `variantes.yml` sous `STL_COMPILER=smalltalk`). `88-vathostile`, section « dans un conteneur » : au lieu de l'erreur ordinaire « cannot instantiate with this size », le conteneur mourait (« tas plein »), avec le compilateur Smalltalk seulement, car ça dépendait de la disposition du tas. En changeant temporairement le code de trap, la mort vient d'`oop-alloc`. `new-too-big?` (prim 41) compare la taille à la place libre **totale** de l'ancien tas, alors qu'il faut un bloc **d'un seul tenant**. Quand `gc-ensure!` (collecte complète, compactage s'il peut suffire) n'en obtenait pas, la primitive allouait quand même, et `old-alloc` rendait 0 (trap 2). Désormais, après `gc-ensure!`, si un objet de l'ancien tas ne tient toujours pas dans la zone d'allocation (`ol-limit - ol-free`), la primitive échoue (repli : erreur ordinaire). Première tentative écartée : réserver la place d'une nursery entière dans `new-room` faisait refuser des allocations légitimes dans un tas de 16 Mo (`81-wire-prims` : gros message de 20 000 éléments, trap 9). `88-vathostile` et `81-wire-prims` passent avec les deux compilateurs.
- **`CLOCK_HIDE` étendu aux budgets** (décembre 2026). Sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `40-stswitch`, `99-vmworld-priority` et `99-vmworld-limits` échouaient à chaque fois. Le parcours de vérification était retiré du temps virtuel, mais il entamait encore les limites d'instructions des conteneurs (`limit=`), leurs budgets (`VM_BUDGET`, `consume`) et leur part du partage pondéré (`charge`), ce qui faussait rapports de priorité, pauses et compilations dans un conteneur. Désormais, tout ce qui est imputé se compte comme le temps virtuel (`Vm::timed`) : `Tick.executed` (la VM et sa file déterministe : `timed` de l'arbre rendu par `det_round`), `consume` et `charge` dans les deux boucles de `pool.rs`, la limite posée par `children.rs` (`child.timed() + budget`). Les tranches elles-mêmes (`run_slice`, `slice_limit`), le compte d'instructions et le JIT n'en savent toujours rien : une tranche peut finir pendant un retrait, et seul ce qui est compté change. Test : `spawn_options_limit_and_withhold_capabilities` (`tests/vmchildren.rs`, quatre placements) : une boucle cachée bien plus longue que `limit=100000` laisse l'enfant répondre, alors que la même boucle visible le fait mourir (l'assertion échoue sans la correction).
- **Parcours du tas par pas, `allInstances` en Smalltalk** (décembre 2026). La prim 189 faisait une
  collecte complète puis deux parcours du tas entier dans une seule primitive : toute la VM attendait,
  compositeur compris. Elle devient un **pas** de parcours de l'ancien tas (`heap-walk-step!`,
  `47-reflect.lisp`), piloté depuis le Smalltalk par `HeapWalker` (`93-modelpush.st`) :
  `Behavior>>allInstances` = `Smalltalk gc`, puis `(HeapWalker on: self) do: [...]`.
  - Le curseur est un objet `[position epoch done filter]`. La position est un objet de l'ancien
    tas, qui ne bouge pas. L'époque vaut `gc-compactions` au départ et `nil` avant le premier pas.
    Après un compactage, le pas échoue (`HeapWalkError`, et `allInstances` recommence, trois fois
    au plus).
  - Chaque pas examine au plus `HeapWalker step` objets (4096). Entre deux pas il y a des points
    sûrs : préemption, collectes, interruptions.
  - Le filtre par classe est fait **par la primitive**, sur le mot de classe : aucun message n'est
    envoyé aux objets parcourus (mandataires, `DbStub`). Ce n'est pas une accélération : sans lui,
    il faudrait envoyer `class` à chaque objet.
  - Un objet rendu n'est jamais mort, puisque le cycle incrémental avance entre deux pas. En
    balayage, sont sautés : un objet non marqué devant `sw-pos`, et la zone libre en cours
    `[sw-run, sw-pos)`. Le curseur ne s'arrête jamais non plus sur un mort : le balayage le
    libérerait dessous.
  - Pendant le marquage, et seulement alors, l'objet rendu est grisé comme par la barrière. Hors
    marquage, `gc-shade!` pose quand même la marque : l'objet passait pour déjà parcouru au cycle
    suivant, ce qu'il désignait était libéré (plantage trouvé en test, d'où la condition `gc-marking`).
  - Sont aussi sautés : les objets remplacés (`becomeForward:`) et les contextes (un contexte du
    recyclage ne doit pas atteindre le Smalltalk).
  - Seul l'ancien tas est parcouru (un objet jeune bouge à chaque collecte mineure), d'où la collecte
    complète au début. Un objet promu pendant le parcours peut être vu ou non.
  - Toujours refusée dans un vat léger (genre 5) : `allInstances` y rend `#()`.
  - Piège rencontré : `nil` est un objet du tas comme un autre. Une position `nil` prise pour « pas
    encore commencé » faisait repartir le parcours du début chaque fois qu'il atteignait `nil`,
    d'où l'époque comme marque de départ.

  Mesures, en temps virtuel, collecte complète comprise :

  | Cas | Ancienne prim 189 | Parcours par pas |
  |---|---|---|
  | `Association allInstances` (1 081 instances) | 56 ms | 74 ms |
  | `Symbol allInstances` (8 974 instances) | 44 ms | 131 ms |

  C'est plus lent (un envoi par instance trouvée), mais préemptible. La collecte complète du début
  est faite par tranches depuis l'étape 5 du chantier des primitives longues (voir plus bas).

  Test `tests/stl/93-heapwalk.st` :
  - instances et sous-classes ; mortes non rendues ;
  - mandataire qui ne reçoit aucun message ; aucun contexte rendu ;
  - pas de 3 objets ; fin du parcours ;
  - erreurs, curseur forgé ;
  - préemption par un processus plus prioritaire pendant `allInstances` ;
  - allocations pendant le parcours, puis `heap-verify`.

  Suite entière sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_GC_STEP=200 ST_GC_YOUNG=65536` et
  `ST_JIT_THRESHOLD=1`. Attendus mis à jour : `38-typesprims` (la primitive déclarée est maintenant
  `HeapWalker>>primWalk:limit:`), `99-appvat-probe`.
- **Collecte complète par tranches** (décembre 2026, chantier « primitives longues », étape 5). `Smalltalk gc` (prim 93) faisait `gc!` d'un bloc : 68 M instructions (680 ms virtuelles) dans le tas de 64 Mo de la CLI, pendant lesquelles rien d'autre ne tournait, et `allInstances` commençait par elle.
  - Prim 349 `SystemDictionary>>primGcStep:` : une tranche bornée.
    - État `nil` : un cycle en cours d'avant l'appel est d'abord fini par tranches, puis la nursery est vidée dans l'ancien tas (`gc-minor-inner! 2`).
    - État `-1` : un cycle neuf commence (`gc-start-cycle!`). Un objet alloué entre ces deux tranches est neuf : il ne désigne aucun mort.
    - Un entier : une tranche de marquage (`gc-full-mark-budget`, 2 500 objets) ou de balayage (`gc-full-sweep-budget`, 512 Ko) par `gc-full-step!`. `true` quand le cycle attendu est fini (ou fini autrement, par une collecte complète de l'allocateur).
    - À la fin : statistiques comme `gc!` (la durée comptée est celle des tranches, `gc-full-steps-time`), finalisations (`gc-note-time!` → `weak-notify!`), `gc-after!`.
  - `Smalltalk gc` boucle en Smalltalk sur cette primitive (`60-stream.st`), avec l'état gardé par l'appelant : deux processus peuvent collecter en même temps. Ce qui était mort à l'appel est libéré au retour. `Smalltalk gcAtOnce` garde la prim 93.
  - Reste d'un bloc : la **remarque** (fin du marquage : collecte mineure, racines, ensemble mémorisé), et les collectes complètes de l'allocateur quand la place manque.

  Mesures (CLI, tas de 64 Mo, instructions de la VM ; par tranche) : vider la nursery 1,4 M, démarrer le cycle 1,7 M, marquage ≈ 1 M, balayage ≈ 0,7 M, remarque 2,9 M ; total 69 M (68 M d'un bloc avant). `Symbol allInstances` : plus long appel 3,7 M au lieu de 68 M.

  `81-weak` fait deux collectes avant la finalisation : sous `ST_JIT_THRESHOLD=1`, une valeur restée au-dessus de `sp` d'une pile vivante retenait l'objet une collecte de plus (même avec `gcAtOnce` : les cadres de la boucle déplacent les cases réutilisées).

  Test : `tests/stl/15-gcsteps.st` : mort à l'appel libéré ; un processus plus prioritaire réveillé par un Delay passe pendant la collecte ; plus long appel de `primGcStep:` sous 4 millions d'instructions ; deux collectes en même temps ; `heap-verify` ; `gcAtOnce`. Suite entière sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_GC_STEP=200 ST_GC_YOUNG=65536`, `ST_JIT_THRESHOLD=1` et `STL_COMPILER=smalltalk`.
- **Autres parcours du tas d'un bloc** (décembre 2026, chantier « primitives longues », étape 6). Chaque parcours qui restait a été revu :
  - **Mesure mémoire des vats** (prim 317 `Vat class>>primRetained:`, `rt-measure!` de `24-vatsym.lisp`) : 83 M instructions dans le harnais (10,8 Mo vivants), 81 M dans la CLI.
    - Ce n'est pas un parcours du tas mais un marquage par accessibilité, qui doit voir un graphe figé : il reste d'un bloc.
    - Il coûte moins cher : les marques sont effacées sur la liste des objets marqués (`rt-seen`) au lieu d'un parcours de tout le tas (18 M), et un filtre d'un mot (`rt-mask`, un bit par adresse) évite la table des frontières pour presque tous les objets. 83 M → 66 M.
    - Le cycle du GC en cours est d'abord fini par tranches (`Smalltalk finishGcCycle`, état -2 de la prim 349 : rien s'il n'y a pas de cycle).
    - La garde (`Vat class>>memoryWatchLoop`) ne prend plus que `memoryCheckShare` % du temps (10 par défaut : elle attend au moins 9 fois la durée de sa dernière mesure, `memoryCheckDelayMs`, `lastMemoryCheckMs`). `88-vatquota` règle 100 % pour garder une mesure toutes les 50 ms.
  - **Recherche d'objet par adresse du miroir Lisp** (`lm-object-at`, `Lisp objectAt:`) : elle ne parcourt que la région qui contient l'adresse (ancien tas, eden ou survivants) et s'arrête au-delà. Outil de mise au point, sans allocation.
  - Gardés d'un bloc, parce qu'un changement de structure doit voir un tas figé : `reshape-safe-scan?` et `class-some-subclass` (`22-verify.lisp`, changement de forme d'une classe et ajout de variables : le changement de forme migre ensuite toutes les instances d'un bloc), et la remise à zéro des traductions du JIT du fuzz (`59-fuzz.lisp`, mise au point).

  Test : `tests/stl/24-heapwalks.st` (objets de l'ancien tas, jeunes, adresse au milieu d'un objet, hors du tas ; `finishGcCycle` avec et sans cycle ; rythme de la garde).

- **Points sûrs vérifiés statiquement** (plan Lisp outillé, étape 2, 2026-12-07 ; détails dans [lisp.md](lisp.md)) : `lisp --lint` signale un local d'objet relu après un appel qui peut collecter ; déclarations `(declare …)` en tête des points sûrs de `15-gc.lisp`. Ajouts : racine `prim-method` (méthode de la primitive en cours d'envoi, relue pour activer son repli après une collecte) ; compteur `gc-moves` (collecte mineure, compactage) pour une adresse gardée seulement pour une comparaison.

- **Échecs des variantes du GC corrigés** (2026-12-08). Trois défauts, tous antérieurs, qui faisaient échouer le job des variantes (`variantes.yml`) :
  - **Faux positif du vérificateur** (« GC : contexte ancien non mémorisé », trap 9, sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`). Une tranche de balayage avance `sw-pos` sans libérer la suite de morts en cours (`[sw-run, sw-pos)`, libérée au prochain vivant). Ces morts sont derrière le curseur, non marqués, et sortis de l'ensemble mémorisé à la remarque : un contexte mort dans cette zone passait pour un contexte vivant oublié. `gc-verify-scan!` ne contrôle plus cette zone (même prédicat que `heap-walk-dead?` du parcours du tas). Le défaut dépendait de la disposition du tas : seul le binaire entier le montrait, jusqu'à ce que `93-heapwalk` le reproduise seul. Réduit à une collecte complète suivie de la troisième partie de ce test (allocations pendant un parcours par petits pas). Le GC lui-même était juste.
  - **Tas plein pendant le marquage** (`37-karatsuba`, `37-largeint-steps` sous `ST_GC_STEP=200 ST_GC_YOUNG=65536`, trap 2 avec 39 Ko libres sur 16 Mo). Les gros objets (grands entiers) vont directement dans l'ancien tas : ils ne remplissent pas l'eden, donc ne déclenchent ni collecte mineure, ni le travail incrémental qui la suit, ni le contrôle de la réserve des points sûrs. Avec des pas de marquage minuscules, ils entamaient la réserve avant la fin du marquage, et la remarque (collecte mineure qui promeut) n'avait plus de place alors que l'ancien tas était plein de morts pas encore balayés.
    - **Fin de cycle au point sûr** : un gros objet alloué pendant un cycle qui laisserait moins de deux fois la réserve (`gc-want` + nursery) pose une note (`gc-reserve-due`) et abaisse `om-mark` ; le point sûr suivant (`gc-check!`, avant l'envoi suivant, hors de toute primitive) prend le chemin lent et, eden pas plein, finit le cycle (`gc-reserve-run!`) au lieu d'une collecte mineure. Rien d'autre : seulement ce cas, rare. Au plus une fin de cycle par réserve allouée en gros objets (`gc-reserve-spent`) : dans un tas qui reste près de la réserve, plein de vivants, avec des cycles qui s'enchaînent (`ST_GC_STEP=200`), chaque gros objet (tampons TLS) refaisait un marquage entier ; `82-chat-db` se bloquait (35 requêtes au-delà des 10 s virtuelles du contrôle du débit : le serveur ne répondait pas « slow down », le client attendait sans fin, interblocage).
    - **Essais retirés**, chacun pour un test qui basculait :
      - le travail fait dans `gc-ensure!`, donc dans la primitive : la primitive des grands entiers faisait parfois la remarque entière, voire tout le reste du marquage (`37-karatsuba` : « aucun appel de primitive au-delà de 1 M d'instructions » ; sous `ST_GC_STEP=200`, `93-heapwalk`, `92-wmsg`, `88-vatquota`, `99-vmworld-limits`, `99-vmworld-priority` dans la CI). Une primitive doit rester courte : la préemption n'a jamais lieu dedans ;
      - le chemin lent à chaque gros objet, avec des pas de marquage proportionnels à sa taille : même vide, ce passage changeait le partage du temps entre conteneurs (`99-vmworld-priority` : rapport 70 au lieu de 12 à 24) ;
      - au repos, lancer un cycle (près de la réserve, ou sous `gc-trigger`), ou faire une collecte complète : dans les petits tas presque pleins de vivants (`54-outline-sandbox`, `88-vatquota`), les collectes s'enchaînent sans fin (arrêt par le délai au lieu de « mémoire épuisée ») ;
      - compter les octets des gros objets comme s'ils remplissaient l'eden (collecte mineure quand ils font un eden) : six tests de rythme basculent ;
      - dans `gc!`, un cycle avant de vider la nursery, ou une promotion partielle : la promotion manque de place un peu plus loin (remarque).
    - **Profileur** : le plus long appel d'une primitive (`longestPrimitives`) comptait les collectes faites pendant l'appel (une `gc!` pour un gros objet sans bloc libre), que son total retirait déjà (arcs du GC à part) : les deux les retirent maintenant.
    - **Reste** : sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `37-karatsuba` et `37-largeint-steps` tombent en tas plein. Au repos, les gros objets morts remplissent l'ancien tas sans qu'aucun cycle ne parte, et la promotion du début de `gc!` n'a plus de place. La correction demande de revoir le rythme du GC et les tests qui en dépendent : plan « mémoire » (dette d'allocation payée par qui alloue, alerte avant tas plein, emballement), entrées suivantes.
  - **Durées du profileur en temps virtuel** (`15-gcsteps` sous `ST_GC_VERIFY=1`). La vérification du tas tourne dans les tranches de `Smalltalk gc` ; elle est sortie du temps virtuel (`CLOCK_HIDE`) mais le profileur comptait les instructions brutes, et une tranche dépassait les 4 millions d'instructions du test. L'op `INSTR_COUNT` (74) rend avec `l1 = 2` le temps virtuel (`Vm::timed` : travail facturé compris, sans les instructions cachées) ; le profileur s'en sert (`instr-count`, `57-profile.lisp`). Hors `ST_GC_VERIFY`, rien n'est caché : mesures inchangées.

  Le délai de `TutorialTest>>testWorkspaceUsesTheOriginalSourceAndOwnReceiver` passe de 20 à 60 s : sous `ST_GC_STEP=200`, son do-it prend à lui seul 13,6 s virtuelles.

  Tests : suite entière, et sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_GC_STEP=200 ST_GC_YOUNG=65536`, `STL_COMPILER=smalltalk`, `ST_JIT_THRESHOLD=1`.

  Deux tests qui dépendaient du rythme, mis en évidence par ces changements :
  - `the_desktop_stays_responsive_during_long_primitives` (`tests/tui.rs`) programmait ses touches en temps absolu (5 s, 14 s) alors que l'image du noyau démarre à ≈ 30 s de son horloge : tout, Ctrl-Q compris, était dû dès le départ, et le test se jouait sur une course entre la fin de l'évaluation du second Workspace et la fermeture du bureau. Une sonde l'a montré : sur master comme sur la branche, le second Workspace n'évalue qu'≈ 20 s après le départ (frappe simulée des deux Workspaces), sans blocage. Instants maintenant comptés par `at()`, comme les autres tests du bureau. C'est le test qui « basculait selon la disposition du tas » pendant le plan « sans globales, primitives explicites ».
  - `88-vatnavigation` lisait l'état d'un processus juste après l'avoir repris (`#ready` ou `#waiting` selon la fin de la tranche, sous `ST_JIT_THRESHOLD=1`) : il le laisse maintenant revenir à son `wait` (au plus 100 `Processor yield`).
- **Plan « mémoire : coût du GC et alerte de tas plein »** (2026-12-08). Constats d'après les échecs ci-dessus : le travail du GC n'est facturé à personne de façon juste (une collecte tombe dans la tranche de qui passe le point sûr, son coût dépend de tout le tas) ; les gros objets échappent au rythme du GC ; un tas plein arrête l'hôte (trap 2) sans prévenir ; un petit tas plein de vivants collecte sans fin. Étapes, révisées le 2026-12-09 après mesure (le travail du GC suit vivant ÷ place libre : `15-gcbig`, 400 tableaux de 400 Ko vite morts, 36 collectes complètes dans un tas fixe de 16 Mo, 7 dans 32 Mo, 2 dans 64 Mo, aucune dans 256 Mo) : 0 mesure ; 1 tas extensible vers un objectif souple ; 2 le GC seulement borné dans les trois primitives d'allocation (`basicNew`, `basicNew:`, `shallowCopy`), le travail sans borne dans leur repli Smalltalk (à la Squeak), une collecte mineure au plus dans les autres ; 3 facturation par processus et par vat ; 4 alerte près du maximum ; 5 emballement ; 6 réserve de secours ; 7 conteneurs ; 8 pauses bornées (région des gros objets sans déplacement, gros objets jeunes, barrière « snapshot at the beginning ») ; 9 outils et guide. Essais abandonnés pour la dette d'allocation, d'après `15-gcbig` : payée au point sûr après chaque eden (1 collecte complète, mais 5,4 milliards d'instructions au lieu de 2,7 et une pause au point sûr qui basculait les tests de rythme), plafonnée à quelques pas (33 collectes complètes), payée par objet (44) ; un cycle incrémental ne rend que les morts d'avant son départ, et dans un tas à moitié vivant, supprimer les pauses coûte au moins deux fois plus de travail : la taille du tas règle bien plus.
  - **Étape 0, mesure.** `gc-check-slow!` et `gc-ensure-slow!` (tout le travail du GC fait par l'allocation : collectes mineures, travail incrémental qui les suit, fins de cycle, collectes complètes de l'allocateur) comptent leurs instructions virtuelles (`INSTR_COUNT`, `l1 = 2` : déterministe, sans le temps caché par `CLOCK_HIDE`) : au total (`gc-work-total`, `Smalltalk gcStats at: #gcInstructions`) et au processus qui le fait (champ `gcWork`, 14, ajouté à la fin de `Process` : `Process>>gcInstructions` ; en lecture seule pour le Smalltalk par la règle des champs du runtime d'un processus, `vf-ro?`). Les collectes demandées (`Smalltalk gc`, `gcAtOnce`) n'y comptent pas : leur appelant les paie comme du calcul. Le balayage compte les octets des morts qu'il rend (`gc-freed-cycle`, éléments de genre 2 de `hp-kind`) ; `#lastCycleFreedBytes` = ceux du dernier cycle fini (un cycle qui rend peu dans un tas presque plein : signe d'emballement, étape 4). Test : `tests/stl/15-gcstats.st` (le travail augmente avec l'allocation, la part du processus en est une partie, une collecte demandée ne compte pas, un cycle rend au moins la place de vingt gros tableaux morts ; il faut finir avant le cycle parti pendant leur allocation, qui en rendrait une partie ; le champ est refusé en écriture).
  - **Étape 1, tas extensible vers un objectif souple** (à la Go). L'ancien tas est réservé à sa taille maximale (`sth-max` ; seules les pages touchées coûtent) et n'en occupe que `[sth-base, sth-end)`. `heap-grow!` recule `sth-end` par 64 Ko : rien ne bouge, possible hors d'un point sûr ; la place gagnée prolonge la zone d'allocation si elle finit là, sinon devient un bloc libre (hors des listes pendant un balayage, qui va jusqu'à `sth-end` relu et la reprendra). Le tas grandit après chaque cycle vers `gc-goal-factor` (4) fois l'occupé (`heap-grow-to-goal!`, dans `gc-sweep-done!`), et en dernier recours quand une allocation de l'ancien tas échoue (`old-alloc-raw` : d'un quart, au moins la taille demandée ; un gros objet sans bloc après la collecte complète, avant le compactage) au lieu du tas plein. La réserve suit la taille actuelle (`gc-reserve-setup!`), l'eden la taille de départ (le rythme des collectes mineures ne change pas). Bitmap de l'ensemble mémorisé et cartes : dimensionnés pour la taille maximale. Image et clonage d'un monde : la place réservée n'est pas copiée (`heap-reserved-skip!`) ; un conteneur cloné garde la taille de l'hôte au clonage, sans grandir (étape 7). Taille de départ `gc-heap-initial` (0 : toute la place, le tas ne grandit pas : conteneurs neufs, page web) : CLI `--heap` (défaut 64 Mo) et `--heap-max` (défaut 4 × `--heap` ; mémoire Lisp dimensionnée pour lui) ; harnais : 16 Mo, au plus 64 Mo (mémoire Lisp des tests du bureau et du REPL portée à 256 Mo, comme les autres). `Smalltalk gcStats` : `#heapBytes` est la taille actuelle, nouvelles clés `#heapMaxBytes`, `#heapGrowths`. `new-room` (prim 41) compte la place que le tas peut encore prendre. Mesures (`15-gcbig`) : 36 → 4 collectes complètes dans le harnais. Corrigés : sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `37-karatsuba` et `37-largeint-steps` ne tombent plus en tas plein. Tests : `tests/stl/15-gcbig.st` (moins de 10 collectes complètes, le tas a grandi sans dépasser son maximum), `23-bigstring` (la chaîne trop grande l'est maintenant pour la taille maximale : 100 Mo).
  - **Étape 2, le GC seulement borné dans les primitives.** Dans une primitive (`gc-ensure!`), plus que du travail borné : collecte mineure, un pas du cycle, départ d'un cycle, croissance de l'ancien tas (`gc-promote-room!` : place pour promouvoir la nursery en gardant la réserve, ou un bloc d'un seul tenant si l'ancien tas est morcelé ; `gc-big-room!` : un gros objet sans bloc fait avancer le cycle d'un pas, ou le fait partir, puis le tas grandit de sa taille, à la Go : le tas dépasse son objectif le temps d'un cycle). Le travail sans borne (fin d'un cycle entier, collecte complète, compactage) n'est fait dans une primitive que lorsque l'ancien tas a atteint sa taille maximale ; jamais par les trois primitives d'allocation, `basicNew` (40), `basicNew:` (41) et `shallowCopy` (95), qui passent par `gc-ensure-bounded!` : faute de place, elles échouent (`gc-alloc-failed`) et leur repli (`Object>>collectAfterFailedAllocation` → `Smalltalk collectAfterFailedAllocation`, prim 349 avec -3 : « la dernière allocation a-t-elle échoué faute de place ? ») collecte par tranches préemptibles (`Smalltalk gc`) et refait l'essai, deux fois de suite au plus, puis l'erreur ordinaire (à la Squeak, `handleFailingBasicNew:`). `new-too-big?` ne collecte plus : seulement « plus grand que le tas à sa taille maximale ». Mesures (`15-gcbig`, CLI, tas de départ 16 Mo) : 0 collecte complète (4 avant l'étape, 36 avant l'étape 1), 4 cycles incrémentaux, tas à 54 Mo ; tas fixe de 16 Mo : les 36 collectes complètes se font en Smalltalk, préemptibles. Cliquet de l'inventaire (`tests/sunit/inventory.st`) : `#serviceMethods` 765 → 766, une seule méthode (`Object>>collectAfterFailedAllocation`) nomme le service `Smalltalk` pour les trois replis (un appel côté classe de la prim 349 aurait ajouté une méthode à primitive, autre cliquet). Test : `tests/stl/15-gcfallback.st` (40 Mo vivants, 80 Mo de morts : tas à son maximum ; 24 Mo qui ne tiennent pas même après collecte : erreur ordinaire ; les 40 Mo rendus, le repli collecte et le second essai réussit). Correctif (2026-12-09) : après un échec en mode borné, `gc-ensure-ok` restait à 0 jusqu'à la primitive d'allocation suivante, et un `gc-ensure!` ordinaire (une autre primitive) sautait alors la recherche de place d'un gros objet ; `gc-ensure-bounded!` le remet à 1.
  - **Étape 3, le GC facturé au vat.** Le travail du GC fait par l'allocation (instructions virtuelles de l'étape 0) s'ajoute aussi au vat du processus qui alloue : champ `gcWork` de `Vat` (dernier ivar, indice 12, `vat-gcwork` dans `15-gc.lisp`, écrit par le runtime : champ structurel permis par `22-verify.lisp`). `Vat>>gcInstructions` le lit ; `maxGcInstructions:` (hôte seulement, `checkHost`) fixe un plafond, vérifié après chaque tour (`checkGcQuota`, depuis `runTurns` et `loop`) : au-delà, le vat s'arrête comme pour ses autres quotas (`stopForQuota:` « GC quota of the vat exceeded »). Le travail d'un tour qui alloue beaucoup ne retombe plus sur l'hôte ou sur le vat qui a le malheur d'être là au moment de la collecte. Test : `tests/stl/88-vatgc.st` (vat neuf à 0, un tour qui alloue est facturé, plafond refusé depuis le vat, plafond dépassé : vat arrêté avec la raison), sous les trois variantes.
  - **Étape 4, alerte de mémoire basse.** À la fin de chaque cycle (`gc-sweep-done!`, par où passent aussi les collectes complètes), `low-space-check!` rapporte l'occupé de l'ancien tas (vivants et objets alloués pendant le cycle) à sa taille **maximale**, pas à l'objectif (le tas grandit jusque-là sans danger) ; un seuil franchi en montant (niveau 1 : 75 %, 2 : 90 %) signale `low-space-sem` (racine, comme `weak-sem` : sans préemption, possible dans une primitive) ; redescendu sous 60 %, l'alerte est réarmée (un tas qui oscille autour d'un seuil n'alerte pas à chaque cycle). Pas de primitive nouvelle : la prim 349 accepte un `Semaphore` (l'enregistre, rend l'ancien) et -4 (plus aucun) ; `gcStats` passe à 23 cases (`#heapOccupancy` en %, `#lowSpaceLevel`). Côté Smalltalk, `81-lowspace.st` : `LowSpaceWatcher start` crée un processus de priorité 7 (au-dessus du compositeur du bureau) qui attend le sémaphore et appelle ses abonnés (`when: [:level :pct | ]`, `remove:`) ou, sans abonné, écrit au Transcript ; au niveau 2 (`interrupting`, vrai par défaut), le processus qui a le plus alloué depuis l'alerte précédente (`Process>>allocatedBytes`, parmi les priorités 1 à 5 : ni le veilleur, ni le compositeur) reçoit une `LowSpaceError` (reprenable), ou une `VatQuotaError` s'il est dans un vat léger (son tour échoue). Le veilleur est créé par `start`, pas par le runtime ni par un handler d'interruption : un processus hérite du vat de son créateur, et un processus de plus à chaque démarrage changerait la liste des processus de tous les tests ; il est lancé avec les sessions interactives (`st-repl!`, `st-gui!`, après `enableInterrupts`), et `Desktop class>>open` l'affiche en notification (`#warning`, `#error` au niveau 2) le temps que le bureau tourne. Un conteneur oublie l'alerte de l'hôte (`vmw-child-reset!`, `LowSpaceWatcher resetAfterCopy` ; la sienne viendra à l'étape 7). Tout l'état est dans une instance (`LowSpaceWatcher current`, une seule variable de classe partagée) ; les services par une méthode chacun. Cliquets de l'inventaire : `#serviceMethods` 766 → 770, `#writtenClassVariables` 199 → 200. Test : `tests/stl/81-lowspace.st` (montants calculés d'après `#heapMaxBytes` et l'occupé du noyau : niveau 1 à 80 %, pas de seconde alerte au cycle suivant, niveau 2 à 92 % avec le processus du test interrompu, réarmement sous 60 %, nouvelle alerte ensuite), sous les variantes GC, JIT et compilateur Smalltalk.
  - **Étape 5, emballement** (« GC overhead limit » de la JVM). Un tas presque plein de vivants, à sa taille maximale, collecte sans fin : chaque cycle rend presque rien, et l'allocation suivante relance un cycle. `low-space-check!` le reconnaît entre deux fins de cycle : le tas à sa taille maximale, au moins la moitié des instructions passées au GC, et moins de 10 % du maximum rendus par le cycle, deux cycles de suite. On a alors le niveau 3, signalé comme les seuils : le veilleur prévient (« GC emballé : tas à son maximum… »), et interrompt comme au niveau 2. L'alerte est réarmée dès qu'un cycle sort de ce cas. Le travail compté est celui du GC fait par l'allocation (`gc-work-total`) et celui des tranches de `Smalltalk gc` quand elles servent le repli d'une primitive d'allocation qui a échoué (`gc-alloc-retries`, `gc-fallback-work`). Une collecte demandée exprès n'en est pas un : deux `Smalltalk gc` de suite, sans rien allouer entre eux, donnaient un faux niveau 3 dans `81-lowspace`. Test : `tests/stl/81-lowspacerunaway.st`. Le tas est rempli à 93 % (niveau 2), puis des tableaux de 400 Ko sont jetés un à un : le niveau 3 arrive en moins de 400 tableaux. Tout rendu, on revient au niveau 0. Vérifié sous les variantes GC, JIT et compilateur Smalltalk.
  - **Étape 6, réserve de secours.** Une quantité de place, max(1 Mo, 1/32 du maximum, 2 × la nursery) (2,6 Mo dans les harnais), est gardée pour le code qui réagit à l'alerte. La croissance ordinaire de l'ancien tas (objectif, place de promotion, gros objets : `heap-grow!`) s'arrête avant elle. Elle est entamée en deux endroits :
    - au début d'une collecte mineure (`gc-minor-room!`), quand la place libre hors de la réserve, croissance possible comprise, ne couvre plus toute la nursery : le tas grandit alors de toute la nursery d'un seul tenant. C'est le point de non-retour : en pleine promotion il est trop tard, et une collecte complète commence aussi par une mineure. Le premier essai entamait la réserve au dernier recours d'`old-alloc-raw`, pendant la promotion : tas plein dans la même collecte ;
    - par le dernier recours d'`old-alloc-raw` (`old-grow-for!`).

    L'entame signale le niveau 4 (« Mémoire épuisée : réserve de secours entamée »), qui reste affiché jusqu'au réarmement (une fin de cycle le recalculait à 2 avant que le veilleur ne le lise). La réserve est réarmée sous 60 %. Comme l'ancien tas ne rétrécit jamais, elle est une quantité de place libre et non une zone d'adresses : un tas déjà grandi jusqu'au bout la garde dans sa place libre. Seulement pour un tas qui grandit : rien pour un tas fixe ni pour un conteneur (`low-space-spare-on` à 0 dans `vmw-child-reset!`). `gcStats` : `#lowSpaceSpareBytes` (0 : entamée, ou tas fixe).

    Le signal de l'alerte est maintenant différé (`low-space-due`, `low-space-notify!` après une collecte, à la fin des chemins lents et des tranches de `Smalltalk gc`). Une fin de cycle peut tomber au milieu d'une promotion, et l'étape 4 signalait le sémaphore à ce moment-là. L'emballement compte « au maximum » dès que le tas ne peut plus grandir ordinairement : avec la réserve, `sth-end` n'atteint plus `sth-max`, et le niveau 3 ne venait plus, alors que la trace montrait 99,9 % des instructions au GC pour 2 % rendus par cycle.

    Tests :
    - `tests/stl/81-lowspacespare.st` : des vivants de 40 Ko jusqu'au niveau 4, le tas dans la réserve, réarmement, puis un second remplissage une fois le tas grandi jusqu'au bout ;
    - `81-lowspacerunaway` refait : 87 % de vivants et des tableaux de 40 Ko gardés le temps de 40 autres (promus, puis morts dans l'ancien tas). À 93 % avec des déchets de 400 Ko, la réserve partait avant l'emballement : le mutateur allait plus vite que le cycle.
    Corrections trouvées en lançant tous les programmes sous les variantes. Le cache du JIT est partagé par les programmes d'un même lancement : une compilation trouvée dans le cache saute le travail du compilateur, donc des instructions. Le rythme du GC dépend ainsi des autres programmes, et un test sensible au rythme ne casse que dans la suite entière (`88-vathostile`, `99-worldtool`, déjà en échec dans les variantes avant l'étape 3).
    - **Repli.** Quand le repli d'une primitive d'allocation a épuisé ses essais, il entame la réserve (niveau 4) et fait un dernier essai (prim 349 avec -3).
    - **Gros objets.** Les primitives bornées ne prennent pas la réserve pour un gros objet, même quand le tas, grandi jusqu'au bout, la garde dans sa place libre : sous `ST_GC_YOUNG=65536`, des tableaux de 40 Ko la vidaient sans alerte.
    - **Mineure.** `gc-minor-room!` exige ce que la nursery contient (eden utilisé et survivants), pas toute sa taille : avec des déchets qui ne passent pas par l'eden, la réserve partait trop tôt.
    - **Emballement.** Les collectes demandées exprès ne comptent pas (le GC y domine par construction : il marque tout le noyau). Une fenêtre où le programme a alloué moins de 1 % du maximum est neutre et continue jusqu'au cycle suivant : `Smalltalk gc` fait deux cycles, dont un sans allocation. Un cycle qui rend au moins 10 %, ou un tas qui peut encore grandir, remet le compte à zéro. Il faut trois fenêtres de suite, pas deux.
    - **Tests.**
      - `81-lowspace` garde des chaînes, sans champ à marquer, pour ne tester que les seuils.
      - `81-lowspacerunaway` remplit à 90 % : chaque déchet de 400 Ko qui ne tient pas passe par le repli.
      - `88-vatgc` alloue moins et attend 30 s : 5 s virtuelles ne suffisaient pas sous `ST_GC_STEP` dans la suite entière.
  - **Étape 7, conteneurs.** Un conteneur cloné prenait la taille que l'ancien tas de l'hôte avait atteinte en grandissant (47 Mo dans les harnais au lieu des 16 Mo d'avant l'étape 1), sans pouvoir grandir. Une récursion sans fin y allait donc trois fois plus loin, et sa mort de tas plein était neuf fois plus lente (chaque collecte mineure reparcourt les contextes anciens) : `88-vathostile` et `99-worldtool` dépassaient leur délai sous les variantes GC de la CI depuis l'étape 1.
    - **Taille.** `vmw-child-shrink!` ramène l'ancien tas de l'enfant au plus grand de : la taille de départ de l'hôte (`gc-heap-initial`), deux fois son occupé plus deux nurseries (objectif à la Go, plus serré que celui de l'hôte : le noyau seul prend les deux tiers de 16 Mo, et `99-world-limits` mourait de tas plein avant son quota de mémoire Lisp), sa zone d'allocation plus deux nurseries. Seulement quand sa zone d'allocation (non copiée) est à la fin du tas et qu'aucun balayage n'est passé au-delà de son début ; sinon il garde la taille héritée. Le conteneur ne grandit toujours pas.
    - **Emballement mortel.** Un conteneur n'a ni veilleur ni réserve de secours : un emballement (niveau 3) y est mortel comme le tas plein (`gc-runaway-fatal`, au moment du signal différé, hors d'une collecte). L'hôte le voit à la mort du conteneur, sans collecter sans fin jusqu'au délai.
    - **Reste à faire.** Une alerte remontée à l'hôte par le lien avant la mort, un objectif et un maximum réglables par conteneur.
    - **Test.** `tests/stl/99-vmworld-heap.st` : l'hôte grandi au-delà de 32 Mo, un conteneur cloné garde au moins 16 Mo, moins que l'hôte et sans croissance, sans réserve ni veilleur ; rempli de vivants, il meurt de tas plein et l'hôte continue. Tous les programmes passent sous `ST_GC_STEP=200 ST_GC_YOUNG=65536`, `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` et `ST_JIT_THRESHOLD=1`.
  - **Étape 9, outils et guide.**
    - `Smalltalk memoryReport` donne aussi `#heapMaxBytes`, `#heapOccupancy`, `#lowSpaceLevel`, `#lowSpaceSpareBytes` et `#gcInstructions` (vérifié par `tests/sunit/lispmemory.st`).
    - Nouveau guide `docs/memoire.md` : `--heap` et `--heap-max`, clés de `gcStats`, allocations qui échouent et leur repli, niveaux de l'alerte et `LowSpaceWatcher`, quota de GC des vats, tas des conteneurs.
    - Dans `AGENTS.md` : le guide, et le piège du cache du JIT partagé par les programmes d'un même lancement.
    - L'étape 8 (pauses bornées : région des gros objets sans déplacement, barrière de Yuasa, test de la plus longue pause) reste à faire plus tard, mesures à l'appui, comme prévu par le plan.
  - **Étape 8.0, mesure des pauses.** Plus longue pause de chaque genre, en instructions virtuelles (`instr-count`, déterministes dans les harnais), dans `Smalltalk gcStats` : `#maxPauseInstructions` (chemin lent de l'allocation, ce que voit le processus qui alloue), `#minorMaxInstructions`, `#remarkMaxInstructions`, `#stepMaxInstructions` (pas du cycle après une mineure, remarque comprise), `#fullMaxInstructions` (`gc!`), `#compactMaxInstructions`, `#sliceMaxInstructions` (tranche de `Smalltalk gc`), et `#rememberedMax` (plus grand ensemble mémorisé parcouru par une mineure). `Smalltalk resetGcPauses` (prim 349, code -5, pas de primitive nouvelle) les remet à zéro pour mesurer sans le démarrage.
    - **Banc** `bench/realtime/gcpauses.st` (un scénario par lancement, `GCPAUSE=…`, CLI, tas de départ 64 Mo). Plus longues pauses en instructions :

      | Scénario | chemin lent | mineure | remarque | pas | mémorisés | durée |
      |---|---|---|---|---|---|---|
      | small (objets courts) | 1,6 M | 1,6 M | – | 25 | 202 | 4,1 s |
      | old (40 Mo vivants, puis objets courts) | 276 M | 34 M | 39 M | 87 M | 226 | 10,2 s |
      | big (gros objets morts jeunes) | 69 M | 1,4 M | 3,0 M | 10,9 M | 199 | 0,8 s |
      | bigint (Karatsuba) | 1,4 M | 1,4 M | – | 25 | 321 | 1,9 s |
      | deep (allocation au fond de 20 000 appels) | 21 M | 21 M | – | 25 | 20 200 | 3,1 s |
      | mutate (graphe ancien modifié pendant le marquage) | 945 M | 64 M | 85 M | 15 M | 55 912 | 15,7 s |

    - **Lecture des chiffres.**
      - La pire pause, de loin, est la fin d'un cycle faite d'un bloc dans le chemin lent quand l'ancien tas manque de place (`gc-check-slow-run-eden!` → `gc-finish-cycle!`) : 276 M et 945 M (sous-étape 8.5).
      - Viennent ensuite la remarque (39 à 85 M, sous-étape 8.4) et des pas du cycle trop gros (87 M).
      - Une récursion profonde multiplie par 13 chaque mineure : tous les contextes anciens sont reparcourus (sous-étape 8.3).
      - Les gros objets morts jeunes coûtent surtout des cycles (19 pour 11 mineures), pas des pauses (sous-étapes 8.1 et 8.2).
    - **Test.** `tests/stl/15-gcstats.st` : chaque genre a une pause après une mineure, une tranche, une collecte complète et un compactage ; le chemin lent contient la mineure.
  - **Étape 8.5, pauses du chemin lent** (faite avant 8.1-8.4 : la pire pause mesurée en 8.0). Trois changements :
    - **Croissance avant la fin de cycle.** Quand l'ancien tas manque de place pour la promotion, `gc-check-slow-run-eden!` le fait d'abord grandir (rien ne bouge), avec de la marge (un huitième du tas et quatre nurseries) : sinon le pas d'assistance, qui peut finir le marquage par la remarque et donc promouvoir, reprenait aussitôt la place gagnée et le cycle était quand même fini d'un bloc. La fin de cycle d'un bloc et la collecte complète ne restent qu'au maximum du tas.
    - **Cadence, l'« assist » de Go** (`gc-pace-start!`, `gc-pace-budget`).
      - Au départ d'un cycle, il retient la place qu'il peut prendre : la moitié de la place libre et de la croissance possible.
      - À chaque pas, la part de cette place prise depuis le pas précédent (octets alloués dans l'ancien tas, `gc-old-alloc` : promotions, gros objets) fait deux fois la même part du travail du cycle : objets marqués par le cycle précédent (au premier, un par 64 octets occupés), octets à balayer.
      - Le pas de base reste le minimum.
    - **Marquage d'un gros objet par morceaux** de 4 096 champs. La suite est repoussée sur la pile de marquage (l'objet, puis l'indice de reprise en entier impair), et un morceau compte pour un objet par 8 champs dans le budget du pas.
    - **Mesures** (`bench/realtime/gcpauses.st`, plus longue pause en instructions) :
      - old : 276 M → 82 M (pas : 87 M → 48 M) ;
      - mutate : 945 M → 535 M, remarque 85 M → 12 M, plus de collecte complète, mais des pas de cadence jusqu'à 315 M (le tas près de son maximum, le programme promeut 1,7 Mo par mineure) ;
      - small, bigint, deep : inchangés ;
      - big : 69 M → 75 M. La même croissance dans `gc-reserve-run!` (gros objets qui entament la réserve) faisait un pas de cadence de 182 M et un tas de 248 Mo au lieu de 80 : laissé pour les sous-étapes des gros objets (8.1, 8.2).
    - **Reste.** Au maximum du tas, la fin de cycle d'un bloc (mutate : 535 M) ; le coût par mineure d'une pile profonde (8.3) ; la remarque (8.4).
    - **Test.** `tests/stl/15-gcmarkchunk.st` : un tableau ancien de 20 000 cases parcouru en plusieurs pas pendant que le programme y écrit et alloue ; rien n'est perdu (sous `ST_GC_STEP`, `ST_GC_VERIFY`, `ST_JIT_THRESHOLD=1`).
  - **Étape 8.3, contextes anciens oubliés.** Un contexte ancien était mémorisé pour toujours, parce qu'on y écrit sans barrière : chaque collecte mineure reparcourait toute pile profonde promue.
    - **Règle.** On écrit sans barrière dans un contexte seulement quand il est le contexte actif, et par STORE_OUTER (variable d'un bloc englobant, interpréteur et JIT des méthodes).
      - Il est donc mémorisé quand il devient actif : `ctx-cache!`, par où passent tous les changements de contexte, et l'activation du JIT des méthodes.
      - Il est aussi mémorisé à chaque STORE_OUTER (`ctx-touch!`).
      - La collecte mineure l'oublie quand il ne désigne plus de jeune et n'est pas le contexte actif (`gc-ctx-keep?`).
    - **Sauf pendant le marquage.** La remarque relit les contextes mémorisés écrits sans barrière ; un contexte actif qui reçoit un objet blanc, puis devient appelant avant une mineure, serait sinon oublié et l'objet perdu. Ce cas est trouvé par `tests/st/52-gc-incremental.lisp`, et vérifié par les contrôles 98 à 103.
    - **Become paresseux.** Il réécrivait les références des contextes parce qu'ils étaient tous mémorisés : l'interpréteur lit le receveur d'un contexte sans suivre les transférés (`47-become` sous `ST_GC_VERIFY` : un processus suspendu lisait l'ancien receveur). Une liste à part des contextes anciens (`ctx-old` : ajoutés à leur promotion, gardés s'ils sont marqués à la fin du marquage, refaits au compactage) est mémorisée en entier par `fwd-forward-lazily!`.
    - **Contrôles.** `gc-verify-remembered!` et `heap-verify` exigent maintenant : tout ancien qui désigne un jeune est mémorisé, contextes compris, ainsi que le contexte actif.
    - **Mesure** (`gcpauses.st`, deep) : travail total du GC 1 053 M → 212 M instructions (÷ 5), ensemble mémorisé 20 200 → 7 322 entrées au plus. La plus longue mineure (20 M) est la promotion unique de la pile, qui reste ; small : ensemble mémorisé 202 → 8.
    - **Test.** `tests/stl/15-gcoldctx.st` : récursion de 3 000 appels promue par les collectes, objets neufs rangés dans des contextes anciens au retour et dans une variable englobante par un bloc appelé au fond ; rien n'est perdu (sous `ST_GC_VERIFY`, `ST_GC_STEP`, `ST_JIT_THRESHOLD=1`, compilateur Smalltalk).
  - **Étape 8.2, gros objets rendus par la collecte mineure.** Un gros objet (plus de `young-max` octets) va directement dans l'ancien tas, et mort jeune, seul un cycle entier le rendait.
    - **Le mécanisme.**
      - Alloué hors d'un cycle (`gc-phase` 0), un gros objet est « jeune » jusqu'à la mineure suivante : bit `meta-escaped` (sinon réservé aux contextes et aux méthodes, exclus) et vecteur `by-vec`.
      - La barrière (`wb!`, `wb-at!`) mémorise un ancien qui le désigne : un second test, seulement quand il y en a (`by-n`).
      - La mineure le garde s'il est atteint (`mn-fwd` : racines, nursery, objets mémorisés, autres gros objets gardés), sans le déplacer : il devient un ancien ordinaire, parcouru comme un promu. Elle rend la place des autres (`by-sweep!`, après les cellules faibles, qui sont vidées).
      - Un gros objet jeune mémorisé n'est parcouru que s'il est gardé, et ses entrées de l'ensemble mémorisé sont retirées s'il meurt.
      - Un gros objet qui ne trouve pas de bloc fait d'abord une mineure s'il y a des gros objets jeunes et que tout le contenu de la nursery, promu au pire, a sa place sans faire grandir le tas (`gc-big-room!`) ; ensuite seulement un pas du cycle et la croissance. Des mineures forcées dès qu'ils avaient pris un eden faisaient passer `81-lowspace` pour un emballement (le GC dominait, des chaînes vivantes de 400 Ko) ; `gc-promote-room!` comme condition faisait grandir le tas avant même la mineure (236 Mo).
      - Un gros objet gardé est parcouru seulement dans ses cartes marquées (il n'a reçu de jeunes que par la barrière).
      - Recul : il faut au moins la taille de l'eden en gros objets jeunes avant cette mineure, seuil doublé tant que la précédente n'en a pas rendu la moitié (jusqu'au quart du tas) ; des mineures pour rien ralentissaient un conteneur qui se remplit de gros objets vivants.
      - L'emballement compte aussi ce que rendent les mineures (`runaway-check!`, `by-freed`).
      - Un cycle qui commence, un become (qui utilise ce bit comme marque provisoire), un compactage les rendent d'abord ordinaires (`by-settle!`).
    - **Pas de région à part (8.1).** Les gros objets ne bougent déjà pas dans l'ancien tas (hors compactage), et rendus par la mineure, ils ne s'y accumulent plus jusqu'au cycle suivant. La région sans déplacement reste à faire si le morcellement se montre dans les mesures.
    - **Mesure** (`gcpauses.st`, big : 3 000 tableaux de 400 Ko morts aussitôt) : travail total du GC 1 670 M → 232 M instructions, 19 cycles → 1, tas 80 → 64 Mo, 0,78 → 0,17 s. La plus longue pause (74 M) reste celle de l'unique cycle, déjà en cours au départ : un gros objet alloué pendant un cycle est un ancien ordinaire. Les autres scénarios sont inchangés.
    - **Statistique.** `#youngBigFreedBytes` dans `Smalltalk gcStats`.
    - **Tests ajustés.**
      - `81-lowspacerunaway` : ses déchets mouraient jeunes et étaient rendus à peu de frais par la mineure, ce qui n'est plus un emballement ; chacun survit maintenant à sa mineure (anneau de 3 cases dans un tableau ancien).
      - `99-worldtool` : le conteneur qu'on remplit jusqu'à sa mort frôlait la limite de 30 s virtuelles de la session sous `ST_GC_STEP` ; ce seul `run:` a 300 s.
    - **Test.** `tests/stl/15-gcbigyoung.st` : un gros objet jeune survit quand il est désigné par un ancien, par un autre gros objet gardé, par une variable d'un contexte appelant, par une variable englobante écrite par un bloc, ou copié en bloc dans un ancien ; les morts sont rendus ; become et become: sur des gros objets jeunes ; cellule faible vidée. Passé sous toutes les variantes.
  - **Étape 8.3, coût de la remémorisation.** `ctx-cache!` appelait `rs-add!` à chaque retour dans un contexte ancien (le do-it d'un banc, promu, reçoit tous les retours de sa boucle) : +44 instructions par unité sur `bench/gc`. Maintenant une seule comparaison (la nursery est au-dessus de l'ancien tas) et le dernier contexte mémorisé ainsi n'est pas refait (`ctx-touched`, remis à 0 à chaque collecte mineure et chaque compactage).
    - **Bancs, par commit** (instructions par unité) :

      | Banc | master | 8.0 | 8.5 | 8.3 | 8.2 | maintenant |
      |---|---|---|---|---|---|---|
      | gc | 2097 | 2097 | 2097 | 2126 | 2133 | 2100 |
      | gcpause | 5804 | 5455 | 5456 | 5523 | 5614 | 5570 |

    - **Test.** `88-vatview` attendait un processus par un seul `Processor yield` (échec sous `ST_GC_VERIFY` avec ce rythme) : il attend le drapeau que pose le processus.
    - **Référence.** `bench/baseline.txt` (gc 2070, gcpause 5401) était déjà dépassée sur master : gcpause +7,46 % dans la CI de la PR #30 (le job des bancs ne bloque pas). Elle n'est pas mise à jour ici.
  - **Étape 8.6, plafonds des pauses.** `tests/stl/15-gcpauses.st` : quatre scénarios (objets courts, graphe ancien de 40 000 tableaux qui reçoit des objets neufs, 300 gros tableaux morts jeunes, récursion de 5 000 appels), chacun après `Smalltalk finishGcCycle` et `resetGcPauses`.
    - **Mesures** (plus longue pause, instructions, identiques sous `VM_JIT`, `ST_GC_STEP`, `ST_GC_VERIFY` ; un peu plus sous `ST_JIT_THRESHOLD=1` et `STL_COMPILER=smalltalk`) : small 1,2-1,4 M, mutate 45 M, big 1,4 M, deep 7,0-7,3 M ; remarque 0 (cycle fini avant).
    - **Vérifié** : pause sous environ deux fois la mesure (3 M, 100 M, 3 M, 15 M), remarque sous 20 M, aucune collecte complète ni compactage d'un bloc.
    - **Guide.** `docs/memoire.md`, section « Pauses du GC ».
    - **Non fait.** 8.1 (gros objets dans un espace à part) : la mineure les rend déjà (8.2), pas de mesure qui le demande. 8.4 (barrière de Yuasa, plus de remarque) : la remarque mesurée reste sous 12 M instructions ; reportée.


## Survivant jeune découpé par le marquage (2026-12-11)

**Symptôme.** La page web ne construisait plus son image (`wasm/build-web.sh` : « pas d'image écrite », job CI `wasm32` rouge sur master après #43). Le compactage qui précède l'écriture de l'image s'arrêtait sur `bad address`. La même erreur se reproduit en natif, dans les conditions de la page : `ST_PLATFORM=web st --from-sources --no-jit --st-jit 1 --compiler lisp --heap 33554432 --heap-max 33554432`. Avec un tas de 40 Mo, tout passait : le défaut dépendait du moment des collectes, et #43 n'a fait que déplacer ce moment. Le code d'avant #42 échouait aussi la plupart du temps en local.

**Cause.** `gc-mark-range!` découpe tout objet de plus de `gc-mark-chunk` champs (4 096), et pousse la suite (objet, indice de reprise) sur la pile du marquage (étape 8.5). Le début d'un cycle (`gc-start-cycle!`) et la remarque parcourent aussi les champs des survivants de la nursery. Un tableau jeune de 4 224 cases (34 Ko, sous `young-max`) y était donc découpé, et sa suite gardait son adresse jeune. La collecte mineure suivante le déplaçait, puis la fin du marquage relisait son ancienne place, réutilisée par d'autres objets : des mots bruts y étaient pris pour des pointeurs.

**Correction.** Un jeune est parcouru d'un bloc, sans suite sur la pile. Sa taille est bornée par `young-max` (un huitième de l'eden), donc le pas reste borné.

**Recherche.** Il a fallu des sondes temporaires dans le runtime :
- vérification de la santé du tas à chaque étape du compactage : le tas était sain, c'est la fin du marquage en cours qui plantait ;
- inspection de la pile du marquage : une suite y désignait une adresse qui n'était plus le début d'un objet ;
- aucune libération ni allocation de l'ancien tas ne touchait cette adresse ;
- trace des gros objets poussés sur la pile : c'était un objet jeune.

**Test.** `tests/st/52-gc-incremental.lisp`, `test-survivant-jeune-marque-d-un-bloc`. La tranche est réduite à 16 champs, pour qu'un petit tableau survivant soit découpé quelle que soit la taille de la nursery. Le test vérifie qu'aucune entrée jeune ne reste sur la pile après le début du cycle, déplace le tableau par une mineure, finit le cycle, puis contrôle `heap-verify`. Il échoue sans la correction.

## Table des symboles marquée par tranches (2026-12-11)

**Symptôme.** La variante « marquage incrémental à petits pas » (`ST_GC_STEP=200 ST_GC_YOUNG=65536`, workflow `variantes.yml`) échouait sur `tests/stl/15-gcpauses.st` depuis #41 (IHM native) : la plus longue pause du scénario « small » valait 3,04 M d'instructions, pour un plafond de 3 M. Elle se reproduit en lançant ce programme seul ; dans la suite entière, le cache partagé du JIT la masquait en local.

**Cause.** Cette pause est une collecte mineure (1,2 M), suivie dans la même pause du début d'un cycle (1,83 M). `gc-start-cycle!` marquait d'un bloc toutes les racines, y compris chaque case de la table des symboles (`gc-map-roots!`). Son coût grandit donc avec le nombre de symboles, et le noyau de l'IHM native en a ajouté assez pour passer le plafond.

**Correction.** Le début du cycle ne marque plus que les autres racines (`gc-map-roots-but-symbols!`). La table est parcourue par les pas du marquage (`gc-sym-step!`, curseur `gc-sym-pos`, huit cases par objet de budget, y compris dans les pas du processus idle). La remarque n'a lieu qu'une fois la pile vide et la table parcourue. C'est sûr parce que la remarque relit toutes les racines, table comprise : un symbole ajouté pendant le marquage, ou une case sautée par un agrandissement de la table, est marqué à ce moment-là. Le coût de la remarque ne change pas, puisqu'elle parcourait déjà toute la table.

**Test.** `tests/st/52-gc-incremental.lisp`, `test-table-des-symboles-marquee-par-tranches` :
- un symbole ancien que seule la table désigne n'est pas marqué au début du cycle ;
- la table demande plusieurs pas, et la remarque attend la fin du parcours ;
- le symbole survit au cycle, et `heap-verify` est à 0.

`15-gcpauses.st` repasse sous la variante.

## Collectes déterministes dans une VM enfant (2026-12-13)

`tests/stl/89-replica.st` échouait sous `ST_GC_STEP=200` et `ST_GC_VERIFY=1` (aussi sur master, job
hebdomadaire des variantes) : deux conteneurs copiés du même modèle, mêmes demandes, mémoires différentes.
Deux causes, toutes deux hors de la VM :

- les durées notées par le GC (`gc-t0`, pauses, remarque, tranches de `Smalltalk gc`) venaient de
  `(clock)`, et l'horloge virtuelle d'un enfant compte aussi les instructions de ses voisins. Elles
  viennent maintenant de `(gc-clock)` : op `INSTR_COUNT` avec `l1 = 3` (`Vm::own_clock_us`), en µs comme
  `Clock` mais sans ce temps étranger ; hors d'une horloge virtuelle (ou en réplique), c'est `Clock` ;
- le processus idle faisait une tranche du cycle incrémental à **chaque** retour de `primIdle` ; le nombre
  de réveils dépend de l'extérieur (un enfant inactif pendant que son voisin travaille), donc le travail
  du GC aussi. Une seule tranche par période d'inactivité désormais (`st-idle-gc-done`, remis à zéro par
  `sched-switch!` quand un autre processus que idle prend la main). Un cycle en cours avance toujours aux
  allocations.

Effet : dans 89-replica, « collecte » et « long calcul (collectes mineures) » donnent la même mémoire
(passés des écarts connus aux mêmes demandes) ; restent l'heure et les Delay (horloge de l'arbre).

Troisième cause, celle-là dans le test lui-même : « processus » restait différent dans la suite entière
sous `ST_GC_STEP` (en CI, et localement dès que les programmes `8*` tournent ensemble). Trace par enfant
(notificateurs marqués depuis le parent, essai non gardé) : aucun réveil en trop, les deux copies sont
identiques jusqu'à leur première réponse ; après elle, chacune continue encore ≈ 1,5 million
d'instructions (processus forkés qui se terminent, boucle de service) avant de se garer. La demande
suivante (`digest`) arrive à la première pendant ce travail (elle l'a partagé dans la file avec la
demande de sa voisine), à la seconde quand elle est déjà garée : même message, pas au même point de
l'exécution, d'où des pas du GC placés ailleurs. Ce n'est pas un défaut de la VM : un conteneur ordinaire
voit ses entrées quand elles arrivent, une réplique seulement à l'`Idle`. Le test, qui mesure le
déterminisme des calculs, envoie donc chaque demande à un enfant au repos (`state == #waiting`), comme
une réplique la verrait. Les deux variantes du GC, le JIT à seuil 1 et le compilateur Smalltalk passent
sur les programmes `8*` et sur tous les programmes sous `ST_GC_STEP`.

`Delay` ne compare plus que les résultats : au réveil d'un enfant garé sur une échéance, son horloge saute
à l'heure de l'arbre, et l'égalité des mémoires dépend du rythme des voisins. « Mémoire différente »
n'était attendu que par chance : une fois la demande `processus` faite au repos, la CI a obtenu « égale ».

## Repli d'une allocation refusée qui ne finissait pas (2026-12-14)

Sous `ST_JIT_THRESHOLD=1`, `89-replica-persist.st` ne finissait plus dans la CI (jobs du JIT tués à
60 minutes) après l'étape 4 de l'optimiseur, qui ne touche pas au GC : le noyau un peu différent
déplaçait le rythme. Localement aussi : sans fin, déterministe, mais une ligne de plus dans le programme
(un `displayNl`) suffisait à faire apparaître ou disparaître la boucle. Trouvé par une boucle de
tranches dans le harnais (`run_slice`, même exécution) qui montrait la pile Lisp détaillée tous les
milliards d'instructions : `basicNew:` refusé, son repli `collectAfterFailedAllocation` →
`Smalltalk gc` (cycles qui finissent, ≈ 8 G d'instructions chacun) → nouvel essai refusé, sans fin.
Le repli devait renoncer après deux essais (`primGcStep: -3`, compte `gc-alloc-retries`), mais le
compte repartait de 0 de deux façons :
- un gros objet : `gc-ensure-bounded!` réussissait (compte remis à 0), puis la primitive échouait faute
  de bloc d'un seul tenant dans l'ancien tas (`ol-limit - ol-free`). Ce contrôle est maintenant dans
  `gc-ensure-bounded!`, avant la remise à 0 (retiré de `basicNew:` et de `shallowCopy`) ;
- pendant la collecte du repli, préemptible, les autres processus (lecteurs des sessions, réflecteur)
  allouaient avec succès, et chaque réussite remettait le compte à 0. Le compte appartient maintenant au
  processus qui refait l'essai (`gc-alloc-seq`, son numéro) : seule sa réussite le remet à 0.
Test : `tests/st/53-gc-limits.lisp` (réussite d'un autre processus : compte gardé ; du processus du
repli : remis à 0). Le programme repasse en 20 s sous `ST_JIT_THRESHOLD=1`.

Suite : une fois le compte borné, le repli de `shallowCopy` pouvait renoncer, et il rendait alors
l'objet lui-même (`ifFalse: [self]`, prévu pour les objets que le runtime ne copie pas) : l'appelant
croyait avoir une copie et modifiait l'original (piste pour l'échec isolé de `99-vmworld-nested.st`
sous le compilateur Smalltalk, indice hors bornes dans une VM enfant). `primGcStep: -3` rend maintenant
nil quand la place manque encore, essais épuisés (false : autre échec) ; le repli passe par
`Object>>allocationFallback` (`#retry`, `#exhausted` ou nil ; seule méthode qui nomme le service, à la
place de `collectAfterFailedAllocation`) et `shallowCopy` lève `cannot copy: out of memory`. Test :
`tests/stl/15-gcfallbackcopy.st` (un tableau de 32 Mo dont la copie ne tient pas : erreur ;
`Object shallowCopy == Object` ; à part de `15-gcfallback.st`, dont il dérangeait la disposition).
En écrivant ce test, une autre boucle sans fin du repli : un gros objet refusé dans un ancien tas
morcelé à son maximum (pas de bloc d'un seul tenant, et la collecte ne compacte pas). Après les deux
essais, le repli entame la réserve de secours pour un dernier essai ; mais chaque `Smalltalk gc`
faisait redescendre l'occupé sous 60 % et réarmait la réserve, reprise alors à chaque essai. Elle ne
donne plus qu'un essai, le troisième (`gc-alloc-retry!`, `15-gc.lisp`, sorti de la prim 349 pour être
testé). Test : `tests/st/53-gc-limits.lisp` (réserve réarmée après le troisième essai : -1, l'erreur).

## Repli des allocations : compactage en dernier essai (2026-12-15)

**Le problème.** Sur master, trois programmes échouaient par « cannot instantiate with this size », selon le rythme et seulement dans la suite entière :
- `88-imagerecompile` (variante à petits pas) ;
- `88-imagecommand` (petits pas) ;
- `89-replica-persist` (compilateur Smalltalk).

Ils allouent des fenêtres d'environ 1 Mio, des `ByteArray` et des `String` plus grands que `young-max`, qui vont donc directement dans l'ancien tas. Arrivé à sa taille maximale (64 Mo dans les harnais), l'ancien tas est morcelé : la place libre totale suffit, mais aucun bloc n'est assez grand. Le repli de `basicNew:` collecte deux fois, entame la réserve de secours, puis lève l'erreur. La collecte ne compacte jamais.

**Le correctif.** `gc-alloc-retry!` (prim 349 avec -3) rend 2 en dernier essai, une seule fois. `SystemDictionary>>allocationFallback` fait alors `Smalltalk compact`, puis rend `#retry`. Le compactage reste réservé à la fragmentation, comme le veut la règle. Il n'est fait que lorsque tout le reste a échoué, dans le repli : jamais dans une primitive d'allocation.

**Tests.**
- `53-gc-limits.lisp` : la séquence des essais (1, 1, 1, 2, puis -1).
- Les programmes de manque de mémoire (`15-gcfallback*`, `81-lowspace*`, `23-bigstring`, `99-vmworld-heap`…).
- Tous les programmes sous `ST_GC_STEP=200 ST_GC_YOUNG=65536`. Ce lancement reproduisait l'échec de `88-imagecommand` avant le correctif.

### Pas d'emballement sous 75 % (2026-12-18, #317)

Constat : sous `ST_GC_STEP=200 ST_GC_YOUNG=65536`, une gem de la base objet serveur mourait « tas plein » avec la moitié de son tas libre (`66-db-code`). Le même cas se reproduit sans la base : une copie (`cloneOf:`) d'un modèle posé en segment commun (`shareHeap`) qui alloue quelques mégaoctets. Il faut les trois ingrédients à la fois.

Diagnostic (`deathDetail` de la copie) : « GC : emballement », puis `gc-heap-full!` appelé par `low-space-notify!`, alors que l'ancien tas avait 18 Mo libres d'un seul tenant. Un conteneur est toujours à son maximum (il ne grandit pas). Dans une copie à segment commun, les déchets meurent jeunes et un cycle ne rend presque rien. Avec de petits pas, le GC prend vite la moitié des instructions. Les trois conditions de la règle tenaient donc à moitié vide, et dans un conteneur, l'emballement est fatal (`gc-runaway-fatal`).

Correctif : `runaway-check!` ne compte une fenêtre qu'à partir de 75 % occupé (seuil du niveau 1, `low-space-pct`).

Tests :
- `66-db-code`, `81-lowspace*` et `99-vmworld*` sous les variantes (défaut, petits pas, GC vérifié, compilateur Smalltalk, JIT et optimiseur au seuil 1) ;
- les suites `lowspace`, `gc` et `memory`, et `runtime_programs` ;
- `wasm/session-smoke.mjs`.

## Gros bloc demandé sur un tas fragmenté au maximum (2026-12-24)

**Constat.** `tests/stl/88-imagecommand.st` tombait en « tas plein » (trap 2) après un changement sans rapport : des listes de faits plus courtes dans `99-xsystemfacts.st` changeaient la disposition du tas. Le tas était à son maximum (64 Mo) avec 10 Mo libres, mais son plus grand bloc ne faisait que 64 Ko. Une op `Sys` (`st-sys-capture!`) demandait un gros bloc. Pile : `gc-ensure!` → `gc-ensure-slow-run!` → `gc-big-room!` → `gc-incremental-work!` → `gc-mark-step!` → `gc-remark!` → `gc-minor-inner!` → promotion d'un survivant (`mn-copy`) → `gc-heap-full!`.

**Cause.** `gc-big-room!` fait avancer le cycle de marquage avant de chercher le bloc, et le remarquage finit par une collecte mineure. Cette collecte n'avait pas vérifié qu'il restait de la place pour la promotion, alors que `gc-ensure-slow-run!` le vérifie avant sa propre collecte mineure (`gc-promote-room!`). Le repli prévu pour ce cas (collecte complète, puis compactage de l'ancien tas, 2026-12-15) n'était donc jamais atteint.

**Correctif.** `gc-big-room!` commence par `gc-promote-room!`. Celui-ci fait grandir le tas s'il le peut ; s'il n'y a toujours pas la place, `gc-big-room!` rend 0, et l'appelant prend son repli (collecte complète puis compactage, ou échec de la primitive sous `gc-bounded`).

Tests : `88-imagecommand` repasse ; `15-gc*` et `88-imagecommand` sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` et `ST_GC_STEP=200 ST_GC_YOUNG=65536`.

### `stl/81-lowspacerunaway` : remplissage complété jusqu'à 90 % de vivants (2026-12-28, PR #481)
- **Constat** : le test échouait sous `ST_GC_VERIFY=1` avec un eden de 32 à 64 Ko, après un changement sans rapport (#477 : quelques méthodes de plus dans le runtime). L'emballement (niveau 3) n'était jamais signalé, même en 4 000 tours.
- **Cause** : le nombre de tableaux gardés était calculé une fois, d'après les vivants mesurés avant de les allouer. Si cette base comptait des déchets que la collecte rend ensuite, il y avait moins de vivants que les 90 % voulus. Or chaque cycle rend les déchets accumulés depuis le précédent : avec la réserve de 2 Mo, la marge sous le seuil de 10 % rendus n'est que d'environ 2 Mo. Avec moins de vivants, chaque cycle rendait plus de 10 %, et rien n'était compté.
- **Correction** : après la collecte, le test complète les tableaux gardés jusqu'à 90 % de vivants mesurés.
- **Vérification** : sous `ST_GC_VERIFY=1` avec un eden de 32, 48, 64, 96 et 128 Ko, l'ancien test échoue pour les trois premiers et le nouveau passe partout. Il passe aussi en mode normal, avec `ST_GC_STEP=200` et avec `ST_JIT_THRESHOLD=1`.

## The symbol table, an object of the old heap (2026-12-30)
- **Finding**: the runtime kept the symbols in a malloc'd hash table, outside the heap and outside
  the write barrier. Every minor collection mapped all its slots as roots (65,536 slots for 16,398
  symbols: about 2.6 M instructions per minor), and the marking walked it in slices (`gc-sym-pos`).
  With a 64 KB eden (`ST_GC_YOUNG=65536`), `optimizer testOptimizationCostRatchet` measured 16.55 M
  against its 16 M limit.
- **Change** (`99-xsystemzruntime.st`):
  - the table is a heap object, `{dict. tally. slots}`, of class `SymbolTable` (a `Set`,
    `40-collection.st`) once the kernel defines it (`sym-adopt!`). `slots` is an `Array` whose size
    is a power of two, nil for an empty slot, probed linearly from `String>>hash`; it doubles past
    three quarters (`sym-find`, `sym-insert!`, `sym-put!`, `sym-grow!`);
  - symbols and the table are allocated in the old heap (`oop-alloc-old`): they live as long as the
    system, a minor collection never visits them, and the global `sym-table` is an ordinary root
    (`rootsMap:`, image root `sym-table`, transient: an import rebuilds it from the heap);
  - `gcSymStep:`, `gcMapRootsButSymbols:` and `gc-sym-pos` are gone;
  - `nil`, `true` and `false` are allocated in the old heap by `om-init!`. A young nil moves at each
    minor collection, and the slots array, a big old object filled with nil, is scanned by its cards:
    with a heap of 8 MB or less, the slots kept the old address of nil, looked full, and `sym-find`
    probed forever (the outline sandbox, a 4 MB child, never answered: `date`, `54-outline-sandbox`);
  - an object allocated old (`oop-alloc-old`) is remembered only when its class is young. Remembering
    every new symbol (nil was old already) filled the remembered set: a kernel load made 33 minor
    collections instead of 24, promoted 44 MB instead of 25.8 MB and ran 4 cycles instead of 1, and a
    fixed 32 MB heap filled up while loading the kernel (recipe children: "cannot instantiate with
    this size");
  - the table starts at 256 slots (the runtime tests run in a 64 KB heap) and doubles as needed;
  - contract 7 (root `sym-table`).
- **Smalltalk side**: `SymbolTable current` (read only: `like:`, `includes:`, `do:`, `size`,
  `capacity`); `add:` and `remove:` are refused.
  Its two variables are declared late-initialized in `84-typeskernelfacts.st`: the runtime fills
  them, no constructor does (otherwise the type checker reports `maybeNil` on every read). A
  `classTypes` method with `<lateInit:>` pragmas did the same, but it took `kernelpackages` under
  `ST_GC_STEP=200` to a full heap (the cause was not found; the facts file avoids it).
- **`monolithe`**: the suite runs at the 64 MB maximum of the harness heap, on master as on this
  branch; `testScaleChangeIsFollowedHot` held two screens at scale 2 at once and failed on a full
  heap depending on where collections fell. The first screen goes back to scale 1 before the second
  one is made.
- **Memory**: the table is now in the heap (32,768 slots, 256 KB live). Two tests ran with less
  margin than that and peaks were lowered:
  - `ImageLayout>>buildTable` (`88-imagezsnapshot.st`) sizes its table for a load of at most three
    quarters, not under a half: 4 MB instead of one 8 MB array for 300,000 objects
    (`88-imagesnapshot` failed for want of a free 8.39 MB block in a 64 MB heap);
  - `ImageSink` (`88-image.st`) in memory keeps its 1 MB blocks and joins them once in `close`: the
    growing stream needed up to three times the image (recipe children of 32 MB);
  - `15-gcfallback` keeps 48 arrays (about 38 MB) instead of 50 beside the kernel.
- **Runtime memory quota**: symbols no longer take runtime memory, so the container tests that
  exhausted the quota with `asSymbol` define globals instead (each name is copied in `glob-index`):
  `99-world-limits`, `99-world-load` (3,000 globals: the quota is checked at the end of a request, and
  100,000 globals filled the heap first), `99-vmworld-limits`, `99-worldtool-close`, `99-vmworld-boot`
  (checked before sealing: a sealed container refuses globals).
- **Runtime tests**: `52-gc-incremental testSymbolTableMarkedInSlices` checks that a symbol and the
  table are old at once and that a symbol only the table holds survives a cycle in small steps;
  `53-gc-limits` sets the remembered set's capacity after its two minor collections (before, the set
  still held the old symbols whose class was young).
- **Measures** (instructions per unit, against `bench/baseline.txt`): `gc` 1,621 (1,911), `gcpause`
  4,286 (4,664), `stcompile` 4,771,273 (5,051,089), `compile` 4,698,188 (5,028,613). Under
  `ST_GC_YOUNG=65536`, the loop of `date testRoundTrip` costs 0.1 M instructions of GC instead of
  24 M, and the first outline load 0.7 M instead of 16 M.
- **Tests**: `tests/sunit/symboltable.st` (the runtime and `SymbolTable>>like:` agree on every
  symbol, growth, collections, read only); the optimizer ratchet passes again under
  `ST_GC_YOUNG=65536`. `date testDueDatesInTheDsl` still exceeds its 5 s under
  `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, as on master: the first outline load makes the sandbox template
  (4.6 s virtual).

## Promotion into a fragmented old space during a marking (2026-12-30, PR #580)
- **Finding**: `glitches` stopped on trap 2 once PR #580 changed the rhythm of idle child VMs (it
  was already a known flaky failure on master under `ST_GC_STEP=200 ST_GC_YOUNG=65536`). In CI:
  `GC : tas plein (phase 1, listes 10475944, plus grand bloc 64432, zone 0, tas 67108864)` (suites
  job) and `(phase 1, listes 10265608, plus grand bloc 65360, …)` (optimizer at threshold 1), from
  `gc-check-slow-run-eden!` → `gc-minor!` → `mn-copy` → `gc-heap-full!`. The heap was at the 64 MB
  maximum of the harness with about 10 MB free, but in blocks of at most 64 KB, while the harness
  eden (1 MB) lets young objects reach `young-max` = 128 KB. The run is very sensitive to timing:
  the same branch with a few more instructions in `mn-copy` (diagnostic prints) passed, so the size
  of the promoted object was not measured; it lies between 64 KB and 128 KB.
- **Cause**: a minor collection promotes survivors (and eden objects that no longer fit in
  to-space, which is `young-max` bytes); `mn-copy` only falls back to to-space, otherwise it traps.
  Fragmentation was handled only at rest: `gc-fragmented?` (no block of `young-max` bytes) is tested
  by `gc-check-slow!` in phase 0 only, and its compaction (`gc-compact-inner! 0`) started with a
  minor collection, the very operation that cannot promote. During a marking (phase 1) the free
  lists of the last sweep stay as they are, and the remark itself makes a minor collection.
- **Change** (`99-xsystemzruntime.st`):
  - `gc-promote-blocked?`: the heap cannot grow by `young-max` bytes, no old block (allocation
    region, free lists) has that size, and the largest young object (`young-largest`: walk of the
    eden and survivors, done only in that state) is larger than the largest block;
  - `gc-promote-guard!`, at the start of every minor collection (`gc-minor-inner!`) and of the
    remark: when blocked, it finishes a sweep in progress (no minor collection), and if that is not
    enough compacts the old space **without a minor collection** (`gc-compact-inner! -1`);
  - `gc-compact-inner! -1`: the cycle in progress ends without its remark (`gc-abort-cycle!`: a
    sweep is finished; a marking is dropped, its marks cleared, written only where set), no minor
    collection (`gc-moves` bumped, recycled contexts dropped), the eden objects, dead ones included,
    are roots of the marking like the survivors (`gc-mark-all!`) and their fields are relocated.
    Dead eden objects only point to objects no sweep has freed: a sweep always follows the remark,
    whose minor collection empties the eden;
  - `gc-compact-old!` (fragmentation at rest, large object without a block) uses it, then makes its
    minor collection: compaction first, promotion after;
  - `gc-promote-room!` also says no during a marking when the promotion is blocked, so that
    `gc-ensure-bounded!` fails (the primitive's fallback) instead of compacting.
- **Test**: `tests/st/50-gc.st testPromotionIntoFragmentedOldSpace`: old space at its maximum,
  filled with 1 KB byte objects of which one in two dies, a marking started, then an eden array
  that points to an old object, a small string and a byte object of `young-max` bytes; `gc-minor!`
  must compact (one compaction, cycle dropped), keep every object and reference (old objects moved,
  eden fields relocated), and a later `gc!` runs to its end; `heap-verify`. With the runtime of
  `HEAD` (before the change) it stops on trap 2 in `mn-copy`.
- **Validation**: `glitches` (both suites) passes, also under `ST_GC_STEP=200 ST_GC_YOUNG=65536`,
  `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` and `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`; `monolithe`,
  `lispmemory`, `runtimemalloc`, `symboltable`, `sysruntime`; programs `15-gc*`, `47-become*`,
  `81-lowspace*`, `31-process-gc`, `66-db-gc`; all runtime tests. Benches (instructions per unit):
  `gc` 1,622, `gcpause` 4,273, `desktop` 1,759,741 (baseline 1,911, 4,664, 1,804,575).

## Promotion into an old space full of garbage; a light vat never fills the heap (2026-12-31)
- **Finding**: on PR #581, `tests/stl/88-imagecommand.st` (reading a 26 MB image) stopped on trap 2:
  `GC : tas plein (phase 0, listes 264, plus grand bloc 264, zone 0, tas 67108864)`, from
  `gc-ensure-slow-run!` → `gc!` → `gc-minor-inner!` → … → `mn-copy` → `gc-heap-full!`. The heap was
  at its 64 MB maximum with 264 bytes free, but full of objects that the full collection would have
  freed. A light vat that allocates without bound (`[c add: (Array new: 100)] repeat`, or an endless
  recursion) ends the same way: trap 2 for the whole VM.
- **Cause**: `gc!` makes a minor collection (tenure 2: everything young is promoted) before its
  marking, and `gc-promote-guard!` (PR #580) only handled fragmentation: when the free space was
  smaller than the largest young object it gave up (`old-free-bytes < young-largest`), and the
  promotion stopped on a full heap even though most of the old space was garbage.
- **Change, promotion** (`99-xsystemzruntime.st`):
  - `gc-promote-short?` (tenure): the room left (free old bytes plus growth up to `sth-max`, the
    low-space spare included) is smaller than the young bytes that the to-space cannot take (all of
    them with tenure 1);
  - `gc-reclaim-old!`: reclaims the old space without a minor collection. A sweep in progress is
    finished; if that is not enough, a marking in progress is dropped (`gc-abort-cycle!`) and a whole
    cycle runs at once: `gc-start-cycle!`, the end of a marking with the eden objects (dead ones
    included) and the survivors as roots, then the whole sweep;
  - `gc-remark!` is split: `gc-remark-rest!` is its end after the minor collection, shared with the
    reclaim (it also scans the eden, empty after the remark's minor collection);
  - `gc-promote-guard!` takes the tenure: when short, it reclaims first, then keeps its compaction
    for fragmentation; it answers 1 when the cycle in progress ended (the remark then has nothing to
    do). Callers: every minor collection (`gc-minor-inner!`: `gc!`, `gc-check!`, `gc-ensure!`,
    compactions with a tenure) and the remark;
  - bounded paths do not change: `gc-promote-room!` asks for a nursery of free room, so a primitive
    (`gc-ensure-bounded!`) never reaches the reclaim, which is not bounded work. The reclaim only runs
    with the heap at its maximum, where the gc-check path already makes full collections.
- **Change, light vats** (memory exhaustion is charged to the vat, not to the VM):
  - `gc-vat-floor`: room that the processes of light vats leave to the host: the low-space spare,
    then as much again, at least 1 MB, 1/32 of the maximum and two nurseries (4.4 MB for the 64 MB
    harness heap);
  - `gc-vat-check!`, at the end of the slow paths `gc-check-slow!` and `gc-ensure-slow!` (not in a
    primitive's bounded ensure): when the active process belongs to a light vat (`gc-vat-proc?`) and
    the room is below the floor, a full collection runs; if the room is still below, the runtime
    raises interrupt 6 (`vatHeapVector`: SIGABRT, never mapped to a host signal) in that process;
  - `Vat>>heapExhausted` (interrupt 6, handled in `88-vat.st`): in a turn, the turn fails with
    a `VatQuotaError` ("heap exhausted: the vat was stopped", its promise is broken) and the vat is
    stopped after it (`afterTurn`, `stopReason`); a vat that catches the error and allocates again,
    or a process of the vat outside its turns, is stopped at once. Its memory is then garbage;
  - a fatal GC runaway (`gc-runaway-fatal`, set in containers: level 3 of the low-space alert stops
    the VM) noticed in the slow path of a vat process raises the same interrupt instead
    (`low-space-notify!`): under `ST_GC_STEP=200 ST_GC_YOUNG=65536`, the endless recursion of
    `88-vathostile` in a vat inside a container drove the GC into a runaway (50.6 MB live in a 54 MB
    heap, 3.3 MB free, above the floor) and the container died of it;
  - `gc-ensure-bounded!` refuses to a vat a big object that would eat into the floor (the
    primitive's fallback raises its ordinary error, the vat goes on), and `gc-alloc-retry!` never
    takes the low-space spare for a vat process;
  - choices: no new primitive and no new runtime global (a closed boot object cannot declare one
    that the running runtime does not know: `globale Lisp inconnue` in the transition step of
    `st/boot/regen.sh`); the process that allocates at the floor is blamed, which is the vat that
    allocates in practice (the host keeps the floor, the spare and the low-space alert, which also
    interrupts the top allocator). What remains fatal: the host itself filling the heap with live
    objects past the spare, runtime `xmalloc`, and an unbounded `gc-ensure!` of a big object inside
    the runtime (`oop-alloc` traps when the old space cannot take it).
- **Tests**: `tests/st/50-gc.st testPromotionIntoFullOldSpace` (old space at its maximum filled
  with 1 KB objects of which one in 64 is kept, the eden holding twice the to-space of live 4 KB
  objects; `gc!` reclaims first, two cycles, every object kept, `heap-verify`) stops on trap 2 with
  the runtime of master. `tests/stl/88-vatmemory.st`: a vat filling the heap with small live objects,
  one with an endless recursion (both stopped, heap back under 50 %), one asking for objects too big
  (refused, the host's spare kept), another vat and the host keep working; with the objects of master
  it stops on trap 2 in its first case.
  `88-vathostile`: the endless recursion in a vat inside a container no longer kills the container,
  the vat is stopped ("heap exhausted").

## Contexts no longer pile up in the remembered set during a marking (2026-12-31)
- **Finding**: on master, `wm.st` failed under `ST_GC_STEP=200 ST_GC_YOUNG=65536` (CI variants job
  "marquage incrémental à petits pas"): 12 of 14 `WmTest` tests over their 5 virtual seconds. The
  variant passed at 2f0c5be1 and fails from 9f867acf (#601, window manager steps 5 to 11: at that
  commit the run even ended in "deadlock: no runnable process"); later master commits do not touch
  the GC. #601 made every `WmTest` about three times longer in the base run (`testTakesTheScreen`
  655 → 1,857 ms of virtual time: key grabs of the new shortcuts, through a simulated server whose
  grab list is pruned linearly), enough for the incremental cycle of the variant to span many tests.
- **Cause**: during a marking every old context stayed in the remembered set (`gc-ctx-keep?` true
  while `gc-marking`), because it can have received a white object without barrier while it was
  active and the remark must read it again. Every minor collection reads the whole remembered set,
  and a promoted context is grey, so it was kept too. With small marking steps (paced on the old
  space taken, 200 units per minor collection) the cycle spanned ten tests, the set grew to 9,692
  entries and each minor collection cost up to 7.8 M instructions (77 ms) instead of about 1 ms:
  quadratic in the length of the cycle. Measured per test, in the order of the run (virtual ms,
  minor collections, their total ms, remembered-set maximum): `testCleanExitAndDeathGiveClientsBack`
  9,700 / 210 / 3,356 / 2,788; `testReplaceAsksTheOwnerToLeave` 15,833 / 173 / 11,129 / 7,992;
  `testTakesTheScreen` 7,293 / 70 / 5,377 / 9,173; then the cycle ended and the next tests were back
  to about 3 s.
- **Change** (`99-xsystemzruntime.st`):
  - `gc-ctx-keep?`: only the active context stays remembered, marking or not;
  - `ctx-remark-note!`: a context that a minor collection forgets during a marking, if it is marked,
    goes to a separate list (`ctx-remark`, malloc vector) that no minor collection reads. A white
    context needs nothing: the marking reads it later as it is then, and a context is written without
    barrier only when active or through STORE_OUTER (`ctx-touch!`), which remembers it again;
  - the end of a marking (`gc-remark-rest!`, shared by `gc-remark!` and `gc-reclaim-old!` since
    #637) reads the marked contexts of that list (as it read the marked contexts of the remembered
    set), then empties it; `gc-abort-cycle!` (which `gc-reclaim-old!` calls first) and `heap-setup!`
    empty it too;
  - bounds: past `rs-cap` entries, or after a remembered-set overflow during the marking (whose minor
    collection walks the old space and keeps no context), `ctx-remark-over` is set and the remark
    walks the old space for the marked contexts, as it already did for an overflow;
  - new runtime globals `ctx-remark` and `ctx-remark-over` (no object: not roots). The runtime
    compiler resolves globals in the running runtime, so they were declared first (one regeneration
    with the declarations only), then used.
- **After** (same measure): `testReplaceAsksTheOwnerToLeave` 4,852 ms / 173 minor collections /
  153 ms, `testTakesTheScreen` 1,993 / 70 / 64, remembered set at most 69 entries; every test within
  10 % of the base run (1,856 to 6,141 ms), which did not change.
- **Test**: `tests/st/52-gc-incremental.st testOldActiveContext`: the active context that received a
  white object, once no longer active, is forgotten by the minor collection during the marking
  (`remembered?` 0, it used to be 1), is the one entry of `ctx-remark`, stays there through two more
  minor collections, and the object survives the remark; the list is empty after it. `wm.st` under
  the variant is the end-to-end check: 2 of 14 before, 14 of 14 after.
- **Validation**: `wm.st` in the base run and under `ST_GC_STEP=200 ST_GC_YOUNG=65536`,
  `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` and `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`; `glitches.st` and
  `nativeglitches.st` likewise, except `glitches.st` under `ST_GC_VERIFY=1` and under the JIT
  thresholds (over 15 minutes each locally, before the change as well: left to CI); every `wm*.st` suite under the small-step variant; `lispmemory`,
  `runtimemalloc`; all runtime tests and their fixed point; programs `15-gc*`, `31-process-gc`,
  `47-become*`, `81-lowspace*`, `88-vatmemory` in the base run and under the two GC variants. Benches (instructions
  per unit, unchanged): `gc` 1,622, `gcpause` 4,273, `desktop` 1,763,819 (baseline 1,911, 4,664,
  1,804,575).
- **`glitches.st` in CI**: the `GlitchTest>>testPartialCompositionEqualsFullDraw: (13)` error
  ("cannot instantiate with this size") came from the run of branch `gc-promote-full` (run
  52914786432), not from master: on master (1b125a50) `glitches.st` passes under
  `ST_GC_STEP=200 ST_GC_YOUNG=65536`.

## Promotion into a fragmented heap at its maximum; harness heap up to 128 MB (2026-12-31)
- **Finding**: every PR based on master 587def75 tipped the 64 MB harness heap over. On PR #681,
  `glitches.st` stopped on trap 2 during the minor collection of `gc-remark!` with 5.4 MB on the
  free lists, largest block 64,952 bytes; on PR #682, `88-imagemigrate.st` under
  `ST_JIT_THRESHOLD=1` likewise (10.2 MB free, largest block 65,520); on PRs #676 and #657,
  `recipebuilder.st` stopped on trap 2 in `oop-alloc` under `wd-bytes-obj` (Wire decoding, prim 285).
  Live data was about the same as on master: fragmentation, not size.
- **Cause, promotion**: `gc-promote-blocked?` only compared the largest young object with the
  largest free block (and gave up its check as soon as one block of `young-max` bytes was left). The
  young objects are copied one by one; the first ones are carved out of that block and of the next
  ones, and a later big one finds none: `mn-copy` → `gc-heap-full!`. The heap being at its maximum,
  nothing grows.
- **Change, promotion** (`99-xsystemzruntime.st`):
  - `fl-room` (l, goal): the bytes that the allocation region and the free blocks surely take, in
    objects of at most `l` bytes, before none of them takes `l` bytes: a block of `c` bytes refuses
    such an object only once less than `l` is left in it, so it takes `c - l` at least. Bins of
    blocks smaller than `l` are skipped; the walk stops at the goal;
  - `gc-promote-need`: the young bytes, dead ones included;
  - `gc-promote-sure` (tenure, l): what the to-space (empty at the start of a minor collection; it
    takes eden objects first and, except with tenure 1, any object the old space refused) and the
    growth left (`sth-max - sth-end`, one more block) surely take, each less `l`;
  - `gc-promote-blocked-for?` (tenure), which `gc-promote-blocked?` calls with 0: the copy cannot
    fail when `gc-promote-sure` plus `fl-room` cover the need. Tried with `l = young-max + 24` first
    (no walk of the young generation), then with the largest young object. When it does not,
    `gc-promote-guard!` (now passing its tenure) compacts as before. A first version that counted
    the to-space as `surv-size - young-max` even for small young objects compacted in the setup of
    `tests/st/50-gc.st testPromotionIntoFragmentedOldSpace`, where the to-space fallback was enough.
    The need counts dead young objects too, so near the maximum (old free bytes below the eden) it
    is rarely covered: it answers "blocked" (compact) only when one block of all the free bytes
    surely takes the need; otherwise it keeps the old rule (no free block takes the largest young
    object). Without that, the sealed 4 MB container of `54-outline-sandbox.st`, filling its heap
    with arrays, compacted at each minor collection and reached its 3 s time limit before its
    memory limit (CI of this PR).
  - Cost: nothing while the heap can still grow by the need (the usual case: the first test); at the
    maximum, a walk of the free lists that stops once the need is covered, biggest bins first. A
    compaction leaves the free space in one block, so the next minor collections take the first
    test again until the next sweep refragments it: at most about one compaction per old cycle, on a
    heap that would otherwise have stopped.
- **Change, whole-size allocating primitives**: `gc-room-for?` (bytes) answers whether
  `gc-ensure!` really left that room (one block for more than `young-max`, the eden otherwise).
  Wire encoding (284) and decoding (285) fail when it did not, so their Smalltalk fallback raises an
  ordinary error (`cannot instantiate with this size`) instead of a trap 2 in the middle of the
  decoding. The new function was declared in one regeneration and used in the next (a runtime
  function called through `Lisp call:` must exist in the running runtime).
- **`gcStats`**: new key `#oldLargestFreeBytes`, the largest free block of the old space alone
  (`#largestFreeBytes` also counts the room left in the eden, which an object over `young-max` bytes
  cannot use); `gcStats` tolerates an older runtime's shorter array.
- **Harness heap**: `stt-main!` takes the heap maximum from field 9 of its first boot item (64 MB
  when absent), which `tests/common/mod.rs` sets to `ST_HEAP_MAX`: 128 MB natively (was 64 MB;
  start unchanged at 16 MB, eden unchanged) with VM memory `ST_HEAP_CELLS = 1 << 26` (512 MB, paid
  only where touched: `om-init!` takes the maximum twice); 64 MB and `1 << 25` on wasm32, where a
  first version with 128 MB everywhere stopped the wasip1 `89-replica` run on `unreachable` (several
  such VMs in a 4 GB address space).
  Reason (from PR #683): importing a whole image needs about twice the live heap, the objects
  section being relocated in place as the new world while the old one is still alive; that left
  1-2 MB of margin. Tests that hard-coded the 64 MB maximum now read `#heapMaxBytes`:
  `15-gcfallbackcopy.st` (a copy of half the maximum), `88-vatmemory.st` (an array of almost the
  whole maximum), `23-bigstring.st` (a string larger than the maximum: 100 MB now fit);
  `15-gcbig.txt` prints the new maximum.
  `iojob.st testHugeCopyIntoASink` bounds the live bytes after a full collection instead of the heap
  size, which now grows toward four times the live bytes up to 128 MB whatever the copy retains.
  `15-gcpromotefrag.st` frees pieces of half a young object (not 1 KB) and preallocates the array
  of its plugs: under `ST_GC_YOUNG=65536`, any young object bigger than the free pieces (such as a
  growing collection's array) makes the minor collections compact, by the rule above, which spoilt
  the setup. Its pieces are a bit less than half a young object (two side by side take no
  `young-max` object), and its two holes (a bit more than one young object each) are freed before
  the plugs, which take every block bigger than a hole: a state with no free block of `young-max`
  bytes at all is what the older `gc-fragmented?` rule compacts at the next slow eden check (phase 0),
  so the setup depended on where that check fell. It did fall there in the whole
  `ST_GC_STEP=200 ST_GC_YOUNG=65536` program run (not with `STL_ONLY`): a compaction after the
  plugs made one 50 MB free block and the six young objects went in without another. The test now
  also checks that no compaction happened between the fragmentation and the six young objects.
  `optimizerssa.st testIrTranslationSurvivesMovingCollections` allocates arrays of 500
  slots (was 2,000): at 16 KB they were over `young-max` under `ST_GC_YOUNG=65536`, went straight to
  the old space and, with 128 MB of room, never caused the moving collection the test needs (64 MB
  did); 4 KB arrays are young in every configuration.
- **Test**: `tests/stl/15-gcpromotefrag.st`, sized from `gcStats`: fills the heap to its maximum
  with objects of a bit less than half a young object, frees every other one (half of the heap
  free) and two holes of a bit more than one young object, takes every free block bigger than a
  hole, then six live
  young objects of `young-max` bytes go through a full collection. Before: trap 2 (`GC : tas plein
  (phase 0, listes 50827472, plus grand bloc 131032, zone 0, tas 134217728)`); after: the objects
  survive and `#compactions` grew.
- **Checked on the PR heads** (each merged onto this branch with the harness maximum put back to
  64 MB, boot objects remade): `glitches.st` on #681 (1a87df70) 12/12, `88-imagemigrate.st` under
  `ST_JIT_THRESHOLD=1` on #682 (fd3f9710) passes, `recipebuilder.st` on #676 (f0ed3a3c) 19/19
  (trap 2 in `oop-alloc` under `wd-build` before). The GC change alone fixes the three; the 128 MB
  maximum is the headroom that #683's whole-image import needs.
- **Validation**: programs `15-gc*`, `81-lowspace*`, `88-vatmemory`, `88-vatgc`, runtime tests, in the
  base run and under `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_GC_STEP=200 ST_GC_YOUNG=65536` and
  `ST_JIT_THRESHOLD=1`; base run of `88-image*`, `89-vatgc`, `99-vmworld-heap`, `24-heapwalks`,
  `66-db-gc`, `87-profile*`, `89-replica-persist`, `38-typesprims`, suites `lispmemory`,
  `sysruntime`, `runtimemalloc`. Benches (instructions per unit, fresh image cache): `gc` 1,627,
  `gcpause` 4,283 (baseline 1,911, 4,664; a second run on the image cached by the first gives
  4,946 for `gcpause`: the cached image, not this change, which AGENTS.md warns about).

## The runaway rule counts the work of the collection in progress (2027-01-01)
- **Finding**: `tests/stl/81-lowspacerunaway.st` failed under `ST_GC_STEP=200 ST_GC_YOUNG=65536`
  on two unrelated PRs (#682, inlined `isNil`/`ifNil:`; #676, float fast path) and passed on master:
  the runaway alert (level 3) was never raised ("false false false"). Whatever changes the kernel's
  size changed the rhythm of the collections, and the test broke.
- **Cause**: `runaway-check!` runs at the end of a cycle (`gc-sweep-done!` → `low-space-check!`),
  inside the slow path (`gc-check-slow!`, `gc-ensure-slow!`, or a fallback `gc-full-step!`) that did
  the work. That work was added to `gc-work-total` (or `gc-fallback-work`) only when the slow path
  returned, after the check. A cycle finished in one slow path (the heap at its maximum: finish the
  cycle, then a whole collection) was thus missing from its own window: that window showed about
  1,070 M instructions for 49 M of GC work, so it reset the count, and the next one, which got the
  late work, could not make three in a row. Traced with `LispEnvironment runtime swapGlobal:` on
  `runaway-t0`/`runaway-w0`/`runaway-count` every 20 turns.
- **Fix**: a new global `gc-work-t0`, the instruction count at the start of the slow path (or of
  the fallback step, when it counts as fallback work), 0 outside. `runaway-check!` adds
  `now - gc-work-t0` to the work. It is set and cleared around the run itself (before
  `gc-vat-check!`, which can raise), so it is never stale. Declared in one regeneration, used in the
  next (the runtime compiler resolves globals in the running runtime).
- **Test**: the junk of the test no longer relies on a ring of 3 surviving its minor collection
  (with rare minors, a big object dead young is freed cheaply by the minor: no runaway, rightly).
  Each junk object is held until the minor count (`gcStats #minorCollections`, read after the
  allocation) has moved, so it is old and only a cycle frees it, whatever the rhythm of the minors.
  Without the runtime fix the new test fails in the base run and under the three variants
  (`ST_GC_STEP=200`, `ST_GC_VERIFY=1`, `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`); with it, it passes.
