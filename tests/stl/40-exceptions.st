Error subclass: MyError [
  | code |
  code [ ^code ]
  code: n [ code := n ]
  messageText [ ^'my error ' , code printString ]
]

Object subclass: Thrower [
  boom [ ^MyError new code: 7; signal ]
  deep: n [ n = 0 ifTrue: [^self boom]. ^self deep: n - 1 ]
]

Eval [
  | log r count |
  (['a' printNl. Error signal: 'x'. 'not reached' printNl. 1] on: Error do: [:e | e messageText]) printNl.
  ([Error signal: 'x'. 1] on: Error do: [:e | e return: 5]) printNl.
  ([Error signal: 'x'. 1] on: Error do: [:e | 6]) printNl.
  ([10] on: Error do: [:e | 0]) printNl.
  ([Error signal. 1] on: Error do: [:e | e return]) printNl.

  ([(Warning signal: 'w') printNl. 2] on: Warning do: [:e | e resume: 9]) printNl.

  "classes, sous-classes et ExceptionSet"
  ([Thrower new deep: 5] on: MyError do: [:e | e code]) printNl.
  ([Thrower new deep: 5] on: MyError do: [:e | e messageText]) printNl.
  ([1 // 0] on: ZeroDivide do: [:e | e messageText]) printNl.
  ([1 // 0] on: ArithmeticError do: [:e | #arith]) printNl.
  ([nil foo] on: MessageNotUnderstood do: [:e | e message selector]) printNl.
  ([nil foo. 3] on: MessageNotUnderstood do: [:e | e resume: 1]) printNl.
  ([(Array new: 2) at: 5] on: IndexOutOfRange do: [:e | e messageText]) printNl.
  ([self error: 'plain'] on: Error do: [:e | e class]) printNl.
  ([1 // 0] on: ZeroDivide, MessageNotUnderstood do: [:e | #set]) printNl
]
