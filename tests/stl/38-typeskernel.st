"Typage, étape 4 : déclarations du noyau (KernelTypes, TypeEnvironment standard) : chaque message
 déclaré existe dans la classe vivante (des deux côtés), chaque nom écrit est connu, les
 déclarations s'appliquent (héritage générique, protocoles), une déclaration de l'utilisateur
 s'ajoute (sous-classe de TypeDeclarations). Un message d'une classe abstraite (Boolean, Integer)
 est compris par chacune de ses sous-classes"
Object subclass: TkPoint [ | x y | x [ ^x ] y [ ^y ] x: ax y: ay [ x := ax. y := ay ] ]
TypeDeclarations subclass: TkDecls [
  declareIn: env [
    env class: 'TkPoint' sigs: #('x -> Integer' 'y -> Integer' 'x: Integer y: Integer -> self')
  ]
]
Eval [
  | env bad n sig ok ctx understood |
  "compris par la classe, ou (classe abstraite) par chacune de ses sous-classes"
  understood := nil.
  understood := [:c :sel | (c canUnderstand: sel) or: [c subclasses notEmpty and: [c subclasses allSatisfy: [:k | understood value: k value: sel]]]].
  TypeEnvironment resetStandard.
  env := TypeEnvironment standard.
  (env == TypeEnvironment standard) printNl.
  "--- cohérence : messages déclarés compris, noms connus"
  bad := OrderedCollection new.
  n := 0.
  #(#Object #UndefinedObject #Boolean #Magnitude #Number #Integer #SmallInteger #Character #String #Symbol #Collection
    #SequenceableCollection #ArrayedCollection #Array #OrderedCollection #Interval #Dictionary #Set #Association #BlockClosure
    #Stream #WriteStream #ReadStream #TextCollector #Exception #Date) do: [:cn | | info cls |
    info := env classInfo: cn.
    cls := Smalltalk at: cn.
    #(false true) do: [:meta |
      (info sigs: meta) keysAndValuesDo: [:sel :s |
        n := n + 1.
        (understood value: (meta ifTrue: [cls class] ifFalse: [cls]) value: sel) ifFalse: [bad add: cn , (meta ifTrue: [' class'] ifFalse: ['']) , '>>' , sel].
        ctx := (TyContext selfType: (TyRef name: cn args: #()) params: info params) withParams: s params.
        (s args , {s result}) do: [:t | (env unknownNamesIn: t in: ctx) isEmpty ifFalse: [bad add: cn , '>>' , sel , ' : ' , (env unknownNamesIn: t in: ctx) printString]]]]].
  bad asArray printNl.
  (n > 250) printNl.
  ((env protocolInfo: 'Comparable') params) printNl.
  "--- quelques signatures"
  ok := [:sel :t | (env sigFor: sel on: t asType in: TyContext new) printString].
  (ok value: #at: value: 'Array<Integer>') printNl.
  (ok value: #at: value: 'String') printNl.
  (ok value: #, value: 'String') printNl.
  (ok value: #first value: 'OrderedCollection<String>') printNl.
  (ok value: #first value: 'Interval') printNl.
  (ok value: #at: value: 'Dictionary<Symbol, Integer>') printNl.
  (ok value: #keys value: 'Dictionary<Symbol, Integer>') printNl.
  (ok value: #do: value: 'Dictionary<Symbol, Integer>') printNl.
  (ok value: #+ value: 'SmallInteger') printNl.
  (ok value: #max: value: 'Date') printNl.
  (ok value: #new value: 'OrderedCollection class') printNl.
  (ok value: #today value: 'Date class') printNl.
  (ok value: #key value: 'Association<String, Integer>') printNl.
  (ok value: #factorial value: 'String') printNl.
  (ok value: #printString value: 'Array<Integer>') printNl.
  (ok value: #x value: 'TkPoint') printNl.
  (ok value: #x:y: value: 'TkPoint') printNl.
  "--- assignable avec le noyau"
  ok := [:a :b | {a. b. env isAssignable: a asType to: b asType}].
  #(#('Array<Integer>' 'Collection<Integer>') #('Array<Integer>' 'SequenceableCollection<Number>') #('Array<String>' 'Collection<Integer>')
    #('Interval' 'SequenceableCollection<Integer>') #('Interval' 'Collection<String>') #('String' 'SequenceableCollection<Character>')
    #('Symbol' 'String') #('String' 'Symbol') #('Integer' 'Comparable<Integer>') #('String' 'Comparable<String>') #('Integer' 'Comparable<String>')
    #('SmallInteger' 'Magnitude') #('Dictionary<Symbol, Integer>' 'Collection<Integer>') #('True' 'Boolean') #('OrderedCollection<Integer>' 'Array<Integer>')
    #('TkPoint' '{ x -> Integer }') #('Date' 'Comparable<Date>'))
    do: [:p | (ok value: p first value: p last) printNl].
  "les déclarations de l'utilisateur sont prises (sous-classes de TypeDeclarations)"
  ((TypeDeclarations all collect: [:d | d class name]) includes: #TkDecls) printNl.
  TypeEnvironment resetStandard.
  (TypeEnvironment standard == env) printNl
]
