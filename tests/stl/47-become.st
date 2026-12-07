"becomeForward: : toutes les références suivent le remplaçant — tableau ancien, temporaires, pile
 d'un processus suspendu (receveur compris), bloc qui a l'ancien pour receveur, dictionnaire par
 identité (hachage gardé), référence faible, argument d'une primitive, ==, tableau remplacé ;
 objets jeunes puis anciens (collectes avant le remplacement) ; nombre de collectes complètes"
Object subclass: BecomeT [
  | a |
  a [ ^a ] a: x [ a := x ]
  getter [ ^[a] ]
  waitOn: sem then: out [ sem wait. out add: a. out add: self a ]
  same: other [ ^self == other ]
]
Eval [
  | run |
  run := [:old | | x y arr arr2 holder d w sem out p blk ref full r |
    x := BecomeT new a: 1; yourself.
    y := BecomeT new a: 2; yourself.
    arr := Array with: 10 with: 20.
    arr2 := Array with: 30 with: 40 with: 50.
    holder := Array with: x with: arr.
    d := IdentityDictionary new. d at: x put: #cle.
    w := WeakRef on: x.
    blk := x getter.
    sem := Semaphore new. out := OrderedCollection new.
    p := [x waitOn: sem then: out] fork.
    Processor yield.
    old ifTrue: [Smalltalk gc. Smalltalk gc].
    full := (Smalltalk gcStats at: #collections) - (Smalltalk gcStats at: #minorCollections).
    r := (Array with: x with: arr) primBecomeForward: (Array with: y with: arr2).
    full := (Smalltalk gcStats at: #collections) - (Smalltalk gcStats at: #minorCollections) - full.
    sem signal.
    "le processus réveillé finit (une tranche de temps peut le couper entre ses deux add:)"
    [p isTerminated] whileFalse: [Processor yield].
    {(holder at: 1) == y. x == y. x a. blk value. out asArray. d at: y ifAbsent: [nil]. w value == y.
     (holder at: 2) size. ((Array new: 3) primReplaceFrom: 1 to: 3 with: (holder at: 2) startingAt: 1; yourself).
     (OrderedCollection with: (holder at: 1)) includes: y. (holder at: 1) a} printNl.
    ('collectes complètes : ' , full printString) displayNl.
    "une référence restée vers l'ancien (tableau ancien que rien n'a réécrit) : chaque usage suit"
    ref := holder at: 1.
    {ref class name. ref isNil. (ref perform: #a). y same: ref. ref same: y. (ref instVarAt: 1).
     ref == y. y == ref. (Array with: ref) first == y. ref respondsTo: #same:} printNl.
    old ifTrue: [
      {(Lisp globalNamed: 'fwd-live') value. Smalltalk gc. (Lisp globalNamed: 'fwd-live') value. (holder at: 1) == y} printNl]].
  run value: false.
  run value: true
]
"épreuve : 60 tours de remplacements paresseux d'objets anciens, pendant que des références sont
 recopiées entre deux tableaux anciens et que des allocations déclenchent collectes mineures et
 cycles de marquage ; chaque référence désigne la dernière génération de son objet, le tas reste
 cohérent (heap-verify)"
Eval [
  | n objs aa bb gen seed rnd ok |
  n := 300.
  objs := (1 to: n) collect: [:i | BecomeT new a: i * 10000; yourself].
  aa := objs copy. bb := objs reverse.
  gen := Array new: n withAll: 0.
  Smalltalk gc. Smalltalk gc.
  seed := 12345.
  rnd := [:m | seed := seed * 1103515245 + 12345 \\ 2147483648. seed \\ m + 1].
  1 to: 60 do: [:round | | olds news |
    olds := OrderedCollection new. news := OrderedCollection new.
    1 to: 5 do: [:k | | i |
      i := rnd value: n.
      (olds anySatisfy: [:o | o a // 10000 = i]) ifFalse: [
        gen at: i put: (gen at: i) + 1.
        olds add: (aa at: i).
        news add: (BecomeT new a: i * 10000 + (gen at: i); yourself)]].
    olds asArray primBecomeForward: news asArray.
    1 to: 20 do: [:k | | i j | i := rnd value: n. j := rnd value: n. bb at: j put: (aa at: i)].
    1 to: 300 do: [:k | Array new: 20]].
  ok := true.
  aa doWithIndex: [:x :i | (x a // 10000 = i and: [x a \\ 10000 = (gen at: i)]) ifFalse: [ok := false]].
  bb do: [:x | | i | i := x a // 10000. (x a \\ 10000 = (gen at: i) and: [(aa at: i) == x]) ifFalse: [ok := false]].
  ok printNl.
  Smalltalk gc.
  (Lisp evaluate: '(heap-verify)') printNl.
  (Lisp globalNamed: 'fwd-live') value printNl
]
"remplaçant partagé (symbole gelé, nil, classe) : il garde son hachage ; les sélecteurs restent
 trouvés (avant : #new prenait le hachage du remplacé, tout envoi de new échouait, tas plein)"
Eval [
  | a k s h |
  #(#new #size nil) , {Object} do: [:target |
    a := OrderedCollection with: 1. k := Array with: a.
    h := target identityHash.
    a becomeForward: target.
    {k first == target. target identityHash = h} printNl].
  1 to: 2000 do: [:i | OrderedCollection new add: i; yourself].
  {#(3 1 2) asSortedCollection asArray. #(1 2) size. Object new class} printNl.
  "remplaçant ordinaire : il prend le hachage du remplacé, la table par identité le trouve"
  a := OrderedCollection new. s := IdentitySet new. s add: a. k := Object new.
  a becomeForward: k.
  (s includes: k) printNl.
  Smalltalk gc.
  (Lisp evaluate: '(heap-verify)') printNl
]
