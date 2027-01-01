"The symbol table of the runtime is an object of the old heap, of class SymbolTable (40-collection.st):
 the runtime (sym-find, sym-put!) and SymbolTable>>like: probe it the same way, so each symbol is found
 from Smalltalk as asSymbol finds it; the table grows when it is three quarters full."
TestCase subclass: SymbolTableTest [
  testTableIsTheRuntimeOne [
    | t |
    t := SymbolTable current.
    (self expect: t class) to beIdenticalTo: SymbolTable.
    (self expect: (t includes: #printString)) to beTrue.
    (self expect: (t like: 'printString')) to beIdenticalTo: #printString.
    (self expect: (t like: 'noSuchSymbol', 'AtAllInThisTable')) to beNil.
    (self expect: (t includes: 'printString')) to beFalse
  ]
  testEverySymbolIsFoundAgain [
    | t n bad |
    t := SymbolTable current.
    n := 0. bad := OrderedCollection new.
    t do: [:s | n := n + 1. (t like: s asString) == s ifFalse: [bad add: s]].
    (self expect: bad asArray) to equal: #().
    (self expect: n) to equal: t size.
    (self expect: t size * 4 <= (t capacity * 3)) to beTrue
  ]
  testNewSymbolEntersTheTable [
    | t before s |
    t := SymbolTable current.
    before := t size.
    s := ('symbolTableTest' , 'NewOne') asSymbol.
    (self expect: t size) to equal: before + 1.
    (self expect: (t like: s asString)) to beIdenticalTo: s.
    (self expect: s asString asSymbol) to beIdenticalTo: s
  ]
  testGrowsAndKeepsEverySymbol [
    "(about 4.3 virtual seconds under ST_GC_STEP=200 ST_GC_YOUNG=65536, and 5.9 when an incremental cycle
      is under way at the gcAtOnce, which then finishes it before its own full cycle: past the default 5 s)"
    <timeout: 20000>
    | t cap made |
    t := SymbolTable current.
    cap := t capacity.
    made := OrderedCollection new.
    [t capacity = cap] whileTrue: [made add: ('grow' , made size printString , 'Sym') asSymbol].
    (self expect: t capacity) to equal: cap * 2.
    (self expect: (made allSatisfy: [:s | (t like: s asString) == s])) to beTrue.
    Smalltalk gcAtOnce.
    made doWithIndex: [:s :i | ('grow' , (i - 1) printString , 'Sym') asSymbol == s ifFalse: [self fail: s]]
  ]
  testSymbolsSurviveCollections [
    "two full collections of the whole heap (about 1.7 s of virtual time each with the current kernel):
     more than the default 5 s under ST_GC_STEP=200 ST_GC_YOUNG=65536"
    <timeout: 30000>
    | s |
    s := ('symbolTableTest' , 'Survivor') asSymbol.
    Smalltalk gcAtOnce. Smalltalk gcAtOnce.
    (self expect: (SymbolTable current like: s asString)) to beIdenticalTo: s
  ]
  testReadOnlyFromSmalltalk [
    (self expect: [SymbolTable current add: #foo]) to raise: Error.
    (self expect: [SymbolTable current remove: #printString]) to raise: Error.
    (self expect: [SymbolTable new]) to raise: Error
  ]
]
