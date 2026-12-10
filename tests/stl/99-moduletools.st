"Outils et domaines : le Browser montre les classes privées des modules sous unité::Classe, à côté
 de leur homonyme, et la provenance des méthodes (module, extension, sélecteur privé) ; l'inspecteur
 montre le bord d'une référence ; une facette et l'export d'un module se voient comme des
 protocoles structurels"
Eval [
  | d a b env priv pub i e p fac t |
  d := Domain spawn: (DomainSpec module name: 'outils'; yourself).
  a := d link: (Unit named: 'mt' source: 'Object subclass: MtBox [ | v | v [ ^v ] secret [ ^v ] ]
Integer extend [ mtHalf [ ^self // 2 ] ]
"requires: Integer Object"
"private: MtBox secret"').
  b := d link: (Unit named: 'mt2' source: 'Object subclass: MtBox [ | w | w [ ^w ] w: x [ w := x ] ]
Integer extend [ printString [ ^''n'' , self printOn: '''' ] ]
"requires: Integer Object"
"overrides: printString"').
  priv := a classNamed: #MtBox.
  pub := Smalltalk at: #MtBox.
  '--- Browser : classes' displayNl.
  env := LiveEnvironment default.
  ((env classes collect: [:m | m name]) select: [:n | n includesSubstring: 'MtBox']) asArray sort printNl.
  {(env classNamed: 'mt::MtBox') reflectee == priv. (env classNamed: 'MtBox') reflectee == pub. (env classNamed: 'mt::MtBox') classSide name} printNl.
  ((env uncategorizedClasses collect: [:m | m name]) includes: 'mt::MtBox') printNl.
  pub basicCategory: 'Essais-Outils'.
  {pub category. priv category. priv categoryClassName} printNl.
  '--- provenance' displayNl.
  {(env classNamed: 'mt::MtBox') moduleProvenanceOf: (a symbolFor: 'secret').
   (env classNamed: 'mt::MtBox') moduleProvenanceOf: #v.
   (env classNamed: 'MtBox') moduleProvenanceOf: #w.
   (env classNamed: 'Integer') moduleProvenanceOf: #mtHalf.
   (env classNamed: 'Integer') moduleProvenanceOf: #printString.
   (env classNamed: 'Integer') moduleProvenanceOf: #+.
   (env classNamed: 'Object') moduleProvenanceOf: #printString} printNl.
  {a exports. b exports} printNl.
  '--- inspecteur : bords' displayNl.
  i := Inspector new.
  e := Edge facet: (pub new w: 3; yourself) allowing: #(#w).
  ((i fieldsOf: e proxy) collect: [:x | x key -> x value]) asArray printNl.
  e revoke.
  ((i fieldsOf: e proxy) detect: [:x | x key = 'bord']) value printNl.
  ((i fieldsOf: (Membrane on: Object new) proxy) detect: [:x | x key = 'bord']) value printNl.
  ((i fieldsOf: (Promise fulfilled: 3)) detect: [:x | x key = 'bord']) value printNl.
  ((i fieldsOf: 3) anySatisfy: [:x | x key = 'bord']) printNl.
  {Edge describe: 3. Edge describe: (Promise fulfilled: 3)} printNl.
  '--- types : protocoles' displayNl.
  fac := Edge facet: (OrderedCollection new) allowing: #(#size #add:).
  fac protocol printNl.
  (Edge on: 3) protocol printNl.
  p := (Edge facet: (pub new w: 3; yourself) allowing: #(#w)) protocol.
  p printNl.
  t := TypeEnvironment live.
  {t isAssignable: (TypeParser parse: 'MtBox') to: p. t isAssignable: (TypeParser parse: 'Integer') to: p} printNl.
  (a protocolOf: #MtBox) printNl.
  (b protocolOf: #MtBox) printNl.
  (a protocolOf: #Absent) printNl.
  d stop.
  {(env classes collect: [:m | m name]) includes: 'mt::MtBox'. env classNamed: 'mt::MtBox'. 3 printString} printNl
]
