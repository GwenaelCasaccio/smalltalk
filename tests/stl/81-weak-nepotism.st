"Collecte complète et népotisme : un objet jeune désigné seulement par un ancien mort (resté dans
 l'ensemble mémorisé) ne survit pas à Smalltalk gc. Avant, la collecte mineure du début de gc!
 gardait le jeune (l'ensemble mémorisé est une racine des mineures) et le marquage partait des
 survivants : l'objet survivait à la collecte complète (finalisation manquée selon la taille de
 l'eden, 81-weak.st)."
Object subclass: NepHelper [
  "collectes de toute sorte : quand l'ancien tas a peu de place (gros eden, noyau qui grossit), une
   collecte est complète plutôt que mineure ; elle promeut aussi les survivants"
  NepHelper class >> minors [ ^Smalltalk gcStats at: #collections ]
  "trois collectes : ce qui vit (le contexte de l'appelant, ses temporaires) est promu
   (un survivant est promu à sa deuxième mineure, tout de suite par une complète) ; borné (un test
   golden ne boucle jamais) : sans assez de collectes, le porteur reste jeune et la première ligne le dit"
  NepHelper class >> age [
    | n k |
    n := self minors. k := 0.
    [self minors < (n + 3) and: [k < 300]] whileTrue: [1 to: 1000 do: [:i | Array new: 10]. k := k + 1].
    ^self minors >= (n + 3)
  ]
  "porteur = contexte échappé (le bloc le capture) promu : un contexte ancien reste toujours
   mémorisé ; le jeune est dans un temporaire ; au retour, le contexte est mort"
  NepHelper class >> weakByDeadContext [
    | young block |
    block := [young].
    self age.
    young := Array new: 7.
    ^WeakRef on: young
  ]
  "porteur = tableau promu ; la barrière le mémorise quand un jeune y est rangé"
  NepHelper class >> weakByDeadArray [
    | holder young |
    holder := Array new: 1.
    self age.
    young := Array new: 7.
    holder at: 1 put: young.
    ^WeakRef on: young
  ]
  NepHelper class >> registerIn: aRegistry action: aBlock [
    | young block |
    block := [young].
    self age.
    young := Array new: 3.
    aRegistry add: young action: aBlock.
    ^nil
  ]
]
Eval [
  | w reg log |
  NepHelper age printNl.
  w := NepHelper weakByDeadContext.
  (w value isKindOf: Array) printNl.
  Smalltalk gc.
  w value printNl.
  w isAlive printNl.
  w := NepHelper weakByDeadArray.
  (w value isKindOf: Array) printNl.
  Smalltalk gc.
  w value printNl.
  (Lisp evaluate: '(heap-verify)') printNl
]
"finalisation (Evals à part, comme dans 81-weak.st : la pile d'un do-it fini ne garde rien) :
 l'action est exécutée après une seule collecte complète"
Eval [
  Smalltalk at: #NepLog put: OrderedCollection new.
  Smalltalk at: #NepReg put: WeakRegistry new.
  NepHelper registerIn: NepReg action: [NepLog add: #mort].
  "le même chemin une seconde fois (un autre registre) écrase les cases des cadres réutilisés
   (traduction du JIT comprise) où l'objet enregistré a pu rester au-dessus de sp (81-weak.st) :
   le test reste à une seule collecte sans dépendre du rythme ; deux fois : le texte des Eval gardé
   en source de leur méthode #doit (88-vmworldparallel.st) décale les allocations, et une seule
   reprise ne suffisait plus sous ST_GC_STEP=200 ST_GC_YOUNG=65536"
  NepHelper registerIn: WeakRegistry new action: [nil].
  NepHelper registerIn: WeakRegistry new action: [nil].
  nil
]
Eval [
  Smalltalk gc.
  NepReg finalize.
  NepLog asArray printNl.
  NepReg size printNl
]
