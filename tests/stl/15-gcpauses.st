"Plafonds des pauses du GC (plan « mémoire », étape 8.6), en instructions virtuelles (Smalltalk
 gcStats, déterministes dans les harnais) : objets courts, gros graphe ancien qui reçoit des objets
 neufs pendant les cycles, gros objets morts jeunes, récursion profonde ; chaque scénario part de
 pauses remises à zéro (Smalltalk resetGcPauses)"
Object subclass: GcPauses [
  "chaque scénario part d'un tas collecté : sans gcAtOnce, le cycle fini par finishGcCycle a pu
   commencer avant que le scénario précédent lâche ses objets, et ses déchets passaient dans le
   suivant selon la taille du noyau (big au maximum du tas, fin de cycle d'un bloc : 106 M)"
  GcPauses class >> measure: aBlock [ | s |
    Smalltalk finishGcCycle.
    Smalltalk gcAtOnce.
    Smalltalk resetGcPauses.
    aBlock value.
    s := Smalltalk gcStats.
    ^{s at: #maxPauseInstructions. s at: #remarkMaxInstructions. s at: #fullMaxInstructions. s at: #compactMaxInstructions} ]
  "pauses mesurées sous plafond (plus longue pause, remarque) et sans collecte complète ni
   compactage d'un bloc"
  GcPauses class >> check: m max: maxPause [
    ^{(m at: 1) < maxPause. (m at: 2) < 20000000. (m at: 3) = 0. (m at: 4) = 0} ]
  GcPauses class >> deep: n [
    n = 0 ifTrue: [1 to: 100000 do: [:i | Array new: 4]. ^0].
    ^(self deep: n - 1) + 1 ]
]
Eval [ | keep r |
  r := Dictionary new.
  r at: #small put: (GcPauses measure: [1 to: 200000 do: [:i | Array new: 4]]).
  r at: #mutate put: (GcPauses measure: [| k |
    keep := (1 to: 40000) collect: [:i | Array new: 10].
    k := 0.
    1 to: 300000 do: [:i | k := k + 1 \\ 40000. (keep at: k + 1) at: 1 put: (Array new: 2)]]).
  keep := nil.
  r at: #big put: (GcPauses measure: [1 to: 300 do: [:i | Array new: 50000]]).
  r at: #deep put: (GcPauses measure: [GcPauses deep: 5000]).
"plafonds : environ deux fois les mesures (étape 8.6, toutes variantes : small 1,4 M, mutate 45 M,
   big 1,4 M, deep 7,3 M instructions)"
  (GcPauses check: (r at: #small) max: 3000000) printNl.
  (GcPauses check: (r at: #mutate) max: 100000000) printNl.
  (GcPauses check: (r at: #big) max: 3000000) printNl.
  (GcPauses check: (r at: #deep) max: 15000000) printNl
]
