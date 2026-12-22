"Règles des grammaires du noyau compilées en méthodes (83-grammar.st) : la méta-grammaire, puis
 celle des expressions régulières (84-regex.st). Elles le sont ici, une fois chargé le compilateur
 Smalltalk (84-st*), qui les compile : au chargement du noyau, plus rien ne passe par le compilateur
 écrit en Lisp (épique #299, étape 10h-3). La grammaire des types (84-types.st), chargée après, s'en
 sert déjà."
Eval [ MetaGrammar compileGrammar. RegexGrammar compileGrammar ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: MetaGrammar RegexGrammar"
