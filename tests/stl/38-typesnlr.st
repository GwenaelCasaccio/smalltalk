"Typage et retour non local : un ^ dans un vrai bloc est vérifié contre le résultat de la méthode,
 et l'inférence par les bytecodes compte les RETURN_HOME des blocs (imbriqués compris) dans le
 résultat de la méthode"
Object subclass: TyNlr [
  firstString [ #(1 2) do: [:e | e > 1 ifTrue: [^'grand']]. ^nil ]
  nested [ #(1) do: [:a | #(2) do: [:b | ^#sym]]. ^3 ]
  plain [ #(1) do: [:a | a]. ^nil ]
  deadEnd [ ^[:x | ^x] ]
]
Eval [
  | env show |
  env := TypeEnvironment standard.
  env inferEnabled: true.
  show := [:problems | problems isEmpty ifTrue: ['(aucun)' displayNl] ifFalse: [problems do: [:p | p printString displayNl]]].
  #(#firstString #nested #plain) do: [:s | (s , ' -> ' , (env inferredResultOf: s in: TyNlr) printString) displayNl].
  (TyBytecodeInferrer mayReturnHome: ((TyNlr compiledMethodAt: #deadEnd) literals detect: [:l | l isKindOf: CompiledMethod])) printNl.
  "le ^ du bloc est vérifié contre la signature de la méthode"
  show value: (TypeChecker checkMethod: 'foo [ <returns: ''Integer''> #(1 2) do: [:e | ^''x'']. ^0 ]' in: Object).
  show value: (TypeChecker checkMethod: 'foo [ <returns: ''Integer''> #(1 2) do: [:e | ^e]. ^0 ]' in: Object).
  "un résultat inféré par un bloc sert au vérificateur"
  show value: (TypeChecker checkMethod: 'foo [ ^TyNlr new firstString + 1 ]' in: Object)
]
