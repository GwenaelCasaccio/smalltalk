"Stack depths of compiled bytecodes (#762: statements drop no value, so the compiler emits no
 PUSH_NIL; POP; it must never unbalance the stack). An independent walk of every path of every
 kernel method and block: each instruction is reached with one depth, none goes below zero, and the
 header's stack is exactly the compiler's maximum + 2 (StAssembler). The verifier (method-verify!)
 checks consistency and the upper bound only. Also the forms whose value is dropped: empty blocks in
 to:do:, whileTrue:, ifTrue:, ifTrue:ifFalse: with one empty arm, nested, and in value position."
Object subclass: BcDepth [
  BcDepth class >> kinds [ ^#(0 0 0 0 1 1 1 1 2 1 1 1 2 0 0 2 2 0 0 0 3 3 3 1 0 0 2 0 2 1 2 2 0 2) ]
  BcDepth class >> delta: op y: y [
    op <= 8 ifTrue: [^1].
    op = 23 ifTrue: [^1].
    op = 13 ifTrue: [^-1].
    op = 14 ifTrue: [^1].
    (op = 15 or: [op = 16 or: [op = 28]]) ifTrue: [^0 - y].
    op = 26 ifTrue: [^-1].
    (op = 17 or: [op = 19 or: [op = 21 or: [op = 22]]]) ifTrue: [^-1].
    ^0
  ]
  "nil when the depths agree on every path and the header's stack is the maximum + 2, else why"
  BcDepth class >> check: m [
    | code depths work pc d op k y max n t r |
    code := m instVarAt: 5.
    depths := Array new: code size + 1.
    work := OrderedCollection new. work add: 1 -> 0. max := 0.
    [work isEmpty] whileFalse: [
      r := work removeLast. pc := r key. d := r value.
      [pc notNil] whileTrue: [
        pc > code size ifTrue: [^'falls off the end'].
        (depths at: pc) notNil
          ifTrue: [(depths at: pc) = d ifFalse: [^'depth ' , (depths at: pc) printString , ' and ' , d printString , ' at ' , (pc - 1) printString]. pc := nil]
          ifFalse: [
            depths at: pc put: d.
            op := code at: pc.
            op > 33 ifTrue: [^'opcode ' , op printString].
            (op between: 29 and: 33) ifTrue: [^nil].
            k := self kinds at: op + 1.
            n := pc + 1 + (k = 0 ifTrue: [0] ifFalse: [k = 1 ifTrue: [1] ifFalse: [2]]).
            y := k = 2 ifTrue: [code at: pc + 2] ifFalse: [0].
            d := d + (self delta: op y: y).
            d < 0 ifTrue: [^'underflow at ' , (pc - 1) printString].
            d > max ifTrue: [max := d].
            (op between: 20 and: 22) ifTrue: [
              t := (code at: pc + 1) + ((code at: pc + 2) bitShift: 8) + 1.
              work add: t -> d].
            pc := (op = 20 or: [op between: 17 and: 19]) ifTrue: [nil] ifFalse: [n]]]].
    (m instVarAt: 3) = (max + 2) ifFalse: [^'stack ' , (m instVarAt: 3) printString , ' for a maximum of ' , max printString].
    ^nil
  ]
  "each compiled method and block of m"
  BcDepth class >> methodsDo: aBlock of: m [
    aBlock value: m.
    (m instVarAt: 4) do: [:l | (l isKindOf: CompiledMethod) ifTrue: [self methodsDo: aBlock of: l]]
  ]
  BcDepth class >> problemsOf: aClass [
    | bad |
    bad := OrderedCollection new.
    {aClass. aClass class} do: [:b |
      b selectorsAndMethodsDo: [:s :m |
        self methodsDo: [:x | | why | why := self check: x. why isNil ifFalse: [bad add: m printString , ' ' , why]] of: m]].
    ^bad asArray
  ]
  "PUSH_NIL, PUSH_LIT or PUSH_TEMP immediately followed by POP, in m or its blocks"
  BcDepth class >> hasPushPop: m [
    self methodsDo: [:x | | code pc op k |
      code := x instVarAt: 5. pc := 1.
      [pc < code size] whileTrue: [
        op := code at: pc.
        k := self kinds at: op + 1.
        pc := pc + 1 + (k = 0 ifTrue: [0] ifFalse: [k = 1 ifTrue: [1] ifFalse: [2]]).
        ((op = 1 or: [op = 4 or: [op = 5]]) and: [pc <= code size and: [(code at: pc) = 13]]) ifTrue: [^true]]] of: m.
    ^false
  ]
  BcDepth class >> forged: bytes stack: n [
    | x b |
    b := ByteArray new: bytes size.
    bytes doWithIndex: [:v :i | b at: i put: v].
    x := CompiledMethod basicNew.
    x instVarAt: 1 put: 0; instVarAt: 2 put: 0; instVarAt: 3 put: n; instVarAt: 4 put: #(); instVarAt: 5 put: b;
      instVarAt: 6 put: #forged; instVarAt: 7 put: Object; instVarAt: 8 put: 0.
    ^x
  ]
]
Object subclass: BcDepthForms [
  todoEmpty: n [ 1 to: n do: [:i | ]. ^n ]
  byEmpty: n [ n to: 1 by: -1 do: [:i | ]. ^n ]
  whileEmpty: n [ | i | i := 0. [(i := i + 1) < n] whileTrue: []. [i > 0] whileTrue: [i := i - 1]. [(i := i + 1) >= n] whileFalse. ^i ]
  timesEmpty: n [ n timesRepeat: []. ^n ]
  ifEmpty: x [ x ifTrue: []. x ifFalse: []. ^x ]
  ifOneArm: x [ | r | x ifTrue: [r := 1] ifFalse: []. x ifTrue: [] ifFalse: [r := 2]. x ifFalse: [] ifTrue: [r := r + 10]. ^r ]
  ifBothEmpty: x [ x ifTrue: [] ifFalse: []. ^x ]
  nested: n [ | k | k := 0. 1 to: n do: [:i | 1 to: i do: [:j | ]. i odd ifTrue: [] ifFalse: [1 to: i do: [:j | k := k + j]]. [false] whileTrue: []]. ^k ]
  nestedIf: x y: y [ | r | r := 0. x ifTrue: [y ifTrue: [] ifFalse: [r := 1]] ifFalse: [y ifTrue: [r := 2] ifFalse: []]. ^r ]
  returns: x at: k [ x ifTrue: [^1] ifFalse: []. 1 to: 3 do: [:i | i = k ifTrue: [^i]]. ^0 ]
  "value position: unchanged, the forms leave a value"
  values: x [ ^{x ifTrue: []. x ifTrue: [] ifFalse: [1]. x ifTrue: [2] ifFalse: []. 1 to: 2 do: [:i | ]. [false] whileTrue: []. 2 timesRepeat: []. [:a | ] value: 3. []} ]
]
TestCase subclass: BytecodeDepthTest [
  testKernelMethods [
    <timeout: 600000>
    | bad n |
    bad := OrderedCollection new. n := 0.
    Smalltalk allClasses do: [:c | n := n + 1. bad addAll: (BcDepth problemsOf: c)].
    (self expect: n > 1000) to beTrue.
    (self expect: (bad first: (bad size min: 10)) asArray) to equal: #()
  ]
  testFormsBalanced [
    (self expect: (BcDepth problemsOf: BcDepthForms)) to equal: #().
    (self expect: (BcDepth problemsOf: BytecodeDepthTest)) to equal: #()
  ]
  testNoPushPop [
    | found |
    found := #(#todoEmpty: #byEmpty: #whileEmpty: #timesEmpty: #ifEmpty: #ifOneArm: #ifBothEmpty: #nested: #nestedIf:y: #returns:at:)
      select: [:s | BcDepth hasPushPop: (BcDepthForms compiledMethodAt: s)].
    found := found asArray.
    (self expect: found) to equal: #()
  ]
  testFormsValues [
    | f |
    f := BcDepthForms new.
    (self expect: {f todoEmpty: 3. f byEmpty: 3. f whileEmpty: 4. f timesEmpty: 2. f ifEmpty: true. f ifEmpty: false}) to equal: #(3 3 4 2 true false).
    (self expect: {f ifOneArm: true. f ifOneArm: false. f ifBothEmpty: true}) to equal: #(11 2 true).
    (self expect: {f nested: 0. f nested: 4}) to equal: #(0 13).
    (self expect: {f nestedIf: true y: true. f nestedIf: true y: false. f nestedIf: false y: true. f nestedIf: false y: false}) to equal: #(0 1 2 0).
    (self expect: {f returns: true at: 2. f returns: false at: 2. f returns: false at: 7}) to equal: #(1 2 0)
  ]
  testValuePosition [
    | v |
    v := BcDepthForms new values: true.
    (self expect: (v first: 7) asArray) to equal: #(nil nil 2 nil nil 2 nil).
    (self expect: (v at: 8) value) to beNil.
    v := BcDepthForms new values: false.
    (self expect: (v first: 3) asArray) to equal: #(nil 1 nil).
    (self expect: (BcDepth hasPushPop: (BcDepthForms compiledMethodAt: #values:))) to beFalse
  ]
  "the checker itself: an unbalanced join and an inexact stack are reported"
  testCheckerCatchesImbalance [
    (self expect: (BcDepth check: (BcDepth forged: #(2 21 5 0 1 13 18) stack: 4))) to equal: 'depth 1 and 0 at 5'.
    (self expect: (BcDepth check: (BcDepth forged: #(1 13 18) stack: 5))) to equal: 'stack 5 for a maximum of 1'.
    (self expect: (BcDepth check: (BcDepth forged: #(13 18) stack: 2))) to equal: 'underflow at 0'.
    (self expect: (BcDepth check: (BcDepth forged: #(1 13 18) stack: 3))) to beNil
  ]
]
