"Banc contrôlé de l'abaissement des versions optimisées (épique #467, étape 3) : optimiseur automatique coupé, version construite, passée ou non par SsaOptimizer, liée explicitement, mesurée en instructions de la VM. st --st-jit 1 --st-opt 1 bench/realtime/irlowering.st"
Object subclass: CPt [ | x y | x [ ^x ] y [ ^y ] setX: a y: b [ x := a. y := b ] dot: p [ ^(x * p x) + (y * p y) ] + p [ ^CPt new setX: x + p x y: y + p y ] ]
Object subclass: CB [
  sum: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (p dot: p) + p x]. ^s ]
  inj: oc [ ^oc inject: 0 into: [:a :b | a + b] ]
  pts: n [ | p | p := CPt new setX: 0 y: 0. 1 to: n do: [:i | p := p + (CPt new setX: 1 y: 2)]. ^p x ]
  cnt: n [ | c | c := 0. 1 to: n do: [:i | (i bitAnd: 3) = 0 ifTrue: [c := c + 1]]. ^c ]
]
Integer extend [ cbFib [ self < 2 ifTrue: [^self]. ^(self - 1) cbFib + (self - 2) cbFib ] ]
Eval [ | b p oc run |
  LispEnvironment runtime swapGlobal: 'opt-threshold' with: 0.
  b := CB new. p := CPt new setX: 3 y: 4. oc := (1 to: 1000) asOrderedCollection.
  run := [:ns :warm :go :passes | | name sel m k v low i0 r before |
    name := ns at: 1. sel := ns at: 2.
    m := CB >> sel.
    k := 0. [m sendProfile isNil and: [k < 20000]] whileTrue: [warm value. k := k + 1].
    5 timesRepeat: [warm value].
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    before := Optimizer reasons copy.
    v := SsaTranslator translateVersionOf: m.
    v isNil ifTrue: [Transcript showCr: name, ' : pas de version ', m sendProfile isNil printString, ' ', ((Optimizer reasons reject: [:a | before includes: a]) collect: [:a | a key]) printString] ifFalse: [
      Optimizer mirror linkOptimized: (SsaOptimizer optimize: v passes: passes) lowered for: m dependencies: #().
      go value. go value.
      i0 := Fs sys: 74 a: '' b: nil. r := go value.
      Transcript showCr: name, ' : ', ((Fs sys: 74 a: '' b: nil) - i0 // 1000) printString, ' k instr (', r printString, ')'.
      ]].
  #(#('sum' #sum:n:) #('pts' #pts:) #('inj' #inj:)) do: [:e | | w g |
    w := (e at: 1) = 'sum' ifTrue: [[b sum: p n: 20]] ifFalse: [(e at: 1) = 'pts' ifTrue: [[b pts: 20]] ifFalse: [[b inj: oc]]].
    g := (e at: 1) = 'sum' ifTrue: [[b sum: p n: 300000]] ifFalse: [(e at: 1) = 'pts' ifTrue: [[b pts: 200000]] ifFalse: [[1 to: 300 do: [:k | b inj: oc]]]].
    run value: e value: w value: g value: SsaOptimizer passes.
    run value: {(e at: 1), '-0'. e at: 2} value: w value: g value: #()].
  "fib (#470) : JIT seul (fib-0), puis la version d'une méthode récursive à receveur SmallInteger
   (Optimizer intLowered:)"
  [:m | | i0 r |
    3 timesRepeat: [20 cbFib].
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    #('fib-0' 'fib') do: [:name |
      name = 'fib' ifTrue: [Optimizer intLowered: m].
      22 cbFib.
      i0 := Fs sys: 74 a: '' b: nil. r := 24 cbFib.
      Transcript showCr: name, ' : ', ((Fs sys: 74 a: '' b: nil) - i0 // 1000) printString, ' k instr (', r printString, ')']]
    value: Integer >> #cbFib ]
