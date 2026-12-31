"VmChannel id: from several processes at once (flaky 99-vmworld-nested: evaluateLater: forks one
 process per evaluation, each looks up its channel). With short time slices (a few thousand
 instructions; below a thousand the switches take the whole slice) a process is preempted inside
 the table of channels (Dictionary at:put:, grow): without a lock the others got nil
 (doesNotUnderstand: receiveTimeoutMs:), an index out of range, or a second channel for a link"
Eval [
  | bad seen done slices old |
  bad := OrderedCollection new.
  old := Processor timeSlice.
  slices := #(5003 3001 1999).
  slices doWithIndex: [:slice :k |
    seen := Array new: 8.
    done := Semaphore new.
    Processor timeSlice: slice.
    (1 to: 8) do: [:p |
      [| mine |
        mine := OrderedCollection new.
        [1 to: 40 do: [:j | | id c |
          id := 1000000 + (k * 100000) + (p * 1000) + j.
          c := VmChannel id: id.
          c isNil ifTrue: [bad add: {slice. id. #nil}] ifFalse: [mine add: id -> c]]]
          on: Error do: [:e | bad add: {slice. p. e messageText}].
        seen at: p put: mine.
        done signal] fork].
    1 to: 8 do: [:p | done wait].
    Processor timeSlice: old.
    "every link has one channel: the one its creator got"
    seen do: [:mine | mine do: [:a |
      (VmChannel id: a key) == a value ifFalse: [bad add: {slice. a key. #lost}].
      (VmChannel id: a key) id = a key ifFalse: [bad add: {slice. a key. #wrongId}].
      VmChannel forget: a key]]].
  bad asArray printNl.
  "forgotten: nothing left of these links"
  ((VmChannel all collect: [:c | c id]) select: [:i | i >= 1000000]) asArray printNl
]
