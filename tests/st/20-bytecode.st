"avec rt"
"Bytecode du runtime Smalltalk : opcodes, assembleur (littéraux, sauts), désassemblage (le
 désassembleur d'une méthode, disasm-method! du runtime en Lisp, est repris ici : le runtime en
 Smalltalk système ne l'a plus)"
SysModule subclass: RtBytecode [
  RtBytecode class >> setUp [
    Lisp call: 'om-init!' with: 65536.
    ^0
  ]
  RtBytecode class >> sym: s [
    <returns: 'Oop'>
    ^Lisp call: 'st-symbol' with: s
  ]
  "chaînes C égales"
  RtBytecode class >> str: a is: b [
    | n |
    n := Memory stringLength: a.
    (n = (Memory stringLength: b) and: [(Memory compare: a with: b count: n) = 0]) ifFalse: [
      SysRtBase putStr: a. Sys putChar: 10. SysRtBase putStr: b. Sys putChar: 10. Sys trap: 7].
    ^0
  ]
  "fait pointer le saut dont l'opérande est en pos vers la position courante (asm-patch!)"
  RtBytecode class >> patch: a at: pos [
    | here d |
    here := Lisp call: 'asm-pc' with: a.
    d := Memory at: (Memory at: a + 16).
    Memory u8At: d + pos put: (here bitAnd: 255).
    Memory u8At: d + pos + 1 put: here >> 8.
    ^here
  ]
  RtBytecode class >> pad: b n: n width: width [
    | d x |
    d := 1.
    x := n.
    [x >= 10] whileTrue: [d := d + 1. x := x quo: 10].
    [d < width] whileTrue: [Lisp call: 'sb-putc!' with: b with: 48. d := d + 1].
    ^Lisp call: 'sb-uint!' with: b with: n
  ]
  RtBytecode class >> literal: o into: b [
    <args: #('Oop' 'Word')>
    (Lisp call: 'int?' with: o) ~= 0 ifTrue: [^Lisp call: 'sb-int!' with: b with: (Lisp call: 'int-val' with: o)].
    (Lisp call: 'oop-class' with: o) = (Lisp at: 'cls-symbol') ifTrue: [
      Lisp call: 'sb-putc!' with: b with: 35.
      ^Lisp call: 'sb-oop!' with: b with: o].
    (Lisp call: 'oop-class' with: o) = (Lisp at: 'cls-string') ifTrue: [
      Lisp call: 'sb-putc!' with: b with: 39.
      Lisp call: 'sb-oop!' with: b with: o.
      ^Lisp call: 'sb-putc!' with: b with: 39].
    (Lisp call: 'oop-class' with: o) = (Lisp at: 'cls-method') ifTrue: [^Lisp call: 'sb-puts!' with: b with: '<block>'].
    ^Lisp call: 'sb-puts!' with: b with: '<obj>'
  ]
  RtBytecode class >> hasLiteral: op [
    ^op = (Lisp at: 'op-push-lit') or: [op = (Lisp at: 'op-push-global') or: [op = (Lisp at: 'op-store-global')
      or: [op = (Lisp at: 'op-send') or: [op = (Lisp at: 'op-super-send') or: [op = (Lisp at: 'op-push-block')
      or: [op = (Lisp at: 'op-send-arith') or: [op = (Lisp at: 'op-send-special') or: [op = (Lisp at: 'op-int-arith')]]]]]]]]
  ]
  "une ligne par instruction : 0003 SEND 0 1 ; #foo:"
  RtBytecode class >> disasm: m into: b [
    <args: #('Oop' 'Word')>
    | code pc op x y k |
    code := Lisp call: 'meth-code' with: m.
    pc := 0.
    [pc < (Lisp call: 'oop-size' with: code)] whileTrue: [
      op := Lisp call: 'oop-byte-at' with: code with: pc.
      x := Lisp call: 'oop-byte-at' with: code with: pc + 1.
      y := Lisp call: 'oop-byte-at' with: code with: pc + 2.
      self pad: b n: pc width: 4.
      Lisp call: 'sb-putc!' with: b with: 32.
      Lisp call: 'sb-puts!' with: b with: (Lisp call: 'op-name' with: op).
      k := Lisp call: 'op-kind' with: op.
      k = (Lisp at: 'k-byte') ifTrue: [Lisp call: 'sb-putc!' with: b with: 32. Lisp call: 'sb-uint!' with: b with: x].
      k = (Lisp at: 'k-pair') ifTrue: [
        Lisp call: 'sb-putc!' with: b with: 32. Lisp call: 'sb-uint!' with: b with: x.
        Lisp call: 'sb-putc!' with: b with: 32. Lisp call: 'sb-uint!' with: b with: y].
      k = (Lisp at: 'k-addr') ifTrue: [Lisp call: 'sb-putc!' with: b with: 32. Lisp call: 'sb-uint!' with: b with: x + (y << 8)].
      (self hasLiteral: op) ifTrue: [
        Lisp call: 'sb-puts!' with: b with: ' ; '.
        self literal: (Lisp call: 'meth-lit' with: m with: x) into: b].
      Lisp call: 'sb-putc!' with: b with: 10.
      pc := pc + (Lisp call: 'op-length' with: op)].
    ^Lisp call: 'sb-str' with: b
  ]
  RtBytecode class >> testOpcodeNamesAndLengths [
    self str: (Lisp call: 'op-name' with: (Lisp at: 'op-push-block')) is: 'PUSH_BLOCK'.
    self str: (Lisp call: 'op-name' with: (Lisp at: 'op-jump-true')) is: 'JUMP_TRUE'.
    Rt eq: (Memory at: (Lisp at: 'op-names') + 8) to: (Lisp at: 'op-count').
    Rt eq: (Lisp call: 'op-length' with: (Lisp at: 'op-push-self')) to: 1.
    Rt eq: (Lisp call: 'op-length' with: (Lisp at: 'op-send')) to: 3.
    Rt eq: (Lisp call: 'op-length' with: (Lisp at: 'op-jump')) to: 3.
    Rt eq: (Lisp call: 'op-length' with: (Lisp at: 'op-push-lit')) to: 2.
    ^0
  ]
  "^ self foo: 3 (Object>>bar) ; rend le numéro de la racine qui la garde"
  RtBytecode class >> selfFooMethod [
    | a |
    a := Lisp call: 'asm-new' with: 0 with: 0.
    Lisp call: 'asm-op!' with: a with: (Lisp at: 'op-push-self') with: 0 with: 0.
    Lisp call: 'asm-op!' with: a with: (Lisp at: 'op-push-lit') with: (Lisp call: 'asm-lit!' with: a with: (Lisp call: 'st-int' with: 3)) with: 0.
    Lisp call: 'asm-op!' with: a with: (Lisp at: 'op-send') with: (Lisp call: 'asm-lit!' with: a with: (self sym: 'foo:')) with: 1.
    Lisp call: 'asm-op!' with: a with: (Lisp at: 'op-return-top') with: 0 with: 0.
    ^Lisp call: 'root-add!' with: (Lisp call: 'asm-finish!' with: a with: (self sym: 'bar') with: (Lisp at: 'cls-object'))
  ]
  RtBytecode class >> root: r [
    <returns: 'Oop'>
    ^Lisp call: 'root-get' with: r
  ]
  RtBytecode class >> testAssembledMethod [
    | r m foo bar |
    r := self selfFooMethod.
    foo := Lisp call: 'root-add!' with: (self sym: 'foo:').
    bar := Lisp call: 'root-add!' with: (self sym: 'bar').
    m := self root: r.
    Rt eq: (Lisp call: 'oop-size' with: (Lisp call: 'meth-code' with: m)) to: 7.
    Rt eq: (Lisp call: 'oop-byte-at' with: (Lisp call: 'meth-code' with: m) with: 0) to: (Lisp at: 'op-push-self').
    Rt eq: (Lisp call: 'oop-byte-at' with: (Lisp call: 'meth-code' with: m) with: 1) to: (Lisp at: 'op-push-lit').
    Rt eq: (Lisp call: 'oop-size' with: (Lisp call: 'meth-lits' with: m)) to: 2.
    Rt same: (Lisp call: 'meth-lit' with: m with: 1) as: (self root: foo).
    Rt eq: (Lisp call: 'meth-stack' with: m) to: 4.
    Rt eq: (Lisp call: 'meth-nargs' with: m) to: 0.
    Rt same: (Lisp call: 'meth-sel' with: m) as: (self root: bar).
    Rt same: (Lisp call: 'meth-owner' with: m) as: (Lisp at: 'cls-object').
    Rt same: (Lisp call: 'oop-class' with: m) as: (Lisp at: 'cls-method').
    self str: (self disasm: m into: (Lisp call: 'sb-new'))
      is: '0000 PUSH_SELF
0001 PUSH_LIT 0 ; 3
0003 SEND 1 1 ; #foo:
0006 RETURN_TOP
'.
    ^0
  ]
  "les littéraux sont dédoublonnés"
  RtBytecode class >> testLiteralsAreShared [
    | b x y |
    b := Lisp call: 'asm-new' with: 1 with: 1.
    x := Lisp call: 'root-add!' with: (self sym: 'x').
    y := Lisp call: 'root-add!' with: (self sym: 'y').
    Rt eq: (Lisp call: 'asm-lit!' with: b with: (self root: x)) to: 0.
    Rt eq: (Lisp call: 'asm-lit!' with: b with: (self root: y)) to: 1.
    Rt eq: (Lisp call: 'asm-lit!' with: b with: (self root: x)) to: 0.
    ^0
  ]
  "sauts : a ifTrue: [1] ifFalse: [2] (avec arg 0)"
  RtBytecode class >> testJumps [
    | j toElse toEnd jm |
    j := Lisp call: 'asm-new' with: 1 with: 0.
    Lisp call: 'asm-op!' with: j with: (Lisp at: 'op-push-temp') with: 0 with: 0.
    toElse := Lisp call: 'asm-op!' with: j with: (Lisp at: 'op-jump-false') with: 0 with: 0.
    Lisp call: 'asm-op!' with: j with: (Lisp at: 'op-push-lit') with: (Lisp call: 'asm-lit!' with: j with: (Lisp call: 'st-int' with: 1)) with: 0.
    toEnd := Lisp call: 'asm-op!' with: j with: (Lisp at: 'op-jump') with: 0 with: 0.
    Rt eq: (self patch: j at: toElse) to: 10.
    Lisp call: 'asm-op!' with: j with: (Lisp at: 'op-push-lit') with: (Lisp call: 'asm-lit!' with: j with: (Lisp call: 'st-int' with: 2)) with: 0.
    Rt eq: (self patch: j at: toEnd) to: 12.
    Lisp call: 'asm-op!' with: j with: (Lisp at: 'op-return-top') with: 0 with: 0.
    jm := Lisp call: 'asm-finish!' with: j with: (Lisp at: 'st-nil') with: (Lisp at: 'cls-object').
    Rt eq: (Lisp call: 'oop-byte-at' with: (Lisp call: 'meth-code' with: jm) with: toElse) to: 10.
    Rt eq: (Lisp call: 'oop-byte-at' with: (Lisp call: 'meth-code' with: jm) with: toEnd) to: 12.
    Rt eq: (Lisp call: 'oop-byte-at' with: (Lisp call: 'meth-code' with: jm) with: toEnd + 1) to: 0.
    self str: (self disasm: jm into: (Lisp call: 'sb-new'))
      is: '0000 PUSH_TEMP 0
0002 JUMP_FALSE 10
0005 PUSH_LIT 0 ; 1
0007 JUMP 12
0010 PUSH_LIT 1 ; 2
0012 RETURN_TOP
'.
    ^0
  ]
  RtBytecode class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 4. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testOpcodeNamesAndLengths].
      [1] -> [self testAssembledMethod].
      [2] -> [self testLiteralsAreShared].
      [3] -> [self testJumps]} otherwise: [Sys trap: 7].
    ^0
  ]
]
