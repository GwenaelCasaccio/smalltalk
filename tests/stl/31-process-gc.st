Eval [
  | sums done |
  sums := Array new: 3.
  done := Semaphore new.
  #(1 2 3) do: [:k |
    [| acc |
      acc := OrderedCollection new.
      1 to: 300 do: [:i | acc add: (Array new: 20). i \\ 20 = 0 ifTrue: [Smalltalk gc. Processor yield]].
      sums at: k put: acc size.
      done signal] fork].
  3 timesRepeat: [done wait].
  sums printNl
]
