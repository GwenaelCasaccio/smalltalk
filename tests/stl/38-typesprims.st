"Typage : toute méthode à primitive du système a une signature sur sa propre classe (PrimitiveTypes,
 KernelTypes ou ses pragmas), chaque nom écrit est connu ; l'inférence des méthodes qui les
 enveloppent en profite (avant : any)."
Eval [
  | env missing unknown n ok |
  TypeEnvironment resetStandard.
  env := TypeEnvironment standard.
  missing := OrderedCollection new.
  unknown := OrderedCollection new.
  n := 0.
  Smalltalk allClasses do: [:c |
    {c. c class} do: [:b | | info |
      info := env classInfo: c name asString.
      b selectors do: [:sel | | m s ctx |
        m := b compiledMethodAt: sel.
        m primitive > 0 ifTrue: [
          n := n + 1.
          s := info isNil ifTrue: [nil] ifFalse: [info declaredSigFor: sel meta: b isMeta].
          s isNil
            ifTrue: [missing add: b name , '>>' , sel]
            ifFalse: [
              ctx := (TyContext selfType: (TyRef name: c name asString args: #()) params: info params) withParams: s params.
              (s args , {s result}) do: [:t | (env unknownNamesIn: t in: ctx) isEmpty ifFalse: [
                unknown add: b name , '>>' , sel , ' : ' , (env unknownNamesIn: t in: ctx) printString]]]]]]].
  (n > 250) printNl.
  missing asArray printNl.
  unknown asArray printNl.
  "--- des signatures"
  ok := [:sel :t | (env sigFor: sel on: t asType in: TyContext new) result printString].
  {ok value: #+ value: 'SmallInteger'. ok value: #= value: 'Character'. ok value: #primCodePoints value: 'String'.
   ok value: #primSpawn: value: 'VmWorld class'. ok value: #activeProcess value: 'ProcessScheduler'.
   ok value: #ownMethodAt: value: 'Behavior'. ok value: #encode: value: 'Wire class'} printNl.
  "--- l'inférence des enveloppes : ^self primXxx"
  {env inferredResultOf: #primWalk:limit: in: HeapWalker. env inferredResultOf: #allClasses in: Smalltalk class.
   env inferredResultOf: #codePoints in: String. env inferredResultOf: #intern: in: VatSymbols. env inferredResultOf: #+ in: SmallInteger} printNl.
  (env inferredResultOf: #render in: Screen) printNl.
  (env inferredResultOf: #clear in: Screen) printNl.
  TypeEnvironment resetStandard
]
