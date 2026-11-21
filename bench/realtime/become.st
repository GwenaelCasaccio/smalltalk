"becomeForward: : mesures en temps réel (plan du become rapide).
 Lancer : ./target/release/st --compiler lisp bench/realtime/become.st (ne touche à aucun fichier).
 Chaque mesure : n objets (jeunes ou vieillis) remplacés par n autres, avec le noyau seul puis avec
 300 000 objets vivants de plus ; base objet : lecture d'une collection paresseuse (un becomeForward:
 par lot chargé) et éviction."
Object subclass: BecomeBench [
  | a b |
  a [ ^a ] a: x [ a := x ]
]
Eval [
  | us measure keep run gcs |
  us := [:blk | | t0 | t0 := Delay clock. blk value. Delay clock - t0].
  "n objets anciens (vieillis par des collectes) ou jeunes, remplacés ; un tableau tient les anciens"
  measure := [:n :old | | olds news holder t |
    olds := (1 to: n) collect: [:i | BecomeBench new a: i; yourself].
    holder := Array new: n.
    1 to: n do: [:i | holder at: i put: (olds at: i)].
    old ifTrue: [Smalltalk gc].
    news := (1 to: n) collect: [:i | BecomeBench new a: i + 1; yourself].
    t := us value: [olds primBecomeForward: news].
    ((holder at: 1) a = 2 and: [(holder at: n) a = (n + 1)]) ifFalse: [self error: 'become faux'].
    t].
  run := [:label |
    #(1 64 1000) do: [:n | | ty to |
      ty := (1 to: 5) inject: 0 into: [:m :k | m + (measure value: n value: false)].
      to := (1 to: 5) inject: 0 into: [:m :k | m + (measure value: n value: true)].
      Transcript showCr: label , ' n=' , n printString , ' : jeunes ' , (ty // 5) printString , ' µs, anciens ' ,
        (to // 5) printString , ' µs']].
  Transcript showCr: 'objets vivants : ' , (Smalltalk gcStats at: #liveBytes) printString , ' octets'.
  run value: 'noyau'.
  keep := (1 to: 300000) collect: [:i | Array with: i with: i printString].
  Smalltalk gc.
  Transcript showCr: 'objets vivants : ' , (Smalltalk gcStats at: #liveBytes) printString , ' octets'.
  run value: '+300 000'.
  keep size printNl.
  "become: (échange) : même forme (sur place) et formes différentes (copies + transfert croisé)"
  "(chaque mesure deux fois : la première compte la compilation du code neuf par le JIT)"
  #(1 64 1000 1000) do: [:n | | xs ys t1 t2 |
    xs := (1 to: n) collect: [:i | BecomeBench new a: i; yourself].
    ys := (1 to: n) collect: [:i | BecomeBench new a: 0 - i; yourself].
    Smalltalk gc.
    t1 := us value: [xs elementsExchangeIdentityWith: ys].
    xs := (1 to: n) collect: [:i | Array new: 3].
    ys := (1 to: n) collect: [:i | Array new: 5].
    Smalltalk gc.
    t2 := us value: [xs elementsExchangeIdentityWith: ys].
    Transcript showCr: 'become: n=' , n printString , ' : même forme ' , t1 printString , ' µs, formes différentes ' , t2 printString , ' µs'].
  "collectes complètes faites pendant un becomeForward: (la cause du coût)"
  gcs := (Smalltalk gcStats at: #collections) - (Smalltalk gcStats at: #minorCollections).
  (Array with: Object new) primBecomeForward: (Array with: Object new).
  Transcript showCr: 'collectes complètes pour un becomeForward: : ' , ((Smalltalk gcStats at: #collections) - (Smalltalk gcStats at: #minorCollections) - gcs) printString
]
