"Conteneurs en VM imbriqués (plan des conteneurs en VM, étape 5) : chaînes profondes aux placements
 mêlés, arbre où chaque nœud crée plusieurs enfants, relais à travers les niveaux, délais imbriqués,
 destruction d'un nœud intermédiaire, World dans un VmWorld, beaucoup d'enfants à la fois (aussi
 dans le groupe de fils)"
Object subclass: VmwNest [
  "chaîne : chaque niveau crée le suivant (placements pris dans l'ordre) et ajoute son niveau"
  VmwNest class >> chain: places [
    | w rest |
    places isEmpty ifTrue: [^'feuille'].
    w := self place: places first.
    rest := places copyFrom: 2 to: places size.
    ^places first , '>' , (w evaluate: 'VmwNest chain: ' , (self literal: rest))
  ]
  VmwNest class >> place: p [
    p = #native ifTrue: [^VmWorld native].
    p = #pool ifTrue: [^VmWorld pooled].
    ^VmWorld new
  ]
  VmwNest class >> literal: symbols [
    | s |
    s := WriteStream on: (String new: 32).
    s nextPutAll: '#('.
    symbols do: [:x | s nextPutAll: x; space].
    s nextPutAll: ')'.
    ^s contents
  ]
  "arbre : chaque nœud crée `fan` enfants jusqu'à la profondeur d ; somme des feuilles (1 chacune)"
  VmwNest class >> tree: d fan: fan native: nat [
    | kids |
    d = 0 ifTrue: [^1].
    kids := (1 to: fan) collect: [:i |
      (nat and: [i = 1]) ifTrue: [VmWorld native] ifFalse: [VmWorld new]].
    ^(kids collect: [:k |
        k evaluateLater: 'VmwNest tree: ' , (d - 1) printString , ' fan: ' , fan printString , ' native: ' , nat printString])
      inject: 0 into: [:s :r | s + r value]
  ]
]
Eval [
  | w r ws |
  "chaînes de cinq niveaux"
  (VmwNest chain: #(#green #green #green #green #green)) printNl.
  (VmwNest chain: #(#native #native #native #native #native)) printNl.
  (VmwNest chain: #(#green #native #green #native #green)) printNl.
  (VmwNest chain: #(#pool #pool #pool #pool #pool)) printNl.
  (VmwNest chain: #(#pool #green #native #pool #green)) printNl.
  "arbres : 2 enfants par nœud sur 3 niveaux (8 feuilles), dont un natif par nœud"
  (VmwNest tree: 3 fan: 2 native: false) printNl.
  (VmwNest tree: 3 fan: 2 native: true) printNl.
  "relais : le petit-enfant calcule, l'enfant transmet ; une erreur au fond remonte en WorldError"
  w := VmWorld new.
  (w evaluate: '| g | g := VmWorld native. (g evaluate: ''6 * 7'') + 1') printNl.
  ([w evaluate: '| g | g := VmWorld new. g evaluate: ''1/0'''] on: WorldError do: [:e | e messageText]) printNl.
  "délai imbriqué : l'enfant attend son petit-enfant qui boucle, avec un délai ; il reste vivant"
  (w evaluate: '| g | g := VmWorld new. [g evaluate: ''[true] whileTrue'' timeoutMs: 200] on: WorldError do: [:e | g state]') printNl.
  (w evaluate: '2 + 2') printNl.
  "destruction d'un nœud intermédiaire : son petit-enfant (qui boucle sans fin, natif) disparaît avec lui"
  (w evaluate: 'Smalltalk at: #VmwG put: VmWorld native. (VmwG evaluateLater: ''[true] whileTrue''). VmwG isAlive') printNl.
  w kill.
  w state printNl.
  "anciens mondes (55-world) dans un VmWorld : l'enfant est un système complet"
  w := VmWorld native.
  (w evaluate: '(World new: 16777216) evaluate: ''3 + 4''') printNl.
  "un World est maintenant lui-même un VmWorld : on peut y créer des VmWorld"
  "(son printString ; l'état, running ou waiting, dépend du rythme)"
  (((World new: 16777216) evaluate: 'VmWorld new') startsWith: 'a VmWorld 1 (green, ') printNl.
  w kill.
  "beaucoup d'enfants à la fois, green et natifs mêlés, chacun calcule"
  ws := (1 to: 12) collect: [:i | i odd ifTrue: [VmWorld new] ifFalse: [VmWorld native]].
  r := (1 to: 12) collect: [:i | (ws at: i) evaluateLater: '| s | s := 0. 1 to: ' , (i * 1000) printString , ' do: [:j | s := s + j]. s'].
  (r collect: [:x | x value]) printNl.
  ws do: [:x | x kill].
  (ws collect: [:x | x state]) asSet asArray printNl.
  "trente conteneurs du groupe de fils à la fois (quelques fils pour tous), chacun calcule"
  ws := (1 to: 30) collect: [:i | VmWorld pooled].
  r := (1 to: 30) collect: [:i | (ws at: i) evaluateLater: '| s | s := 0. 1 to: ' , (i * 100) printString , ' do: [:j | s := s + j]. s'].
  ((r collect: [:x | x value]) inject: 0 into: [:a :b | a + b]) printNl.
  (ws collect: [:x | x placement]) asSet asArray printNl.
  ws do: [:x | x kill].
  (ws collect: [:x | x state]) asSet asArray printNl
]
