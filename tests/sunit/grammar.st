"Grammaires PEG à la OMeta (83-grammar.st, 83-grammarmeta.st) : notation, règles prédéfinies, récursion
 gauche, entrées structurées, héritage, erreurs, recompilation, point fixe de MetaGrammar."

Grammar subclass: GrCalc [
  GrCalc class >> grammar [ ^'
expr   = expr:a sp "+" term:b -> [a + b]
       | expr:a sp "-" term:b -> [a - b]
       | term
term   = term:a sp "*" fact:b -> [a * b]
       | fact
fact   = sp <[0-9]+>:s -> [s asNumber]
       | sp "(" expr:e sp ")" -> [e]
sp     = [ \t\n]*
' ]
]

"règles diverses, appelées par leur nom (parse:rule:)"
Grammar subclass: GrMisc [
  GrMisc class >> grammar [ ^'
word     = <letter+>
words    = (spaces word)*:ws spaces -> [ws asArray]
digits   = digit+:ds -> [ds size]
maybe    = "a" "b"?:b -> [b]
notx     = (~"x" .)*:cs -> [String fromCharacters: cs]
peekab   = &"ab" <"abc">
anyOf    = [^a-c\]]+:cs -> [cs size]
pair     = :a :b -> [Array with: a with: b]
stmts    = digit:d -> [| x | x := d value - 48. x * 2]
even     = <digit+>:s ?[s asNumber even] -> [s asNumber]
computed = ![3 + 4]:v "z" -> [v]
tok      = token("if") token("(") -> [#if]
twice(x) = seq(x) seq(x) -> [x]
ab2      = twice("ab") | twice($c)
syms     = #begin (#add :n -> [n])*:ns #end -> [ns inject: 0 into: [:a :b | a + b]]
nested   = {#plus :a :b} -> [a + b]
tree     = {#plus tree:a tree:b} -> [a + b]
         | {#times tree:a tree:b} -> [a * b]
         | :n ?[n isInteger] -> [n]
strs     = {"ab" "c"}:x -> [x]
nums     = 1 2 -3 -> [#ok]
unicode  = <"é" [à-ü]+>
escapes  = "\n" "\t" "\"" "\\" -> [#esc]
loopy    = ("a"?)* "b" -> [#done]
calcs    = foreign(GrCalc, #expr):a spaces "," foreign(GrCalc, #expr):b -> [{a. b}]
' ]
]

"héritage : règle redéfinie, appel de la règle de la superclasse (^nom)"
GrCalc subclass: GrCalcPow [
  GrCalcPow class >> grammar [ ^'
fact   = fact1:a sp "^" fact:b -> [a raisedTo: b]
       | fact1
fact1  = sp "-" fact1:a -> [a negated]
       | ^fact
' ]
]

"variantes sans valeur (v_nom) : sp n'est appelée que pour être sautée ; la sous-grammaire la redéfinit,
 les règles héritées doivent appeler la nouvelle"
Grammar subclass: GrWords [
  GrWords class >> grammar [ ^'
list = word+:ws sp -> [ws asArray]
word = sp <letter+>
sp   = " "*
' ]
]
GrWords subclass: GrWordsComma [
  GrWordsComma class >> grammar [ ^'
sp = (" " | ",")*
' ]
]
"récursion gauche dans la superclasse et dans la sous-classe (cases du mémo distinctes)"
GrCalc subclass: GrCalcList [
  GrCalcList class >> grammar [ ^'
list = list:l sp ";" expr:e -> [l , {e}]
     | expr:e -> [{e}]
' ]
]

"grammaire modifiée par le test de recompilation"
Grammar subclass: GrMutable [
  GrMutable class >> grammar [ ^'a = "x" -> [1]
b = "y" -> [2]' ]
]

"cible des textes invalides de testDefinitionErrors (sans grammaire propre)"
"littéraux de caractères de contrôle"
Grammar subclass: GrLines [
  GrLines class >> grammar [ ^'
nl = "\r\n" | "\n" | "\r"
lines = <[a-z]*>:a nl <[a-z]*>:b nl -> [{a. b}]
' ]
]

Grammar subclass: GrScratch [
]

"compilées au chargement : un test ne paie pas la compilation (lente sous les variantes)"
Eval [ {GrCalc. GrMisc. GrCalcPow. GrWords. GrWordsComma. GrCalcList. GrMutable. GrLines} do: [:g | g ensureCompiled] ]

TestCase subclass: GrammarTest [
  parse: s rule: r [ ^GrMisc parse: s rule: r ]
  defineError: aString [
    "texte de grammaire invalide : message de l'erreur, nil si elle compile"
    ^[GrammarCompiler compile: (Grammar parseGrammarText: aString) into: GrScratch. nil]
      on: GrammarDefinitionError do: [:e | e return: e messageText]
  ]

  testCalcPrecedenceAndLeftAssociativity [
    (self expect: (GrCalc parse: '1+2*3')) to equal: 7.
    (self expect: (GrCalc parse: '10 - 3 - 2')) to equal: 5.
    (self expect: (GrCalc parse: '(1 + 2) * (3 + 4)')) to equal: 21.
    (self expect: (GrCalc parse: '2*3*4')) to equal: 24
  ]
  testBigNumbers [
    (self expect: (GrCalc parse: SmallInteger maxVal printString , ' + 1')) to equal: SmallInteger maxVal + 1
  ]
  testFailurePositionAndExpected [
    | e |
    e := [GrCalc parse: '1 +
  * 2'. nil] on: GrammarError do: [:x | x return: x].
    (self expect: e) not to beNil.
    (self expect: e line) to equal: 2.
    (self expect: e column) to equal: 3.
    (self expect: e found) to equal: $*.
    (self expect: (e expected includes: '"("')) to beTrue.
    (self expect: e messageText) to equal: 'line 2, column 3: expected [ \t\n] or [0-9] or "(", found "*"'
  ]
  testTrailingInputIsAnError [
    | e |
    e := [GrCalc parse: '1 2'. nil] on: GrammarError do: [:x | x return: x].
    (self expect: e column) to equal: 3.
    (self expect: e found) to equal: $2
  ]
  testEmptyInput [
    | e |
    e := [GrCalc parse: ''. nil] on: GrammarError do: [:x | x return: x].
    (self expect: e found) to beNil.
    (self expect: e messageText) to match: (Is containingText: 'found end of input')
  ]
  testIfFailAndMatches [
    (self expect: (GrCalc parse: '1+' ifFail: [#bad])) to equal: #bad.
    (self expect: (GrCalc parse: '1+' ifFail: [:e | e class])) to equal: GrammarError.
    (self expect: (GrCalc matches: '3*3')) to beTrue.
    (self expect: (GrCalc matches: '3*')) to beFalse
  ]
  testRepetitionAndCapture [
    (self expect: (self parse: '  foo bar  baz ' rule: #words)) to equal: #('foo' 'bar' 'baz').
    (self expect: (self parse: '' rule: #words)) to equal: #().
    (self expect: (self parse: '12345' rule: #digits)) to equal: 5.
    (self expect: (GrMisc matches: '' rule: #digits)) to beFalse
  ]
  testOptional [
    (self expect: (self parse: 'a' rule: #maybe)) to beNil.
    (self expect: (self parse: 'ab' rule: #maybe)) to equal: 'b'
  ]
  testPredicates [
    (self expect: (self parse: 'abc' rule: #notx)) to equal: 'abc'.
    (self expect: (GrMisc matches: 'abx' rule: #notx)) to beFalse.
    (self expect: (self parse: 'abc' rule: #peekab)) to equal: 'abc'.
    (self expect: (GrMisc matches: 'acc' rule: #peekab)) to beFalse
  ]
  testCharacterClasses [
    (self expect: (self parse: 'xyzd' rule: #anyOf)) to equal: 4.
    (self expect: (GrMisc matches: 'x]' rule: #anyOf)) to beFalse.
    (self expect: (GrMisc matches: 'xb' rule: #anyOf)) to beFalse
  ]
  testAnythingBindings [
    (self expect: (self parse: 'xy' rule: #pair)) to equal: #($x $y)
  ]
  testStatementsInActions [
    (self expect: (self parse: '7' rule: #stmts)) to equal: 14
  ]
  testSemanticPredicateAndComputedValue [
    (self expect: (self parse: '42' rule: #even)) to equal: 42.
    (self expect: (GrMisc matches: '43' rule: #even)) to beFalse.
    (self expect: (self parse: 'z' rule: #computed)) to equal: 7
  ]
  testTokensAndParameters [
    (self expect: (self parse: '  if   (' rule: #tok)) to equal: #if.
    (self expect: (self parse: 'abab' rule: #ab2)) to equal: 'ab'.
    (self expect: (self parse: 'cc' rule: #ab2)) to equal: $c.
    (self expect: (GrMisc matches: 'abc' rule: #ab2)) to beFalse
  ]
  testStructuredInput [
    (self expect: (self parse: #(#begin #add 3 #add 4 #end) rule: #syms)) to equal: 7.
    (self expect: (self parse: (OrderedCollection new add: #begin; add: #end; yourself) rule: #syms)) to equal: 0.
    (self expect: (self parse: #((#plus 1 2)) rule: #nested)) to equal: 3.
    (self expect: (GrMisc matches: #((#plus 1 2 3)) rule: #nested)) to beFalse.
    (self expect: (GrMisc matches: #(5) rule: #nested)) to beFalse.
    (self expect: (self parse: #((#plus (#times 2 3) 4)) rule: #tree)) to equal: 10.
    (self expect: (self parse: #('abc') rule: #strs)) to equal: 'c'.
    (self expect: (self parse: #(1 2 -3) rule: #nums)) to equal: #ok
  ]
  testStructuredFailureReportsElement [
    | e |
    e := [GrMisc parse: #(#begin #add) rule: #syms. nil] on: GrammarError do: [:x | x return: x].
    (self expect: e line) to beNil.
    (self expect: e position) to equal: 3.
    (self expect: e messageText) to match: (Is containingText: 'element 3')
  ]
  testUnicode [
    (self expect: (self parse: 'éàü' rule: #unicode)) to equal: 'éàü'.
    (self expect: (GrMisc matches: 'éaü' rule: #unicode)) to beFalse
  ]
  testEscapes [
    (self expect: (self parse: (String with: (Character value: 10) with: (Character value: 9)) , '"\' rule: #escapes)) to equal: #esc
  ]
  testNullableRepetitionTerminates [
    (self expect: (self parse: 'aaab' rule: #loopy)) to equal: #done
  ]
  testInheritanceAndSuper [
    (self expect: (GrCalcPow parse: '2^3^2')) to equal: 512.
    (self expect: (GrCalcPow parse: '-2 * 3 + 1')) to equal: -5.
    (self expect: (GrCalcPow parse: '1+2*3')) to equal: 7
  ]
  testForeignRules [
    | e |
    (self expect: (self parse: '1+2 , 3*4' rule: #calcs)) to equal: #(3 12).
    e := [self parse: '1+2 , 3*' rule: #calcs. nil] on: GrammarError do: [:x | x return: x].
    (self expect: e position) to equal: 9.
    (self expect: e expected) to include: '[0-9]'.
    (self expect: (self defineError: 'a = foreign(NoSuchGrammarZz, #x)')) to match: (Is containingText: 'unknown variable')
  ]
  "petits parseurs remplacés par une grammaire"
  "TypeGrammar est totale : un texte est lu, ou refusé par une TypeSyntaxError (jamais une GrammarError)"
  testTypeGrammarIsTotal [
    | other |
    other := 0.
    #('' '<' '<T' '<T>' 'Array<' '{' '{ a' '[:' '[:A' 'a:' '->' '+' 'T:' '(' 'Foo class' 'foo:bar:' '< T -> Boolean' '<T: (> foo') do: [:s |
      {[TypeParser parse: s]. [TypeParser parseSignature: s]. [TypeParser parseParams: s]} do: [:b |
        [b value] on: Error do: [:e | (e isKindOf: TypeSyntaxError) ifFalse: [other := other + 1]]]].
    (self expect: other) to equal: 0.
    (self expect: (TypeParser parseSignature: '< T -> Boolean') selector) to equal: #<.
    (self expect: (TypeParser parseSignature: '<T: Magnitude> max: T -> T') params size) to equal: 1.
    (self expect: ([TypeParser parse: 'Array<Integer,>'] on: TypeSyntaxError do: [:e | e position])) to equal: 15
  ]
  testTagExpressions [
    | m |
    m := [:expr :tags | (TagExpression parse: expr) matches: tags].
    (self expect: (m value: '@a or @b and @c' value: #('@a'))) to beTrue.
    (self expect: (m value: '(@a or @b) and @c' value: #('@a'))) to beFalse.
    (self expect: (m value: 'not(@a)and(@b)' value: #('@b'))) to beTrue.
    (self expect: (m value: ' not not @a ' value: #('@a'))) to beTrue.
    (self expect: (TagExpression parse: '@a and not @b') tree) to equal: #(#and '@a' #(#not '@b')).
    #('' '@a and' '@a andx @b' 'a' '(@a' '@a)' '@a(@b)' 'or @a') do: [:bad |
      (self expect: [TagExpression parse: bad]) to raise: Error]
  ]
  "les grandes règles sont découpées : aucune méthode générée ne dépasse 1 500 octets de bytecode
   (au-delà de 400 octets, une méthode sans boucle reste à l'interpréteur : JIT des méthodes, #427)"
  testGeneratedMethodsAreSplit [
    | max |
    max := 1500.
    {MetaGrammar. RegexGrammar. TagExpressionGrammar. GrMisc} do: [:g |
      g generatedRuleSelectors do: [:pair | | m |
        m := ((pair at: 1) == #class ifTrue: [g class] ifFalse: [g]) compiledMethodAt: (pair at: 2).
        (self expect: (m instVarAt: 5) size) to beAtMost: max]].
    (self expect: (MetaGrammar includesSelector: #r_primary_MetaGrammar_1)) to beTrue
  ]
  "un littéral court de plusieurs caractères de contrôle (comparés par leur code) : le code en ligne
   se compilait en and:and: (défaut trouvé par la grammaire CSV de tests/sunit/grammarlangs.st)"
  testControlCharacterLiterals [
    | g cr lf |
    cr := String with: (Character value: 13). lf := String with: (Character value: 10).
    g := GrLines.
    (self expect: (g parse: cr , lf rule: #nl)) to equal: cr , lf.
    (self expect: (g parse: cr rule: #nl)) to equal: cr.
    (self expect: (g parse: 'ab' , cr , lf , 'c' , lf rule: #lines)) to equal: #('ab' 'c').
    (self expect: (g matches: lf , cr rule: #nl)) to equal: false
  ]
  testVoidVariants [
    (self expect: (GrWords includesSelector: #v_sp)) to beTrue.
    (self expect: (GrWords includesSelector: #v_word)) to beTrue.
    (self expect: (GrWords parse: ' ab  cd ')) to equal: #('ab' 'cd').
    "appelée directement, la règle rend toujours sa valeur"
    (self expect: (GrWords parse: '   ' rule: #sp) size) to equal: 3.
    (self expect: (GrWords parse: 'ab' rule: #word)) to equal: 'ab'.
    (self expect: (GrWords generatedSources anySatisfy: [:src | (src startsWith: 'v_sp') and: [src includesSubstring: 'OrderedCollection']])) to beFalse
  ]
  testRedefinedRuleKeepsItsVoidVariant [
    (self expect: (GrWordsComma parse: 'ab,cd, ef')) to equal: #('ab' 'cd' 'ef').
    (self expect: (GrWordsComma includesSelector: #v_sp)) to beTrue.
    (self expect: (GrWords matches: 'ab,cd')) to beFalse
  ]
  testSuperclassRecompilationInvalidatesSubgrammars [
    GrWordsComma ensureCompiled.
    GrWords compileGrammar.
    (self expect: GrWordsComma compiledState first) to beNil.
    (self expect: (GrWordsComma parse: 'a,b')) to equal: #('a' 'b').
    (self expect: GrWordsComma compiledState first) to beIdenticalTo: GrWordsComma grammar
  ]
  testLeftRecursionInSuperclassAndSubclass [
    (self expect: (GrCalcList parse: '1+2; 3*4; 5' rule: #list)) to equal: #(3 12 5).
    (self expect: GrCalcList lrSlotCount) to equal: 3.
    (self expect: GrCalc lrSlotCount) to equal: 2
  ]
  testLeftRecursionOnALongInput [
    | s |
    "au-delà de 2048 éléments, le mémo est un dictionnaire"
    s := WriteStream on: String new.
    s nextPutAll: '1'.
    1500 timesRepeat: [s nextPutAll: '+1'].
    (self expect: (GrCalc parse: s contents)) to equal: 1501
  ]
  testRecompilationWhenTheTextChanges [
    | old |
    old := (GrMutable class compiledMethodAt: #grammar) source.
    [(self expect: (GrMutable parse: 'x')) to equal: 1.
     (self expect: (GrMutable includesSelector: #r_b)) to beTrue.
     GrMutable class compile: 'grammar [ ^''a = "z" -> [3]'' ]'.
     (self expect: (GrMutable parse: 'z')) to equal: 3.
     (self expect: (GrMutable matches: 'x')) to beFalse.
     (self expect: (GrMutable includesSelector: #r_b)) to beFalse]
      ensure: [GrMutable class compile: old. GrMutable ensureCompiled]
  ]
  "une méthode générée déjà en place avec la même source n'est pas recompilée (#406 : celles que l'objet
   du noyau donne au démarrage) ; une règle changée l'est"
  testUnchangedGeneratedMethodsAreKept [
    | old a b |
    old := (GrMutable class compiledMethodAt: #grammar) source.
    GrMutable ensureCompiled.
    a := GrMutable compiledMethodAt: #r_a.
    b := GrMutable compiledMethodAt: #r_b.
    GrMutable compileGrammar.
    (self expect: (GrMutable compiledMethodAt: #r_a)) to beIdenticalTo: a.
    [GrMutable class compile: 'grammar [ ^''a = "x" -> [1]
b = "w" -> [2]'' ]'.
     (self expect: (GrMutable parse: 'w' rule: #b)) to equal: 2.
     (self expect: (GrMutable compiledMethodAt: #r_a)) to beIdenticalTo: a.
     (self expect: (GrMutable compiledMethodAt: #r_b) == b) to beFalse]
      ensure: [GrMutable class compile: old. GrMutable ensureCompiled]
  ]
  testDefinitionErrors [
    (self expect: (self defineError: 'a = b')) to match: (Is containingText: 'unknown rule b').
    (self expect: (self defineError: 'a = "x"
a = "y"')) to match: (Is containingText: 'defined twice').
    (self expect: (self defineError: 'a = b "x"
b = a "y" | "z"')) to match: (Is containingText: 'indirect left recursion').
    (self expect: (self defineError: 'a = "x":pos')) to match: (Is containingText: 'cannot be a variable name').
    (self expect: (self defineError: 'a = "x":pegR')) to match: (Is containingText: 'cannot be a variable name').
    (self expect: (self defineError: 'a(x) = "y":x')) to match: (Is containingText: 'cannot be bound').
    (self expect: (self defineError: 'a = seq(y)')) to match: (Is containingText: 'unknown variable y').
    (self expect: (self defineError: 'a = ^zork')) to match: (Is containingText: 'no inherited rule').
    (self expect: (self defineError: 'a(x) = a(x) "y" | "z"')) to match: (Is containingText: 'cannot have parameters').
    (self expect: (self defineError: 'a = "x" -> [1 +]')) to match: (Is containingText: 'does not compile').
    (self expect: (self defineError: 'a = "x')) to match: (Is containingText: 'grammar syntax error').
    (self expect: (self defineError: 'a = [abc')) to match: (Is containingText: 'grammar syntax error').
    (self expect: (self defineError: 'a = "x" -> [ ''oops ]')) to match: (Is containingText: 'grammar syntax error').
    (self expect: (self defineError: 'a = "x" -> [3]')) to beNil
  ]
  testGrammarDefinitionErrorFromCompile [
    self should: [GrammarBootParser parse: 'a = (b'] raise: GrammarDefinitionError
  ]
  "MetaGrammar se relit elle-même en le même arbre que l'amorce, et génère les mêmes méthodes"
  testMetaGrammarFixpoint [
    <timeout: 30000>
    | boot meta |
    boot := GrammarBootParser parse: MetaGrammar grammar.
    meta := MetaGrammar parse: MetaGrammar grammar.
    (self expect: meta printString) to equal: boot printString.
    (self expect: (GrammarCompiler new setTarget: MetaGrammar def: meta; sources))
      to equal: (GrammarCompiler new setTarget: MetaGrammar def: boot; sources)
  ]
  "les deux lecteurs de la notation s'accordent sur toutes les grammaires de ce fichier et du noyau"
  testBootAndMetaAgree [
    <timeout: 30000>
    (Grammar allSubclasses select: [:c | c definesGrammar]) do: [:c |
      (self expect: (MetaGrammar parse: c grammar) printString) to equal: (GrammarBootParser parse: c grammar) printString]
  ]
  "l'écriture canonique se relit en le même arbre"
  testPrintStringRoundTrip [
    <timeout: 30000>
    (Grammar allSubclasses select: [:c | c definesGrammar]) do: [:c | | t |
      t := (MetaGrammar parse: c grammar) printString.
      (self expect: (MetaGrammar parse: t) printString) to equal: t]
  ]
  "le code généré se compile, et donne la méthode installée par la grammaire quand elle l'est déjà
   (installation au premier usage ; la comparaison avec le
   compilateur du runtime, retiré à l'étape 7f de #299, était identique)"
  testGeneratedCodeCompiles [
    <timeout: 60000>
    {MetaGrammar. GrMisc. GrCalc} do: [:g |
      g generatedSources do: [:src | | m1 m2 |
        (src startsWith: 'defaultRule') ifFalse: [
          m1 := StCompiler compile: src in: g install: false.
          (self expect: m1 isCompileError) to beFalse.
          m2 := g compiledMethodAt: m1 selector ifAbsent: [nil].
          (self expect: (m2 isNil or: [self sameMethod: m1 as: m2])) to beTrue]]]
  ]
  "mêmes champs ; les blocs (CompiledMethod parmi les littéraux) comparés de même"
  sameMethod: m1 as: m2 [
    | l1 l2 |
    (#(1 2 3 5 6 8 10 11) allSatisfy: [:i | (m1 instVarAt: i) = (m2 instVarAt: i)]) ifFalse: [^false].
    l1 := m1 instVarAt: 4. l2 := m2 instVarAt: 4.
    l1 size = l2 size ifFalse: [^false].
    1 to: l1 size do: [:i | | a b |
      a := l1 at: i. b := l2 at: i.
      ((a isKindOf: CompiledMethod) and: [b isKindOf: CompiledMethod])
        ifTrue: [(self sameMethod: a as: b) ifFalse: [^false]]
        ifFalse: [a = b ifFalse: [^false]]].
    ^true
  ]
  testGeneratedSourcesAreReadable [
    | srcs |
    srcs := GrCalc generatedSources.
    (self expect: (srcs anySatisfy: [:s | s startsWith: 'lr_expr'])) to beTrue.
    (self expect: (srcs anySatisfy: [:s | s startsWith: 'r_fact'])) to beTrue.
    (self expect: (srcs anySatisfy: [:s | s startsWith: 'defaultRule'])) to beTrue
  ]
]
