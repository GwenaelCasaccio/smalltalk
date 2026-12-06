"Références faibles (cellules du GC, 15-gc.lisp) : objet mort (collecte complète, collecte mineure
 seule), objet vivant suivi quand il bouge (survivant, promu, compactage), becomeForward:,
 entiers, release, finalisation (WeakRegistry)"
Object subclass: WkHelper [
  | keep |
  keep [ ^keep ]
  keep: x [ keep := x ]
  "un objet que seule la WeakRef désigne (créé dans une méthode : rien ne reste sur la pile du do-it)"
  WkHelper class >> weakToGarbage [ ^WeakRef on: (Array new: 5) ]
  "l'action ne doit pas tenir l'objet : un bloc créé ici garderait ce contexte, donc l'objet resté
   sur sa pile"
  WkHelper class >> registerGarbageIn: aRegistry action: aBlock [
    aRegistry add: (Array new: 3) action: aBlock.
    ^nil
  ]
  "collectes mineures : de quoi remplir l'eden plusieurs fois"
  WkHelper class >> churn [ 1 to: 200000 do: [:i | Array new: 10]. ^nil ]
  WkHelper class >> minors [ ^Smalltalk gcStats at: #minorCollections ]
]
Eval [
  | h w ws n log reg a b c0 strong |
  h := WkHelper new.
  "objet mort : collecte complète"
  w := WkHelper weakToGarbage.
  (w value isKindOf: Array) printNl.
  Smalltalk gc.
  w value printNl.
  w isAlive printNl.
  "objet mort : collectes mineures seulement (pas de collecte complète)"
  n := Smalltalk gcStats at: #collections.
  w := WkHelper weakToGarbage.
  c0 := WkHelper minors.
  WkHelper churn.
  (WkHelper minors > c0) printNl.
  w value printNl.
  "objet vivant : suivi quand il bouge (recopié, promu, compacté)"
  h keep: (Array with: 1 with: 2 with: 3).
  w := WeakRef on: h keep.
  WkHelper churn.
  (w value == h keep) printNl.
  Smalltalk gc.
  (w value == h keep) printNl.
  Smalltalk compact.
  (w value == h keep) printNl.
  w value printNl.
  "becomeForward: : la référence suit le remplaçant"
  a := Array with: 'ancien'.
  b := Array with: 'nouveau'.
  h keep: a.
  w := WeakRef on: a.
  a becomeForward: b.
  w value printNl.
  Smalltalk gc.
  w value printNl.
  "entiers et nil : jamais morts"
  w := WeakRef on: 42.
  Smalltalk gc.
  w value printNl.
  "release : la cellule est rendue"
  w := WeakRef on: h.
  w release.
  w value printNl.
  w release.
  "beaucoup de références, la moitié vivante"
  strong := (1 to: 1000) collect: [:i | Array new: i \\ 7].
  ws := (1 to: 1000) collect: [:i | i odd ifTrue: [WeakRef on: (strong at: i)] ifFalse: [WkHelper weakToGarbage]].
  h keep: strong.
  strong := nil.
  Smalltalk gc.
  WkHelper churn.
  ((ws select: [:x | x value notNil]) size) printNl.
  "finalisation"
  log := OrderedCollection new.
  reg := WeakRegistry new.
  WkHelper registerGarbageIn: reg action: [log add: #mort].
  reg add: h action: [log add: #vivant].
  reg size printNl.
  "le même chemin une seconde fois (un autre registre) écrase les cases des cadres réutilisés
   (traduction du JIT comprise) où l'objet enregistré a pu rester au-dessus de sp"
  WkHelper registerGarbageIn: WeakRegistry new action: [nil].
  "deux collectes : Smalltalk gc est une boucle Smalltalk (collecte par tranches), ses cadres
   déplacent les cases réutilisées ; une valeur restée au-dessus de sp d'une pile vivante peut
   retenir l'objet le temps d'une collecte"
  Smalltalk gc.
  Smalltalk gc.
  reg finalize.
  log asArray printNl.
  reg size printNl.
  (WeakRef clearedCount > 500) printNl
]
"registre par défaut : son processus exécute les actions après la collecte (enregistrement dans
 un Eval à part : sa pile est finie quand on vérifie ; une pile encore en usage peut garder une
 ancienne valeur au-dessus de sp, que le GC parcourt)"
Eval [
  Smalltalk at: #WkLog put: OrderedCollection new.
  WkHelper registerGarbageIn: WeakRegistry default action: [WkLog add: #mort].
  nil
]
Eval [
  | n |
  n := 0.
  [WkLog isEmpty and: [n < 20]] whileTrue: [Smalltalk gc. (Delay forMilliseconds: 5) wait. n := n + 1].
  WkLog asArray printNl
]
