"becomeForward: : toutes les références suivent le remplaçant — tableau ancien, temporaires, pile
 d'un processus suspendu (receveur compris), bloc qui a l'ancien pour receveur, dictionnaire par
 identité (hachage gardé), référence faible, argument d'une primitive, ==, tableau remplacé ;
 objets jeunes puis anciens (collectes avant le remplacement) ; nombre de collectes complètes"
Object subclass: BecomeT [
  | a |
  a [ ^a ] a: x [ a := x ]
  getter [ ^[a] ]
  waitOn: sem then: out [ sem wait. out add: a. out add: self a ]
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
    Processor yield.
    {(holder at: 1) == y. x == y. x a. blk value. out asArray. d at: y ifAbsent: [nil]. w value == y.
     (holder at: 2) size. ((Array new: 3) primReplaceFrom: 1 to: 3 with: (holder at: 2) startingAt: 1; yourself).
     (OrderedCollection with: (holder at: 1)) includes: y. (holder at: 1) a} printNl.
    ('collectes complètes : ' , full printString) displayNl].
  run value: false.
  run value: true
]
