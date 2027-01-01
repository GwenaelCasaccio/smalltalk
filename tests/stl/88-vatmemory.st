"A light vat that allocates without bound must not stop the VM (trap 2, full heap): once a full
 collection leaves less than the room kept for the host (gc-vat-floor), the runtime raises interrupt
 6 in the allocating process of the vat; its turn fails with a VatQuotaError and the vat is stopped,
 its memory is freed, and the host and the other vats keep working. A big object that would eat
 into that room is refused to the vat (an ordinary error, the vat goes on), and the vat never takes
 the host's low-space spare."
Eval [
  | r v w spare live st n l settle |
  r := [:pr | [pr waitMs: 600000] on: Error do: [:e | e class name , ' : ' , e messageText]].
  "the vat stops after its failed turn, which the host may see first (its promise is broken): wait
   for it (at most 10 s), then measure the heap"
  settle := [:vat | | k | k := 0. [vat isDead or: [k >= 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]].
  live := [(Delay forMilliseconds: 10) wait. Smalltalk gc. Smalltalk gc. (Smalltalk gcStats at: #heapOccupancy) < 50].
  spare := Smalltalk gcStats at: #lowSpaceSpareBytes.
  w := Vat light: 'other'.
  (r value: (w evaluate: '6 * 7')) printNl.
  '--- many small live objects' displayNl.
  v := Vat light: 'small'.
  (r value: (v evaluate: '| c | c := OrderedCollection new. [c add: (Array new: 100)] repeat')) displayNl.
  settle value: v.
  l := live value.
  {v isDead. (v stopReason ifNil: ['']) startsWith: 'heap exhausted'. l} printNl.
  (r value: (w evaluate: '6 * 7')) printNl.
  ((1 to: 10) inject: 0 into: [:a :b | a + b]) printNl.
  '--- endless recursion' displayNl.
  v := Vat light: 'recursion'.
  (r value: (v evaluate: '| b | b := nil. b := [:n | 1 + (b value: n + 1)]. b value: 0')) displayNl.
  settle value: v.
  l := live value.
  {v isDead. l} printNl.
  (r value: (w evaluate: '6 * 7')) printNl.
  '--- one huge object' displayNl.
  v := Vat light: 'huge'.
  "almost the whole maximum of the heap (7,900,000 slots under a 64 MB maximum)"
  n := ((Smalltalk gcStats at: #heapMaxBytes) - 800000) // 8.
  (r value: (v evaluate: '(Array new: ' , n printString , ') size')) displayNl.
  "an object that fits only by taking the host's spare: refused to the vat, the spare is kept"
  st := Smalltalk gcStats.
  n := ((st at: #heapMaxBytes) - (st at: #heapBytes) + (st at: #freeBytes) - (spare // 2)) // 8.
  (r value: (v evaluate: '(Array new: ' , n printString , ') size')) displayNl.
  {v isDead. (Smalltalk gcStats at: #lowSpaceSpareBytes) = spare} printNl.
  (r value: (v evaluate: '(Array new: 1000) size')) printNl.
  (r value: (w evaluate: '6 * 7')) printNl.
  '--- the host' displayNl.
  (Array new: 1000000) size printNl.
  ((1 to: 10) inject: 0 into: [:a :b | a + b]) printNl
]
