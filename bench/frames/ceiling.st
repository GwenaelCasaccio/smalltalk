"Epic #702, step 3 (#696): the ceiling of frames, measured. The work of an activation and its return
 that depends on the activation record, compiled by the same SysCompiler and counted in VM
 instructions (Sys op 74), 1000 times, minus the same loop with only the method sizes read:
 - context: the record work of sendFast:s:ctx:code: and returnFast:ctx: as they are (free-list pop,
   nil fill, caller pc and sp, four fixed fields, argument copy; recycling test, free-list push,
   sender sp, result store, sender pc). The recycling test is written inline, so it is slightly
   cheaper than the real one (ctx-recyclable? materializes a boolean);
 - frame: the Cog-style frame of the design in docs/journal/contextes.md, receiver and arguments left
   in place, then the temps, a header [caller frame][caller pc][method][context][receiver address] and
   the stack; a page-limit test at activation, a married-context test at return;
 - ctx-layout frame: a record with the Context layout bump-allocated on a page (the prototype of #675,
   without its top cell): only the free list and the recycling test go.
 The method cache probe, the ip-* writes, the JIT countdown and the dispatch are the same in all three
 and are left out. Run: st bench/frames/ceiling.st (not a bench/run.sh bench). A line ending with
 misses > 0 means a path was not taken and the numbers are wrong."
Eval [
  | pre ctxSrc frSrc lytSrc run |
  run := [:body :argc | SysCompiler evaluate: '<barrier> | m cc code p s k n nt fr c r sender meta sp v nil0 t0 t1 i page h fp cf miss |
    nil0 := (Lisp at: ''st-nil'') as: ''Word''.
    m := Lisp call: ''xmalloc'' with: 128.
    Memory at: m + 24 put: (' , argc printString , ' << 1) + 1. Memory at: m + 32 put: 3. Memory at: m + 40 put: 9.
    cc := (Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-context'') with: 0 with: 20) as: ''Word''.
    n := (6 + ' , argc printString , ' + 1) + 4.
    c := (Lisp call: ''oop-alloc'' with: (Lisp at: ''cls-context'') with: 0 with: n) as: ''Word''.
    fr := (Lisp at: ''ctx-free'') + (n * 8). Memory at: c + 24 put: (Memory at: fr). Memory at: fr put: c.
    page := Lisp call: ''xmalloc'' with: 4096.
    code := 1000. p := 1010. k := ' , argc printString , '. v := 7. miss := 0.
    i := 0. t0 := Sys op: 74 p1: 0 l1: 0 p2: 0 l2: 0.
    [i < 1000] whileTrue: [' , body , '. i := i + 1].
    t1 := Sys op: 74 p1: 0 l1: 0 p2: 0 l2: 0.
    ^(t1 - t0) + (miss * 1000000000)'].
  pre := 'nt := ((Memory at: m + 24) >> 1) + ((Memory at: m + 32) >> 1). n := (6 + nt) + ((Memory at: m + 40) >> 1)'.
  ctxSrc := pre , '.
    s := cc + (8 * (10 + k)).
    r := 0.
    n < 64 ifTrue: [fr := (Lisp at: ''ctx-free'') + (n * 8). c := Memory at: fr.
      c > 1 ifTrue: [
        Memory at: fr put: (Memory at: c + 24).
        Memory fill: c + 72 words: n - 6 with: (Lisp at: ''st-nil'').
        Memory at: cc + 32 put: (((p + 3) - code) << 1) + 1.
        Memory at: cc + 40 put: (((((s - cc) >> 3) - 4) - k) << 1) + 1.
        Memory at: c + 24 put: cc.
        Memory at: c + 48 put: m.
        Memory at: c + 56 put: (Memory at: s - (8 * (k + 1))).
        Memory at: c + 64 put: (Lisp at: ''st-nil'').
        k ifTrue: [Memory copyTo: c + 72 from: s - (8 * k) count: 8 * k].
        r := c + (8 * (9 + nt))]].
    r ifFalse: [miss := miss + 1].
    sender := Memory at: c + 24.
    (sender ~= nil0 and: [sender >= (Lisp at: ''nur-lo'')]) ifTrue: [
      meta := Memory at: c + 16.
      ((meta bitAnd: 255) = 0 and: [((Memory at: c) = (Lisp at: ''cls-context'')) and: [(c >= (Lisp at: ''nur-lo'')) and: [(c < (Lisp at: ''nur-hi'')) and: [meta < (64 << 8)]]]])
        ifTrue: [fr := (Lisp at: ''ctx-free'') + ((meta >> 8) * 8). Memory at: c + 24 put: (Memory at: fr). Memory at: fr put: c]
        ifFalse: [miss := miss + 1. Memory at: c + 24 put: nil0].
      sp := (Memory at: sender + 40) >> 1.
      Memory at: sender + (8 * (sp + 3)) put: v.
      p := (Memory at: sender + 32) >> 1.
      r := sender + (8 * (sp + 4))] ifFalse: [miss := miss + 1]'.
  frSrc := pre , '.
    s := page + (8 * (10 + k)). cf := page.
    fp := s - (8 * (k + 1)).
    h := fp + (8 * (nt + 1)).
    (h + (8 * (5 + ((Memory at: m + 40) >> 1)))) < (page + 4096) ifTrue: [
      nt - k ifTrue: [Memory fill: fp + (8 * (k + 1)) words: nt - k with: (Lisp at: ''st-nil'')].
      Memory at: h put: cf.
      Memory at: h + 8 put: (p + 3) - code.
      Memory at: h + 16 put: m.
      Memory at: h + 24 put: 0.
      Memory at: h + 32 put: fp.
      r := h + 40] ifFalse: [miss := miss + 1].
    (Memory at: h + 24) ifFalse: [
      fp := Memory at: h + 32.
      cf := Memory at: h.
      Memory at: fp put: v.
      p := Memory at: cf + 8.
      r := fp + 8] ifTrue: [miss := miss + 1]'.
  lytSrc := pre , '.
    s := page + (8 * (10 + k)). cc := page.
    c := cc + 256.
    (c + (8 * (3 + n))) < (page + 4096) ifTrue: [
      Memory fill: c + 72 words: n - 6 with: (Lisp at: ''st-nil'').
      Memory at: cc + 32 put: (((p + 3) - code) << 1) + 1.
      Memory at: cc + 40 put: (((((s - cc) >> 3) - 4) - k) << 1) + 1.
      Memory at: c + 24 put: cc.
      Memory at: c + 48 put: m.
      Memory at: c + 56 put: (Memory at: s - (8 * (k + 1))).
      Memory at: c + 64 put: (Lisp at: ''st-nil'').
      Memory at: c + 8 put: 0.
      k ifTrue: [Memory copyTo: c + 72 from: s - (8 * k) count: 8 * k].
      r := c + (8 * (9 + nt))] ifFalse: [miss := miss + 1].
    (Memory at: c + 8) ifFalse: [
      sender := Memory at: c + 24.
      sp := (Memory at: sender + 40) >> 1.
      Memory at: sender + (8 * (sp + 3)) put: v.
      p := (Memory at: sender + 32) >> 1.
      r := sender + (8 * (sp + 4))] ifTrue: [miss := miss + 1]'.
  #(0 2) do: [:a | | e |
    e := run value: pre value: a.
    Transcript showCr: 'arguments ' , a printString ,
      ': context ' , ((run value: ctxSrc value: a) - e // 1000) printString ,
      ', frame ' , ((run value: frSrc value: a) - e // 1000) printString ,
      ', ctx-layout frame ' , ((run value: lytSrc value: a) - e // 1000) printString ,
      ' VM instructions per activation and return']
]
