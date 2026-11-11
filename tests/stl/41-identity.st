"IdentityDictionary et IdentitySet (clés par identité) ; nil comme clé (sentinelle des cases vides) ;
 Dictionary et Set inchangés pour les clés égales"
Object subclass: IdKey [
  | v |
  IdKey class >> v: x [ ^self new setV: x ]
  setV: x [ v := x ]
  = other [ ^(other isKindOf: IdKey) and: [v = other v] ]
  hash [ ^v hash ]
  v [ ^v ]
  printOn: s [ s nextPutAll: 'IdKey('; print: v; nextPutAll: ')' ]
]
Eval [
  | d id s ids a b big oc k1 k2 r max min arr |
  "--- égalité contre identité : chaînes égales mais distinctes"
  a := 'abc' copy. b := 'abc' copy.
  d := Dictionary new. d at: a put: 1; at: b put: 2.
  d size printNl.
  (d at: a) printNl.
  id := IdentityDictionary new. id at: a put: 1; at: b put: 2.
  id size printNl.
  (id at: a) printNl.
  (id at: b) printNl.
  (id at: 'abc' ifAbsent: [#absente]) printNl.
  (id includesKey: a) printNl.
  (id includesKey: 'abc' copy) printNl.
  "objets dont = est redéfini"
  k1 := IdKey v: 7. k2 := IdKey v: 7.
  d := Dictionary new. d at: k1 put: #un; at: k2 put: #deux.
  d size printNl.
  id := IdentityDictionary new. id at: k1 put: #un; at: k2 put: #deux.
  id size printNl.
  (id at: k1) printNl.
  (id at: k2) printNl.
  ((Set new add: k1; add: k2; yourself) size) printNl.
  ((IdentitySet new add: k1; add: k2; add: k1; yourself) size) printNl.

  "--- clés qui gardent leur identité : symboles, SmallIntegers (bornes), caractères, booléens"
  max := (1 bitShift: 61) - 1 + (1 bitShift: 61).
  min := max negated - 1.
  id := IdentityDictionary new.
  id at: #sym put: 1; at: 'sym' asSymbol put: 2.
  id size printNl.
  (id at: #sym) printNl.
  id := IdentityDictionary new.
  #(0 1 -1 1000) do: [:i | id at: i put: i * 10].
  id at: max put: #max; at: min put: #min.
  (id at: -1) printNl.
  (id at: 1000) printNl.
  (id at: max) printNl.
  (id at: min) printNl.
  (id at: 2 ifAbsent: [#absente]) printNl.
  id size printNl.
  id := IdentityDictionary new.
  id at: $a put: 1; at: (Character value: 97) put: 2.
  id size printNl.
  id at: (Character value: 300) put: 3; at: (Character value: 300) put: 4.
  id size printNl.
  id := IdentityDictionary new.
  id at: true put: #vrai; at: false put: #faux.
  (Array with: (id at: true) with: (id at: false)) printNl.

  "--- nil est une clé comme une autre (les quatre classes)"
  d := Dictionary new. d at: nil put: #rien.
  (d at: nil) printNl.
  (d includesKey: nil) printNl.
  d size printNl.
  d removeKey: nil.
  (d includesKey: nil) printNl.
  id := IdentityDictionary new. id at: nil put: 1; at: nil put: 2.
  id size printNl.
  (id at: nil) printNl.
  ((Set new add: nil; add: nil; yourself) size) printNl.
  ((IdentitySet new add: nil; yourself) includes: nil) printNl.
  (Dictionary new includesKey: nil) printNl.

  "--- clé modifiée après insertion : son hash change, son identité non"
  oc := OrderedCollection new.
  d := Dictionary new. d at: oc put: #liste.
  id := IdentityDictionary new. id at: oc put: #liste.
  oc add: 1; add: 2; add: 3.
  (id at: oc ifAbsent: [#perdue]) printNl.
  (id includesKey: oc) printNl.

  "--- croissance, retrait, parcours"
  arr := (1 to: 600) collect: [:i | IdKey v: i \\ 10].
  id := IdentityDictionary new.
  arr do: [:x | id at: x put: x v].
  id size printNl.
  (arr allSatisfy: [:x | (id at: x) = x v]) printNl.
  d := Dictionary new. arr do: [:x | d at: x put: 0]. d size printNl.
  1 to: 600 by: 2 do: [:i | id removeKey: (arr at: i)].
  id size printNl.
  ((1 to: 600) allSatisfy: [:i | (id includesKey: (arr at: i)) = i even]) printNl.
  r := [id removeKey: (arr at: 1)] on: Error do: [:e | e messageText].
  r printNl.
  (id removeKey: (arr at: 1) ifAbsent: [#absente]) printNl.
  (id at: (arr at: 2) ifAbsentPut: [#nouveau]) printNl.
  (id at: #pas ifAbsentPut: [#nouveau]) printNl.
  r := 0. id keysAndValuesDo: [:kk :vv | r := r + 1].
  r printNl.
  id keys size printNl.
  id values size printNl.
  r := [IdentityDictionary new at: 3] on: Error do: [:e | e messageText].
  r printNl.

  "--- retraits : toutes les tailles (suites de cases qui font le tour du tableau), clés retirées
   absentes, les autres toujours là, réinsertion"
  r := true.
  1 to: 60 do: [:n | | dd |
    dd := Dictionary new.
    1 to: n do: [:i | dd at: i * 7 put: i].
    1 to: n by: 3 do: [:i | dd removeKey: i * 7].
    1 to: n do: [:i | (dd includesKey: i * 7) = (i - 1 \\ 3 ~= 0) ifFalse: [r := false]].
    dd size = (n - (n + 2 // 3)) ifFalse: [r := false].
    1 to: n by: 3 do: [:i | dd at: i * 7 put: i].
    (1 to: n) do: [:i | (dd at: i * 7) = i ifFalse: [r := false]].
    dd size = n ifFalse: [r := false]].
  r printNl.

  "--- identité à travers une collecte et un becomeForward:"
  k1 := IdKey v: 1. k2 := IdKey v: 2.
  id := IdentityDictionary new. id at: k1 put: #a; at: k2 put: #b.
  ids := IdentitySet new. ids add: k1; add: k2.
  Smalltalk gc.
  (Array with: (id at: k1) with: (id at: k2) with: (ids includes: k1)) printNl.
  big := IdKey v: 99.
  k1 becomeForward: big.
  (id at: big ifAbsent: [#perdue]) printNl.
  (ids includes: big) printNl.

  "--- IdentitySet"
  s := IdentitySet new.
  a := 'z' copy. b := 'z' copy.
  s add: a; add: b; add: a; add: #y; add: #y; add: 5; add: 5.
  s size printNl.
  (s includes: a) printNl.
  (s includes: 'z' copy) printNl.
  s remove: a.
  (Array with: s size with: (s includes: a) with: (s includes: b)) printNl.
  r := 0. s do: [:e | r := r + 1].
  r printNl.
  (s isKindOf: Set) printNl.
  (IdentityDictionary new isKindOf: Dictionary) printNl.
  IdentityDictionary new printNl.
  (IdentityDictionary new at: 1 put: 2; yourself) printNl
]
