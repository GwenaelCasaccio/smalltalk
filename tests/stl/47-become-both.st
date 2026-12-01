"become: (échange d'identité) : même forme (contenus échangés sur place, sans collecte) et formes
 différentes (copies et transfert croisé) ; références des deux côtés (tableau ancien, temporaires,
 bloc, processus suspendu), dictionnaire par identité, chaînes, plusieurs paires, refus ; objets
 jeunes puis anciens ; épreuve et heap-verify"
Object subclass: BecT [
  | a b |
  a [ ^a ] a: x [ a := x ]
  b [ ^b ] b: x [ b := x ]
  getter [ ^[a] ]
  waitOn: sem then: out [ sem wait. out add: a ]
]
Object subclass: BecU [
  | a |
  a [ ^a ] a: x [ a := x ]
]
Eval [
  | run full |
  full := [(Smalltalk gcStats at: #collections) - (Smalltalk gcStats at: #minorCollections)].
  run := [:old | | x y s1 s2 arr1 arr2 holder d blk sem out p f0 r1 |
    x := BecT new a: 1; b: #x; yourself.
    y := BecT new a: 2; b: #y; yourself.
    s1 := 'court' copy. s2 := 'beaucoup plus long' copy.
    arr1 := Array with: 1 with: 2. arr2 := Array with: 3 with: 4 with: 5.
    holder := {x. y. s1. s2. arr1. arr2}.
    d := IdentityDictionary new. d at: x put: #cleX. d at: y put: #cleY.
    blk := x getter.
    sem := Semaphore new. out := OrderedCollection new.
    p := [x waitOn: sem then: out] fork.
    Processor yield.
    old ifTrue: [Smalltalk gc. Smalltalk gc].
    "même forme"
    f0 := full value.
    x become: y.
    r1 := {x a. y a. (holder at: 1) a. (holder at: 2) a. (holder at: 1) == x. blk value.
      d at: x. d at: y. (holder at: 1) b. full value - f0}.
    sem signal. [out isEmpty] whileTrue: [Processor yield].
    (r1 , {out asArray}) printNl.
    "formes différentes : chaînes, tableaux"
    f0 := full value.
    (Array with: s1 with: arr1) elementsExchangeIdentityWith: (Array with: s2 with: arr2).
    {s1. s2. arr1. arr2. holder at: 3. holder at: 4. holder at: 5. holder at: 6. (holder at: 3) == s1. full value - f0} printNl].
  run value: false.
  run value: true.
  "classes différentes, même taille"
  [ | u t | u := BecU new a: 7; yourself. t := Array with: 1. t become: u. {t class name. t a. u class name. u first} printNl ] value.
  "refus"
  {[3 become: Object new] on: Error do: [:e | e messageText].
   [Object new become: nil] on: Error do: [:e | e messageText].
   [Object become: Object new] on: Error do: [:e | e messageText].
   [| o | o := Object new. (Array with: o with: o) elementsExchangeIdentityWith: (Array with: Object new with: Object new)] on: Error do: [:e | e messageText].
   [| o | o := Object new. o become: o] on: Error do: [:e | e messageText].
   [#sym become: #autre] on: Error do: [:e | e messageText]} printNl
]
"épreuve : échanges répétés d'objets anciens de tailles égales et différentes, pendant des copies de
 références et des allocations ; chaque référence suit, le tas reste cohérent"
Eval [
  | n objs aa bb ok seed rnd tag |
  n := 200.
  objs := (1 to: n) collect: [:i | i odd ifTrue: [BecT new a: i; yourself] ifFalse: [Array new: i \\ 5 + 1 withAll: i]].
  aa := objs copy. bb := objs copy.
  Smalltalk gc. Smalltalk gc.
  tag := [:o | (o isKindOf: BecT) ifTrue: [o a] ifFalse: [o first]].
  seed := 7.
  rnd := [:m | seed := seed * 1103515245 + 12345 \\ 2147483648. seed \\ m + 1].
  1 to: 60 do: [:round | | i j |
    i := rnd value: n. j := rnd value: n.
    i = j ifFalse: [
      (aa at: i) become: (aa at: j).
      "les deux tableaux tiennent les mêmes références : aa et bb échangent ensemble ; on remet aa
       dans l'ordre de ses étiquettes"
      [:t | aa at: i put: (aa at: j). aa at: j put: t] value: (aa at: i)].
    1 to: 10 do: [:k | | a | a := rnd value: n. bb at: a put: (aa at: a)].
    1 to: 200 do: [:k | Array new: 20]].
  ok := true.
  aa doWithIndex: [:o :i | (tag value: o) = i ifFalse: [ok := false]].
  bb do: [:o | (aa at: (tag value: o)) == o ifFalse: [ok := false]].
  ok printNl.
  Smalltalk gc.
  (Lisp evaluate: '(heap-verify)') printNl
]
