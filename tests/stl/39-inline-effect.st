"Inlined control structures in statement position (#762): their value is dropped, so the compiler
 emits no value to pop. An empty loop body emits nothing (no PUSH_NIL; POP), an ifTrue: without an
 else is a single conditional jump, a literal statement emits nothing, and loops leave no nil. The
 values, effects, non-local returns, non-boolean conditions and the same forms used as expressions
 keep their meaning."
Object subclass: InEff [
  InEff class >> todo: n [ 1 to: n do: [:i | ]. ^n ]
  InEff class >> todoBy: n [ | k | k := 0. n to: 1 by: -2 do: [:i | k := k + i]. ^k ]
  InEff class >> while: n [ | i | i := 0. [i < n] whileTrue: [i := i + 1]. ^i ]
  InEff class >> whileEmpty: s [ [s next = 3] whileFalse. ^s next ]
  InEff class >> whileNoBody: s [ [s next; atEnd] whileFalse: []. ^s atEnd ]
  InEff class >> times: n [ | k | k := 0. n timesRepeat: []. n timesRepeat: [k := k + 2]. ^k ]
  InEff class >> repeat: n [ | k | k := 0. [k := k + 1. k >= n ifTrue: [^k]] repeat ]
  InEff class >> if: x [ | r | r := OrderedCollection new. x > 0 ifTrue: [r add: #pos]. x > 0 ifFalse: [r add: #nonpos]. x = 0 ifTrue: [r add: #zero] ifFalse: [r add: #nonzero]. x < 0 ifFalse: [r add: #nonneg] ifTrue: [r add: #neg]. ^r asArray ]
  InEff class >> ifEmpty: x [ x > 0 ifTrue: []. x > 0 ifTrue: [] ifFalse: []. ^x ]
  InEff class >> ifNil: x [ | r | r := OrderedCollection new. x isNil ifTrue: [r add: #isNil]. x notNil ifTrue: [r add: #notNil]. x notNil ifFalse: [r add: #notNotNil]. x isNil ifTrue: [r add: 1] ifFalse: [r add: 2]. ^r asArray ]
  InEff class >> literals [ 3. #sym. nil. 'str'. #(1 2). ^#done ]
  InEff class >> early: x [ x > 0 ifTrue: [^#early]. 1 to: 3 do: [:i | i = x negated ifTrue: [^i]]. ^#late ]
  InEff class >> nested: n [ | k | k := 0. 1 to: n do: [:i | 1 to: i do: [:j | j odd ifTrue: [k := k + j] ifFalse: [k := k - 1]]]. ^k ]
  InEff class >> temps: n [ | bs | bs := OrderedCollection new. 1 to: n do: [:i | | t | t := i * 10. bs add: [t]]. ^(bs collect: [:b | b value]) asArray ]
  InEff class >> values: x [ ^{x > 0 ifTrue: [1]. x > 0 ifFalse: [2]. 1 to: 2 do: [:i | ]. [false] whileTrue. 3 timesRepeat: []} ]
  InEff class >> nonBoolean [ 3 ifTrue: [^#ran]. ^#after ]
  InEff class >> nonBooleanLoop [ [nil] whileTrue: []. ^#after ]
]
"bytecodes of a compiled method, as opcode numbers (operand sizes of StBytecodes Kinds)"
Object subclass: InEffCode [
  InEffCode class >> opsOf: aMethod [
    | kinds code pc ops op k |
    kinds := #(0 0 0 0 1 1 1 1 2 1 1 1 2 0 0 2 2 0 0 0 3 3 3 1 0 0 2 0 2 1 2 2 0 2).
    code := aMethod instVarAt: 5.
    ops := OrderedCollection new. pc := 1.
    [pc <= code size] whileTrue: [
      op := code at: pc. ops add: op.
      k := kinds at: op + 1.
      pc := pc + 1 + (k = 0 ifTrue: [0] ifFalse: [k = 1 ifTrue: [1] ifFalse: [2]])].
    ^ops asArray
  ]
  InEffCode class >> ops: sel [ ^self opsOf: (InEff class compiledMethodAt: sel) ]
  "PUSH_NIL (1), PUSH_LIT (4) or PUSH_TEMP (5) immediately followed by POP (13)"
  InEffCode class >> pushPopIn: sel [
    | ops |
    ops := self ops: sel.
    1 to: ops size - 1 do: [:i | (((ops at: i) = 1 or: [(ops at: i) = 4 or: [(ops at: i) = 5]]) and: [(ops at: i + 1) = 13]) ifTrue: [^true]].
    ^false
  ]
]
Eval [
  {InEff todo: 0. InEff todo: 5. InEff todoBy: 9. InEff todoBy: 0} printNl.
  {InEff while: 0. InEff while: 7} printNl.
  {InEff whileEmpty: (ReadStream on: #(1 2 3 4)). InEff whileNoBody: (ReadStream on: #(1 2))} printNl.
  {InEff times: 0. InEff times: 4. InEff repeat: 1. InEff repeat: 5} printNl.
  {InEff if: 1. InEff if: 0. InEff if: -1} printNl.
  {InEff ifEmpty: 1. InEff ifEmpty: -1} printNl.
  {InEff ifNil: nil. InEff ifNil: 0} printNl.
  InEff literals printNl.
  {InEff early: 1. InEff early: -2. InEff early: 0} printNl.
  {InEff nested: 0. InEff nested: 4} printNl.
  (InEff temps: 3) printNl.
  {InEff values: 1. InEff values: 0} printNl.
  ([InEff nonBoolean] on: Error do: [:e | e class name]) printNl.
  ([InEff nonBooleanLoop] on: Error do: [:e | e class name]) printNl.
  "bytecodes: the empty loop body is gone, a literal statement emits nothing"
  (InEffCode ops: #todo:) printNl.
  (InEffCode ops: #literals) printNl.
  (InEffCode ops: #ifEmpty:) printNl.
  (#(#todo: #todoBy: #while: #whileEmpty: #whileNoBody: #times: #repeat: #if: #ifEmpty: #ifNil: #literals #early: #nested: #temps:)
    select: [:s | InEffCode pushPopIn: s]) printNl
]
