# Mémoire du tas Smalltalk : taille, alerte, quotas

Ce guide décrit ce qu'un programme ou un utilisateur voit de la gestion de la mémoire du tas
Smalltalk. Pour le fonctionnement du ramasse-miettes, voir [journal/gc.md](journal/gc.md).

## Taille du tas

L'ancien tas est réservé à sa **taille maximale**, mais n'en occupe qu'une partie, qui grandit sans
rien déplacer. Après chaque cycle du GC, il vise 4 fois ce qui est occupé (objectif souple, à la Go).

```
st --heap 33554432 --heap-max 268435456 programme.st   # départ 32 Mo, jusqu'à 256 Mo
st programme.st                                        # départ 64 Mo, maximum par défaut 1 Gio (ou 4 × --heap si plus)
```

Les tailles sont en octets.

Seules les pages touchées coûtent de la mémoire réelle. Les harnais de test partent de 16 Mo, avec
un maximum de 128 Mo, 64 Mo sur wasm32 (64 Mo partout jusqu'au 2026-12-31 : importing a whole image needs about twice the live
heap, which left 1-2 MB of margin).

`Smalltalk gcStats` (et `Smalltalk memoryReport`) donnent notamment :

| Clé | Sens |
|---|---|
| `#heapBytes` / `#heapMaxBytes` | taille actuelle et taille maximale de l'ancien tas |
| `#heapGrowths` | nombre de fois où il a grandi |
| `#heapOccupancy` | occupé après le dernier cycle, en % du maximum |
| `#lowSpaceLevel` | niveau de l'alerte de mémoire basse (voir plus bas) |
| `#lowSpaceSpareBytes` | réserve de secours gardée (0 : entamée, ou tas fixe) |
| `#gcInstructions` | travail du GC fait par l'allocation, en instructions virtuelles |

## Pauses du GC

Le GC travaille par petits morceaux pris sur l'allocation : collecte mineure de la nursery, pas du
cycle de l'ancien tas (marquage incrémental, cadencé sur la place prise depuis le pas précédent),
remarque courte à la fin du marquage. Un gros objet est marqué par morceaux de 4 096 champs ; un
gros objet mort jeune est rendu par la mineure suivante ; un contexte ancien n'est reparcouru que
s'il redevient actif. Une collecte complète d'un bloc n'a lieu qu'au maximum du tas.

`Smalltalk gcStats` donne la plus longue pause de chaque genre, en instructions virtuelles :

| Clé | Pause |
|---|---|
| `#maxPauseInstructions` | la plus longue, tous genres confondus |
| `#minorMaxInstructions` | collecte mineure |
| `#remarkMaxInstructions` | remarque de fin de marquage |
| `#stepMaxInstructions` | pas du cycle incrémental |
| `#fullMaxInstructions` / `#compactMaxInstructions` | collecte complète / compactage d'un bloc |
| `#sliceMaxInstructions` | tranche de `Smalltalk gc` |
| `#rememberedMax` | plus grand ensemble mémorisé (anciens qui désignent des jeunes) |
| `#youngBigFreedBytes` | octets de gros objets rendus par la mineure |

`Smalltalk resetGcPauses` remet ces maxima à zéro, pour mesurer une seule phase d'un programme.
Mesures : `bench/realtime/gcpauses.st` (`GCPAUSE=small|old|big|bigint|deep|mutate`) ; plafonds
vérifiés par `tests/stl/15-gcpauses.st`.

## Allocations qui échouent

`basicNew`, `basicNew:` et `shallowCopy` ne font jamais de collecte complète dans leur primitive.
Faute de place, elles échouent, et leur repli procède ainsi :

1. Il collecte par tranches préemptibles (`Smalltalk gc`), puis refait l'essai, deux fois au plus.
2. Il entame ensuite la réserve de secours, ce qui lève l'alerte de niveau 4, et fait un dernier essai.
3. Si l'essai échoue encore, il lève une erreur ordinaire (`cannot instantiate with this size`, ou
   `cannot copy: out of memory` pour `shallowCopy`), que le programme peut rattraper. `shallowCopy` ne
   rend lui-même que pour un objet que le runtime ne copie pas (classe, contexte…).

Le tas plein fatal (trap 2) ne survient plus que lorsqu'une collecte n'a plus du tout de place pour
promouvoir les objets jeunes.

When a minor collection could not promote its young objects (the heap at its maximum, less room left
than the young objects hold), the runtime first reclaims the old space without that minor collection
(a whole marking and sweep, the young objects as roots), then compacts it if it is fragmented. Trap 2
remains only when the live objects really do not fit.

"Fragmented" does not mean "no free block of `young-max` bytes": the young objects are copied one
by one, and the first ones can take the room a later big one needed. Before a minor collection
that cannot grow the heap, the runtime counts the room the free blocks surely take (a block of `c`
bytes takes at least `c - l` bytes of objects of at most `l` bytes before refusing one) and compacts
when it is less than the young objects to promote. Allocating primitives that take a whole size at
once (Wire encoding and decoding) fail when `gc-ensure!` could not
find that room in one block even after a full collection and a compaction; their Smalltalk fallback
then raises an ordinary error instead of a trap 2.

| Key | Meaning |
|---|---|
| `#largestFreeBytes` | largest free room in one piece, the eden's included |
| `#oldLargestFreeBytes` | largest free block of the old space alone (what an object over `young-max` bytes needs) |

## Alerte de mémoire basse

Après chaque cycle, le runtime compare l'occupé à la taille **maximale** :

| Niveau | Quand |
|---|---|
| 1 | 75 % du maximum occupé |
| 2 | 90 % du maximum occupé |
| 3 | **emballement** : le tas à son maximum et occupé à 75 % au moins, et, trois fenêtres de suite, au moins la moitié des instructions passées au GC pour moins de 10 % rendus, alors que le programme alloue (collectes demandées exprès non comptées) |
| 4 | **réserve de secours entamée** : la dernière place avant le tas plein, gardée pour le code qui réagit |

Chaque niveau n'alerte qu'une fois en montant. Sous 60 %, l'alerte est réarmée, et la réserve aussi.

`LowSpaceWatcher` reçoit l'alerte. Il est lancé avec le REPL et le bureau, et un programme peut le
lancer lui-même (`LowSpaceWatcher start`). C'est un processus de priorité 7 qui :

- vide d'abord les caches qui se refont à la demande (`LowSpaceWatcher releaseCaches` : ceux du
  rendu natif, `Color caches`) ; s'il y avait quelque chose à rendre, il n'interrompt personne cette
  fois (le cycle suivant montre la place rendue). Une alerte donnée avant son lancement (l'image de la
  page démarre au-dessus de 75 %) ne revient qu'une fois l'occupé redescendu sous 60 % : à son
  lancement, il vide donc les caches si le niveau est déjà au moins 1 ;
- appelle ses abonnés : `LowSpaceWatcher when: [:level :percent | …]`, retiré par `remove:` ;
- sans abonné, écrit au Transcript ;
- au bureau, affiche une notification (`#warning`, ou `#error` à partir du niveau 2) ;
- aux niveaux 2 à 4, interrompt le processus qui a le plus alloué depuis l'alerte précédente, parmi
  les priorités 1 à 5. Celui-ci reçoit une `LowSpaceError`, une erreur reprenable, ou une
  `VatQuotaError` s'il est dans un vat léger : son tour échoue. `LowSpaceWatcher interrupting: false`
  pour seulement prévenir.

```smalltalk
LowSpaceWatcher when: [:level :pct |
  level >= 2 ifTrue: [MonCache vider]].
```

## Light vats: the heap is never theirs to fill

A light vat shares the heap of the VM, but it cannot drive the VM to a full heap. The runtime keeps a
**room for the host**: the low-space spare, then as much again (at least 1 MB, 1/32 of the maximum
heap, two nurseries; 4.4 MB for the 64 MB heap of the test harnesses).

- When a process of a light vat allocates while, after a full collection, less than that room is
  left, the vat is out of the heap: its turn fails with a `VatQuotaError` ("heap exhausted: the vat
  was stopped"), its promise is broken, and the vat is stopped (`stopReason`). Its memory becomes
  garbage. A vat that catches the error and allocates again, or a process of the vat outside its
  turns, is stopped at once.
- A big object that would eat into that room is refused to the vat (the ordinary error of
  `basicNew:`, the vat goes on). A vat never takes the low-space spare.
- In a container, where a GC runaway (level 3) is fatal, a runaway that a vat drives stops the vat,
  not the container.
- The host and the other vats keep working. The host can still use the room, then the spare (alert
  level 4); a trap 2 is the last resort, outside any vat.

The vat that is stopped is the one whose process allocates when the heap reaches that room: in
practice the vat that fills the heap. For a bound per vat, set its quotas (`maxMemory:`,
`maxTurnBytes:`, docs/vats.md).

## Vats légers : quota de GC

Le travail du GC que provoquent les allocations d'un vat lui est facturé : `aVat gcInstructions`.
L'hôte peut poser un plafond, `aVat maxGcInstructions: n`, vérifié après chaque tour. Au-delà, le
vat est arrêté comme pour ses autres quotas (`stopReason` : « GC quota of the vat exceeded »). Le
code du vat ne peut pas changer son propre plafond.

## Conteneurs

Un conteneur cloné (`VmWorld new`) ne grandit pas. Il part du plus grand de deux tailles : la
taille de départ de l'hôte, ou deux fois son occupé. Il ne reprend pas la taille que l'hôte a
atteinte en grandissant.

Il n'a ni veilleur ni réserve de secours. Rempli de vivants, il meurt (`deathReason` : « tas
plein »), y compris quand le GC s'emballe, et l'hôte continue.
