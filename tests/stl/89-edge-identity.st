"Identité et mémoire d'un bord (plan des bords et des vues, étape 4) : un même objet rendu deux
 fois donne le même mandataire, des deux côtés, tant que le mandataire vit (même après des
 collectes) ; un mandataire que plus rien ne tient est collecté et le bord l'oublie ; collisions de
 identityHash ; révocation"
Object subclass: IdBox [
  | items kept |
  IdBox class >> new [ ^self basicNew init ]
  init [ items := OrderedCollection new ]
  items [ <view: #v> ^items ]
  fresh [ <view: #v> ^Object new ]
  keep: x [ <view: #v> kept := x. ^nil ]
  memeQueKept: x [ <view: #v> ^x == kept ]
  collision: n [ <view: #v> ^IdCollide new n: n ]
]
"objets dont tous les identityHash se confondent"
Object subclass: IdCollide [
  | n |
  n: k [ n := k ]
  n [ <view: #v> ^n ]
  identityHash [ ^7 ]
]
Eval [
  | e p a b o c1 c2 |
  '--- même objet, même mandataire' displayNl.
  e := Edge on: IdBox new view: #v.
  p := e proxy.
  a := p items. b := p items.
  {a == b. a == p items} printNl.
  Smalltalk gc. Smalltalk gc.
  {'après deux collectes'. a == p items} printNl.
  '--- côté entrant : le même objet donné deux fois' displayNl.
  o := Object new.
  p keep: o.
  {p memeQueKept: o. p memeQueKept: Object new} printNl.
  '--- mandataires lâchés : collectés et oubliés' displayNl.
  e := Edge on: IdBox new view: #v.
  p := e proxy.
  1 to: 1000 do: [:i | p fresh].
  Smalltalk gc. Smalltalk gc.
  e proxyCount printNl.
  "gardés : restent"
  a := (1 to: 300) collect: [:i | p fresh].
  Smalltalk gc. Smalltalk gc.
  e proxyCount printNl.
  {(a collect: [:x | x]) size. (a at: 1) == (a at: 1)} printNl.
  a := nil.
  Smalltalk gc. Smalltalk gc.
  e proxyCount printNl.
  '--- même identityHash : chacun son mandataire' displayNl.
  c1 := p collision: 1.
  c2 := p collision: 2.
  {c1 == c2. c1 n. c2 n} printNl.
  c2 := nil.
  Smalltalk gc. Smalltalk gc.
  {c1 n. e proxyCount} printNl.
  '--- révocation : tout est oublié' displayNl.
  e revoke.
  e proxyCount printNl
]
