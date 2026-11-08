Eval [
  alias printNl.
  alias name: 'twice' is: [:x | x * 2].
  alias name: 'five' is: [2 + 3].
  (twice value: 4) printNl.
  five printNl.
  five size printNl.
  alias printNl.
  alias name: 'five' is: [6].
  five printNl.
  alias printNl.
  alias remove: 'five'.
  alias printNl.
  alias help displayNl.
]
