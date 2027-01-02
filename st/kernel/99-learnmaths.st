"Apprendre (epic #753), steps 0 and 1: the maths content of the last two collège years (4e and 3e,
 French programme of cycle 4) and its exercise generators.
 - MathsCatalog notions: the notions as literal data, read and checked by KnowledgeGraph maths
   (format in Notion class >> fromData:subject:).
 - One ExerciseGenerator subclass per kind of exercise. Each draws its numbers from its random
   stream, writes the French statement, the task in Cas syntax (the independent check of the tests),
   the expected answer and the wrong answers that reveal a misconception of the notion."

Object subclass: MathsCatalog [
  MathsCatalog class >> notions [
    ^#(
  #(#'signed-product' 'Multiplier des nombres relatifs' #'4e' #numbers #()
    #('Appliquer la règle des signes à un produit' 'Calculer un produit de plusieurs facteurs relatifs')
    #(#(#'sign-rule' 'Croire que le produit de deux nombres négatifs est négatif'))
    #(#symbolic #numeric #verbal)
    'Les entiers relatifs forment un anneau intègre ; la règle des signes découle de la distributivité.')
  #(#'signed-quotient' 'Diviser des nombres relatifs' #'4e' #numbers #(#'signed-product')
    #('Appliquer la règle des signes à un quotient' 'Écrire un quotient de relatifs sous forme simplifiée')
    #(#(#'quotient-sign' 'Oublier le signe du dénominateur'))
    #(#symbolic #numeric)
    'Le quotient comme produit par l''inverse : l''inverse dans le corps des rationnels.')
  #(#'fraction-compare' 'Comparer des fractions' #'4e' #numbers #()
    #('Réduire au même dénominateur pour comparer' 'Ranger des fractions')
    #(#(#'compare-denominators' 'Croire que la fraction au plus grand dénominateur est la plus grande'))
    #(#symbolic #numeric #graphic)
    'Ordre sur les rationnels ; densité de Q dans R.')
  #(#'fraction-sum' 'Additionner et soustraire des fractions' #'4e' #numbers #(#'fraction-compare')
    #('Réduire au même dénominateur' 'Additionner deux fractions de dénominateurs différents' 'Simplifier le résultat')
    #(#(#'add-denominators' 'Additionner les numérateurs entre eux et les dénominateurs entre eux')
      #(#'keep-one-denominator' 'Garder un des deux dénominateurs sans changer les numérateurs'))
    #(#symbolic #numeric #graphic)
    'Construction de Q comme corps des fractions de Z : l''addition est bien définie sur les classes.')
  #(#'fraction-product' 'Multiplier des fractions' #'4e' #numbers #(#'signed-product')
    #('Multiplier numérateurs et dénominateurs' 'Simplifier avant de multiplier')
    #(#(#'multiply-numerator-only' 'Multiplier seulement les numérateurs')
      #(#'common-denominator-product' 'Réduire au même dénominateur puis garder ce dénominateur'))
    #(#symbolic #numeric #graphic)
    'Le produit dans le corps Q ; compatibilité avec la relation d''équivalence.')
  #(#'fraction-quotient' 'Diviser par une fraction' #'4e' #numbers #(#'fraction-product' #'signed-quotient')
    #('Diviser par un nombre, c''est multiplier par son inverse')
    #(#(#'forget-inverse' 'Multiplier par la fraction au lieu de son inverse')
      #(#'invert-first' 'Prendre l''inverse de la première fraction'))
    #(#symbolic #numeric)
    'Existence de l''inverse pour tout élément non nul : Q est un corps.')
  #(#'powers-of-ten' 'Puissances de 10' #'4e' #numbers #(#'signed-product')
    #('Utiliser 10^n × 10^p = 10^(n+p)' 'Utiliser les exposants négatifs')
    #(#(#'multiply-exponents' 'Multiplier les exposants d''un produit de puissances')
      #(#'negative-exponent-sign' 'Croire que 10^(-n) est négatif'))
    #(#symbolic #numeric)
    'Morphisme de (Z, +) vers (Q*, ×) : n ↦ 10^n ; ordres de grandeur.')
  #(#'scientific-notation' 'Notation scientifique' #'4e' #numbers #(#'powers-of-ten')
    #('Écrire un nombre sous la forme a × 10^n avec 1 ≤ a < 10' 'Comparer des ordres de grandeur')
    #(#(#'mantissa-range' 'Accepter une mantisse supérieure ou égale à 10'))
    #(#symbolic #numeric)
    'Virgule flottante et chiffres significatifs ; erreurs d''arrondi en calcul numérique.')
  #(#'integer-powers' 'Puissances d''un nombre relatif' #'4e' #numbers #(#'powers-of-ten')
    #('Calculer a^n pour un entier n' 'Utiliser les règles de calcul sur les puissances')
    #(#(#'power-times' 'Confondre a^n avec a × n')
      #(#'negative-base-parity' 'Oublier que (-a)^n dépend de la parité de n'))
    #(#symbolic #numeric)
    'Puissances dans un monoïde ; exponentiation rapide.')
  #(#'square-root' 'Racine carrée' #'4e' #numbers #(#'integer-powers')
    #('Connaître les carrés parfaits' 'Définir la racine carrée d''un nombre positif')
    #(#(#'sqrt-half' 'Confondre la racine carrée avec la moitié')
      #(#'sqrt-of-sum' 'Croire que √(a + b) = √a + √b'))
    #(#symbolic #numeric #geometric)
    'Irrationalité de √2 ; extensions quadratiques Q(√d).')
  #(#'primes' 'Nombres premiers' #'4e' #numbers #()
    #('Reconnaître un nombre premier' 'Utiliser les critères de divisibilité')
    #(#(#'one-is-prime' 'Croire que 1 est premier'))
    #(#numeric #verbal)
    'Infinité des nombres premiers ; crible d''Ératosthène ; anneaux euclidiens.')
  #(#'literal-expression' 'Expression littérale et substitution' #'4e' #algebra #(#'signed-product')
    #('Calculer la valeur d''une expression pour une valeur de la lettre' 'Traduire un programme de calcul')
    #(#(#'juxtaposition-sum' 'Lire 3x comme 3 + x'))
    #(#symbolic #numeric #verbal)
    'Polynômes comme fonctions et comme objets formels : évaluation dans un anneau.')
  #(#'reduce' 'Réduire une expression littérale' #'4e' #algebra #(#'literal-expression')
    #('Regrouper les termes semblables' 'Écrire une expression réduite et ordonnée')
    #(#(#'mix-terms' 'Additionner des termes en x et des termes constants')
      #(#'drop-minus' 'Oublier le signe moins devant un terme'))
    #(#symbolic)
    'Forme normale d''un polynôme ; l''anneau Q[x].')
  #(#'simple-distributivity' 'Développer avec la simple distributivité' #'4e' #algebra #(#'reduce')
    #('Développer k(a + b)' 'Développer puis réduire')
    #(#(#'distribute-first-term-only' 'Ne multiplier que le premier terme de la parenthèse')
      #(#'minus-parenthesis' 'Ne pas changer les signes en supprimant -(…)'))
    #(#symbolic #geometric)
    'La distributivité, axiome des anneaux ; aire d''un rectangle découpé.')
  #(#'linear-equation' 'Résoudre une équation du premier degré' #'4e' #algebra #(#'reduce' #'fraction-quotient')
    #('Isoler l''inconnue' 'Vérifier une solution' 'Donner la solution sous forme simplifiée')
    #(#(#'move-without-sign-change' 'Changer un terme de membre sans changer son signe')
      #(#'divide-wrong-way' 'Diviser le coefficient par le terme constant'))
    #(#symbolic #numeric #graphic)
    'Systèmes linéaires, pivot de Gauss ; l''équation ax = b dans un corps.')
  #(#'equation-modelling' 'Mettre un problème en équation' #'4e' #algebra #(#'linear-equation')
    #('Choisir l''inconnue' 'Écrire l''équation traduisant l''énoncé' 'Interpréter la solution')
    #(#(#'unknown-unclear' 'Ne pas préciser ce que représente l''inconnue'))
    #(#verbal #symbolic)
    'Modélisation mathématique : du problème concret au modèle et retour.')
  #(#'test-equality' 'Tester une égalité par substitution' #'4e' #algebra #(#'literal-expression')
    #('Tester si une égalité est vraie pour une valeur' 'Distinguer égalité vraie pour une valeur et identité')
    #(#(#'one-value-proof' 'Croire qu''un exemple prouve une identité'))
    #(#symbolic #numeric #verbal)
    'Identités polynomiales : un polynôme nul en une infinité de points est nul.')
  #(#'fourth-proportional' 'Quatrième proportionnelle' #'4e' #measures #(#'fraction-product')
    #('Reconnaître une situation de proportionnalité' 'Calculer une quatrième proportionnelle')
    #(#(#'additive-reasoning' 'Raisonner par différence au lieu de rapport'))
    #(#numeric #table #verbal)
    'Applications linéaires de R dans R ; le produit en croix comme égalité de rapports.')
  #(#'percentages' 'Appliquer un pourcentage' #'4e' #measures #(#'fourth-proportional')
    #('Calculer p % d''une quantité' 'Retrouver un pourcentage')
    #(#(#'divide-by-rate' 'Diviser par le taux au lieu de multiplier')
      #(#'percent-as-unit' 'Prendre p % de n pour n - p'))
    #(#numeric #verbal #table)
    'Taux et coefficients multiplicateurs ; intérêts composés.')
  #(#'speed' 'Vitesse moyenne et grandeurs quotients' #'4e' #measures #(#'fourth-proportional')
    #('Calculer une vitesse moyenne' 'Convertir des unités de vitesse')
    #(#(#'average-of-speeds' 'Calculer la vitesse moyenne comme moyenne des vitesses'))
    #(#numeric #verbal #graphic)
    'Dérivée comme vitesse instantanée ; analyse dimensionnelle.')
  #(#'proportionality-graph' 'Reconnaître la proportionnalité sur un graphique' #'4e' #functions #(#'fourth-proportional')
    #('Reconnaître une droite passant par l''origine' 'Lire le coefficient de proportionnalité')
    #(#(#'any-line-proportional' 'Croire que toute droite traduit la proportionnalité'))
    #(#graphic #table)
    'Graphe d''une application linéaire : sous-espace vectoriel de dimension 1.')
  #(#'pythagoras' 'Théorème de Pythagore' #'4e' #geometry #(#'square-root')
    #('Calculer la longueur d''un côté d''un triangle rectangle' 'Repérer l''hypoténuse')
    #(#(#'add-lengths' 'Additionner les longueurs au lieu de leurs carrés')
      #(#'hypotenuse-as-leg' 'Prendre l''hypoténuse pour un côté de l''angle droit'))
    #(#geometric #symbolic #numeric)
    'Produit scalaire et norme euclidienne ; Pythagore dans un espace préhilbertien.')
  #(#'pythagoras-converse' 'Réciproque du théorème de Pythagore' #'4e' #geometry #(#'pythagoras')
    #('Montrer qu''un triangle est rectangle' 'Rédiger la réciproque et la contraposée')
    #(#(#'converse-confusion' 'Utiliser le théorème direct pour prouver qu''un triangle est rectangle'))
    #(#geometric #verbal)
    'Logique : implication, réciproque, contraposée.')
  #(#'cosine' 'Cosinus d''un angle aigu' #'4e' #geometry #(#'pythagoras' #'fourth-proportional')
    #('Écrire le cosinus dans un triangle rectangle' 'Calculer une longueur ou un angle')
    #(#(#'cos-ratio-inverted' 'Inverser le rapport côté adjacent sur hypoténuse'))
    #(#geometric #symbolic)
    'Fonctions circulaires ; cercle trigonométrique ; séries entières.')
  #(#'nested-triangles' 'Triangles emboîtés et proportionnalité' #'4e' #geometry #(#'fourth-proportional')
    #('Reconnaître la configuration' 'Écrire l''égalité des rapports')
    #(#(#'wrong-ratio-pairing' 'Associer des côtés qui ne se correspondent pas'))
    #(#geometric #symbolic)
    'Homothéties et géométrie affine.')
  #(#'translation' 'Translations' #'4e' #geometry #()
    #('Construire l''image d''une figure par une translation' 'Reconnaître une translation')
    #(#(#'translation-as-symmetry' 'Confondre translation et symétrie'))
    #(#geometric #graphic)
    'Groupe des translations d''un espace affine ; vecteurs.')
  #(#'pyramid-cone' 'Volume d''une pyramide et d''un cône' #'4e' #measures #(#'fraction-product')
    #('Calculer le volume d''une pyramide ou d''un cône' 'Convertir des unités de volume')
    #(#(#'forget-third' 'Oublier le facteur 1/3'))
    #(#geometric #symbolic #numeric)
    'Intégrale d''une section : le facteur 1/3 vient de l''intégrale de x².')
  #(#'weighted-mean' 'Moyenne et moyenne pondérée' #'4e' #data #(#'fraction-sum')
    #('Calculer une moyenne' 'Calculer une moyenne pondérée par des effectifs')
    #(#(#'mean-of-values-only' 'Ignorer les effectifs dans une moyenne pondérée')
      #(#'wrong-count' 'Diviser par un mauvais nombre de valeurs'))
    #(#numeric #table)
    'Espérance d''une variable aléatoire ; barycentre.')
  #(#'median' 'Médiane' #'4e' #data #()
    #('Ranger une série' 'Déterminer une médiane')
    #(#(#'median-unsorted' 'Prendre la valeur du milieu sans ranger la série'))
    #(#numeric #table #graphic)
    'Quantiles ; robustesse des indicateurs statistiques.')
  #(#'probability-intro' 'Probabilités : vocabulaire et calcul' #'4e' #data #(#'fraction-compare')
    #('Identifier issues et événements' 'Calculer une probabilité en situation d''équiprobabilité')
    #(#(#'equiprobable-always' 'Croire que toutes les issues sont toujours équiprobables'))
    #(#numeric #verbal #table)
    'Espaces probabilisés finis ; axiomes de Kolmogorov.')
  #(#'loops' 'Boucles et variables dans un programme' #'4e' #algorithms #(#'literal-expression')
    #('Lire un programme avec une boucle' 'Suivre l''évolution d''une variable')
    #(#(#'loop-count' 'Se tromper d''une unité sur le nombre de tours'))
    #(#symbolic #verbal)
    'Invariants de boucle et preuve de programmes.')
  #(#'prime-factorisation' 'Décomposition en facteurs premiers' #'3e' #numbers #(#'primes')
    #('Décomposer un entier en produit de facteurs premiers' 'Utiliser la décomposition pour simplifier')
    #(#(#'non-prime-factor' 'Laisser un facteur non premier dans la décomposition'))
    #(#numeric #symbolic)
    'Théorème fondamental de l''arithmétique ; anneaux factoriels.')
  #(#'irreducible-fraction' 'Rendre une fraction irréductible' #'3e' #numbers #(#'prime-factorisation' #'fraction-sum')
    #('Simplifier par le PGCD' 'Reconnaître une fraction irréductible')
    #(#(#'partial-simplification' 'Simplifier une seule fois sans atteindre la forme irréductible'))
    #(#numeric #symbolic)
    'Algorithme d''Euclide ; théorème de Bézout.')
  #(#'double-distributivity' 'Double distributivité' #'3e' #algebra #(#'simple-distributivity')
    #('Développer (a + b)(c + d)' 'Développer puis réduire')
    #(#(#'forget-cross-terms' 'Oublier les produits croisés')
      #(#'add-instead-of-multiply' 'Additionner les termes au lieu de les multiplier'))
    #(#symbolic #geometric)
    'Produit de polynômes ; degré d''un produit.')
  #(#'special-products' 'Identités remarquables' #'3e' #algebra #(#'double-distributivity')
    #('Développer (a + b)(a - b)' 'Développer (a + b)² et (a - b)²')
    #(#(#'square-of-sum' 'Croire que (a + b)² = a² + b²')
      #(#'difference-sign' 'Se tromper de signe dans (a + b)(a - b)'))
    #(#symbolic #geometric)
    'Formule du binôme de Newton ; coefficients binomiaux.')
  #(#'factorisation' 'Factoriser par un facteur commun' #'3e' #algebra #(#'simple-distributivity')
    #('Repérer un facteur commun' 'Écrire une expression sous forme de produit')
    #(#(#'partial-factor' 'Ne pas mettre en facteur le plus grand facteur commun')
      #(#'factor-leaves-zero' 'Écrire 0 au lieu de 1 à la place du facteur retiré'))
    #(#symbolic)
    'Factorisation dans Q[x] ; polynômes irréductibles.')
  #(#'factorising-identity' 'Factoriser a² - b²' #'3e' #algebra #(#'special-products' #'factorisation')
    #('Reconnaître une différence de deux carrés' 'Factoriser avec l''identité')
    #(#(#'sum-of-squares-factor' 'Croire que a² + b² se factorise dans les réels'))
    #(#symbolic)
    'Irréductibilité de x² + 1 sur R, factorisation sur C.')
  #(#'zero-product' 'Équation produit nul' #'3e' #algebra #(#'factorisation' #'linear-equation')
    #('Utiliser : un produit est nul si et seulement si un facteur est nul' 'Donner toutes les solutions')
    #(#(#'one-solution-only' 'Ne donner qu''une solution'))
    #(#symbolic #graphic)
    'Anneaux intègres : absence de diviseurs de zéro.')
  #(#'square-equation' 'Équations x² = a' #'3e' #algebra #(#'square-root' #'linear-equation')
    #('Résoudre x² = a selon le signe de a' 'Donner les deux solutions')
    #(#(#'forget-negative-root' 'Oublier la solution négative'))
    #(#symbolic #graphic)
    'Racines d''un polynôme ; nombre de racines et degré.')
  #(#'inequalities' 'Inéquations du premier degré' #'3e' #algebra #(#'linear-equation')
    #('Résoudre une inéquation' 'Représenter les solutions sur une droite graduée')
    #(#(#'keep-direction-negative' 'Garder le sens de l''inégalité en multipliant par un négatif'))
    #(#symbolic #graphic)
    'Corps ordonnés ; compatibilité de l''ordre avec les opérations.')
  #(#'function-notion' 'Notion de fonction : image et antécédent' #'3e' #functions #(#'literal-expression')
    #('Calculer une image' 'Déterminer un antécédent' 'Utiliser la notation f(x)')
    #(#(#'image-antecedent-swap' 'Confondre image et antécédent')
      #(#'f-times-x' 'Lire f(x) comme f × x'))
    #(#symbolic #table #graphic #verbal)
    'Applications entre ensembles ; injectivité, surjectivité.')
  #(#'linear-function' 'Fonctions linéaires' #'3e' #functions #(#'function-notion' #'proportionality-graph')
    #('Reconnaître une fonction linéaire' 'Déterminer le coefficient à partir d''une image')
    #(#(#'linear-with-constant' 'Croire que x ↦ ax + b est linéaire quand b ≠ 0'))
    #(#symbolic #graphic #table)
    'Applications linéaires et matrices ; dimension 1.')
  #(#'affine-function' 'Fonctions affines' #'3e' #functions #(#'linear-function')
    #('Calculer une image par une fonction affine' 'Déterminer une fonction affine à partir de deux images')
    #(#(#'forget-constant' 'Oublier le terme constant b')
      #(#'slope-intercept-swap' 'Confondre le coefficient directeur et l''ordonnée à l''origine'))
    #(#symbolic #graphic #table)
    'Applications affines ; géométrie affine et barycentres.')
  #(#'function-graph' 'Lire et tracer une représentation graphique' #'3e' #functions #(#'function-notion')
    #('Lire une image sur un graphique' 'Tracer la représentation d''une fonction')
    #(#(#'axes-swap' 'Lire l''image sur l''axe des abscisses'))
    #(#graphic #table)
    'Graphe d''une application ; continuité et lecture graphique.')
  #(#'percentage-change' 'Évolutions en pourcentage' #'3e' #functions #(#'percentages' #'linear-function')
    #('Utiliser un coefficient multiplicateur' 'Enchaîner deux évolutions')
    #(#(#'add-successive-rates' 'Additionner des taux d''évolution successifs'))
    #(#numeric #symbolic)
    'Suites géométriques ; croissance exponentielle et logarithme.')
  #(#'thales' 'Théorème de Thalès' #'3e' #geometry #(#'nested-triangles')
    #('Calculer une longueur avec le théorème de Thalès' 'Reconnaître les deux configurations')
    #(#(#'thales-wrong-ratios' 'Écrire des rapports qui ne se correspondent pas'))
    #(#geometric #symbolic)
    'Homothéties ; le théorème de Thalès en géométrie affine.')
  #(#'thales-converse' 'Réciproque du théorème de Thalès' #'3e' #geometry #(#'thales')
    #('Montrer que deux droites sont parallèles' 'Vérifier l''alignement dans le même ordre')
    #(#(#'order-of-points' 'Ignorer l''ordre des points sur les droites'))
    #(#geometric #verbal)
    'Logique des réciproques ; parallélisme en géométrie affine.')
  #(#'trigonometry' 'Trigonométrie : sinus, cosinus, tangente' #'3e' #geometry #(#'cosine')
    #('Choisir la bonne relation trigonométrique' 'Calculer un angle ou une longueur')
    #(#(#'soh-cah-toa-mixup' 'Confondre côté opposé et côté adjacent'))
    #(#geometric #symbolic)
    'Fonctions trigonométriques, formules d''addition, exponentielle complexe.')
  #(#'homothety' 'Homothéties' #'3e' #geometry #(#'thales' #'translation')
    #('Construire l''image d''une figure par une homothétie' 'Utiliser le rapport, positif ou négatif')
    #(#(#'negative-ratio' 'Ignorer le sens d''une homothétie de rapport négatif'))
    #(#geometric #graphic)
    'Groupe des homothéties-translations ; similitudes.')
  #(#'rotation' 'Rotations' #'3e' #geometry #(#'translation')
    #('Construire l''image d''une figure par une rotation' 'Reconnaître une rotation')
    #(#(#'rotation-direction' 'Tourner dans le mauvais sens'))
    #(#geometric #graphic)
    'Groupe orthogonal SO(2) ; nombres complexes de module 1.')
  #(#'scaling' 'Agrandissement et réduction : aires et volumes' #'3e' #measures #(#'homothety' #'pyramid-cone')
    #('Savoir que les aires sont multipliées par k² et les volumes par k³')
    #(#(#'linear-scaling-volume' 'Multiplier aires et volumes par k'))
    #(#geometric #numeric)
    'Mesure de Lebesgue et déterminant : effet d''une application linéaire sur les volumes.')
  #(#'sphere' 'Sphère et boule' #'3e' #measures #(#'pyramid-cone')
    #('Calculer l''aire d''une sphère et le volume d''une boule' 'Repérer un point sur une sphère')
    #(#(#'sphere-formula-mix' 'Confondre l''aire de la sphère et le volume de la boule'))
    #(#geometric #symbolic)
    'Intégrales en coordonnées sphériques.')
  #(#'two-stage-probability' 'Expériences aléatoires à deux épreuves' #'3e' #data #(#'probability-intro' #'fraction-product')
    #('Représenter par un arbre ou un tableau' 'Calculer la probabilité d''un événement')
    #(#(#'add-along-branch' 'Additionner les probabilités le long d''une branche'))
    #(#table #graphic #numeric)
    'Probabilités conditionnelles et indépendance.')
  #(#'range-statistics' 'Étendue et dispersion' #'3e' #data #(#'median')
    #('Calculer une étendue' 'Comparer deux séries par leurs indicateurs')
    #(#(#'range-as-max' 'Confondre l''étendue et la plus grande valeur'))
    #(#numeric #table)
    'Variance et écart type ; inégalité de Bienaymé-Tchebychev.')
  #(#'functions-programming' 'Fonctions dans un programme' #'3e' #algorithms #(#'loops' #'function-notion')
    #('Écrire une fonction qui rend une valeur' 'Décomposer un problème en sous-programmes')
    #(#(#'print-versus-return' 'Confondre afficher une valeur et la rendre'))
    #(#symbolic #verbal)
    'Lambda-calcul ; fonctions récursives.')
    )
  ]
]

"--- generators"
ExerciseGenerator subclass: SignedProductGenerator [
  SignedProductGenerator class >> kind [ ^#'signed-product' ]
  notion [ ^#'signed-product' ]
  form [ ^#simplified ]
  build: r seed: s [
    | a b |
    a := r nonZeroBetween: -12 and: 12. b := r nonZeroBetween: -12 and: 12.
    (a > 0 and: [b > 0]) ifTrue: [a := a negated].
    ^self item: s
      statement: 'Calculer : ' , (LearnText factor: a) , ' × ' , (LearnText factor: b)
      task: (LearnText factor: a) , ' × ' , (LearnText factor: b)
      answer: (LearnText number: a * b)
      distractors: {{#'sign-rule'. LearnText number: (a * b) negated}}
  ]
]

ExerciseGenerator subclass: FractionSumGenerator [
  FractionSumGenerator class >> kind [ ^#'fraction-sum' ]
  notion [ ^#'fraction-sum' ]
  form [ ^#simplified ]
  build: r seed: s [
    | a b c d op |
    b := r between: 2 and: 9. [d := r between: 2 and: 12. d = b] whileTrue.
    a := r between: 1 and: 9. c := r between: 1 and: 9.
    op := r pick: #('+' '-').
    ^self item: s
      statement: 'Calculer et donner le résultat sous forme irréductible : ' , a printString , '/' , b printString , ' ' , op , ' ' , c printString , '/' , d printString
      task: a printString , '/' , b printString , ' ' , op , ' ' , c printString , '/' , d printString
      answer: (LearnText number: (op = '+' ifTrue: [a / b + (c / d)] ifFalse: [a / b - (c / d)]))
      distractors: {
        {#'add-denominators'. '(' , a printString , op , c printString , ')/' , (b + d) printString}.
        {#'keep-one-denominator'. '(' , a printString , op , c printString , ')/' , (b max: d) printString}}
      figure: ((a <= b and: [c <= d]) ifTrue: [MathsFigures fractionBars: {{a. b}. {c. d}}] ifFalse: [nil])
  ]
]

ExerciseGenerator subclass: FractionProductGenerator [
  FractionProductGenerator class >> kind [ ^#'fraction-product' ]
  notion [ ^#'fraction-product' ]
  form [ ^#simplified ]
  build: r seed: s [
    | a b c d t |
    a := r nonZeroBetween: -9 and: 9. b := r between: 2 and: 9. c := r between: 1 and: 9. d := r between: 2 and: 9.
    "written as drawn, even when reducible"
    t := '(' , a printString , '/' , b printString , ') × (' , c printString , '/' , d printString , ')'.
    ^self item: s
      statement: 'Calculer et donner le résultat sous forme irréductible : ' , t
      task: t
      answer: (LearnText number: a * c / (b * d))
      distractors: {{#'multiply-numerator-only'. (a * c) printString , '/' , b printString}.
        {#'common-denominator-product'. (a * d * c * b) printString , '/' , (b * d) printString}}
  ]
]

ExerciseGenerator subclass: FractionQuotientGenerator [
  FractionQuotientGenerator class >> kind [ ^#'fraction-quotient' ]
  notion [ ^#'fraction-quotient' ]
  form [ ^#simplified ]
  build: r seed: s [
    | a b c d t |
    a := r nonZeroBetween: -9 and: 9. [b := r between: 2 and: 9. b = a abs] whileTrue. c := r between: 1 and: 9. [d := r between: 2 and: 9. d = c] whileTrue.
    t := '(' , a printString , '/' , b printString , ') ÷ (' , c printString , '/' , d printString , ')'.
    ^self item: s
      statement: 'Calculer et donner le résultat sous forme irréductible : ' , t
      task: t
      answer: (LearnText number: a * d / (b * c))
      distractors: {{#'forget-inverse'. LearnText number: a * c / (b * d)}.
        {#'invert-first'. LearnText number: b * c / (a * d)}}
  ]
]

ExerciseGenerator subclass: PowersOfTenGenerator [
  PowersOfTenGenerator class >> kind [ ^#'powers-of-ten' ]
  notion [ ^#'powers-of-ten' ]
  build: r seed: s [
    | n p t |
    n := r nonZeroBetween: -6 and: 8. p := r nonZeroBetween: -6 and: 8.
    [n * p = (n + p)] whileTrue: [p := p + 1].
    t := '10^' , (LearnText factor: n) , ' × 10^' , (LearnText factor: p).
    ^self item: s
      statement: 'Écrire sous la forme d''une puissance de 10 : ' , t
      task: t
      answer: '10^' , (LearnText factor: n + p)
      distractors: {{#'multiply-exponents'. '10^' , (LearnText factor: n * p)}}
  ]
]

ExerciseGenerator subclass: ReduceGenerator [
  ReduceGenerator class >> kind [ ^#reduce ]
  notion [ ^#reduce ]
  form [ ^#reduced ]
  build: r seed: s [
    | x a b c d t |
    x := r pick: #('x' 'a' 'y' 't').
    a := r nonZeroBetween: -9 and: 9. b := r nonZeroBetween: -9 and: 9.
    [c := r nonZeroBetween: -9 and: 9. a + c = 0] whileTrue.
    d := r nonZeroBetween: -9 and: 9.
    [b + d = 0] whileTrue: [d := d + 1].
    t := LearnText terms: {{a. x}. {b. ''}. {c. x}. {d. ''}}.
    ^self item: s
      statement: 'Réduire l''expression : ' , t
      task: t
      answer: (LearnText linear: a + c plus: b + d in: x)
      distractors: {{#'mix-terms'. LearnText terms: {{a + b + c + d. x}}}.
        {#'drop-minus'. LearnText linear: a abs + c abs plus: b abs + d abs in: x}}
  ]
]

ExerciseGenerator subclass: SimpleExpandGenerator [
  SimpleExpandGenerator class >> kind [ ^#'simple-expand' ]
  notion [ ^#'simple-distributivity' ]
  form [ ^#reduced ]
  build: r seed: s [
    | k a b t |
    k := r nonZeroBetween: -9 and: 9. a := r nonZeroBetween: -9 and: 9. b := r nonZeroBetween: -9 and: 9.
    (k = 1) ifTrue: [k := 2].
    t := (k = -1 ifTrue: ['-'] ifFalse: [LearnText number: k]) , '(' , (LearnText linear: a plus: b in: 'x') , ')'.
    ^self item: s
      statement: 'Développer et réduire : ' , t
      task: t
      answer: (LearnText linear: k * a plus: k * b in: 'x')
      distractors: {{#'distribute-first-term-only'. LearnText linear: k * a plus: b in: 'x'}}
  ]
]

ExerciseGenerator subclass: DoubleExpandGenerator [
  DoubleExpandGenerator class >> kind [ ^#'double-expand' ]
  notion [ ^#'double-distributivity' ]
  form [ ^#reduced ]
  build: r seed: s [
    | a b c d t |
    a := r nonZeroBetween: -5 and: 5. b := r nonZeroBetween: -9 and: 9.
    c := r nonZeroBetween: -5 and: 5. d := r nonZeroBetween: -9 and: 9.
    t := '(' , (LearnText linear: a plus: b in: 'x') , ')(' , (LearnText linear: c plus: d in: 'x') , ')'.
    ^self item: s
      statement: 'Développer et réduire : ' , t
      task: t
      answer: (Cas canonical: t)
      distractors: {{#'forget-cross-terms'. LearnText terms: {{a * c. 'x²'}. {b * d. ''}}}.
        {#'add-instead-of-multiply'. LearnText linear: a + c plus: b + d in: 'x'}}
  ]
]

ExerciseGenerator subclass: SpecialProductGenerator [
  SpecialProductGenerator class >> kind [ ^#'special-products' ]
  notion [ ^#'special-products' ]
  form [ ^#reduced ]
  build: r seed: s [
    | a b t shape |
    a := r between: 1 and: 6. b := r between: 1 and: 9.
    shape := r between: 1 and: 3.
    t := shape = 1
      ifTrue: ['(' , (LearnText linear: a plus: b in: 'x') , ')²']
      ifFalse: [shape = 2
        ifTrue: ['(' , (LearnText linear: a plus: b negated in: 'x') , ')²']
        ifFalse: ['(' , (LearnText linear: a plus: b in: 'x') , ')(' , (LearnText linear: a plus: b negated in: 'x') , ')']].
    ^self item: s
      statement: 'Développer et réduire : ' , t
      task: t
      answer: (Cas canonical: t)
      distractors: (shape = 3
        ifTrue: [{{#'difference-sign'. LearnText terms: {{a * a. 'x²'}. {b * b. ''}}}}]
        ifFalse: [{{#'square-of-sum'. LearnText terms: {{a * a. 'x²'}. {b * b. ''}}}.
          {#'square-of-sum'. LearnText terms: {{a * a. 'x²'}. {b * b negated. ''}}}}])
  ]
]

ExerciseGenerator subclass: FactorGenerator [
  FactorGenerator class >> kind [ ^#factorisation ]
  notion [ ^#factorisation ]
  form [ ^#factored ]
  build: r seed: s [
    | k a b t |
    k := r between: 2 and: 9.
    [a := r between: 1 and: 9. b := r nonZeroBetween: -9 and: 9. (a gcd: b) = 1] whileFalse.
    t := LearnText linear: k * a plus: k * b in: 'x'.
    ^self item: s
      statement: 'Factoriser : ' , t
      task: t
      answer: k printString , '(' , (LearnText linear: a plus: b in: 'x') , ')'
      distractors: {{#'factor-leaves-zero'. k printString , '(' , (LearnText linear: a plus: 0 in: 'x') , ')'}}
  ]
]

ExerciseGenerator subclass: LinearEquationGenerator [
  LinearEquationGenerator class >> kind [ ^#'linear-equation' ]
  notion [ ^#'linear-equation' ]
  form [ ^#solution ]
  build: r seed: s [
    | a b c d t |
    a := r nonZeroBetween: -9 and: 9. b := r between: -12 and: 12.
    [c := r between: -9 and: 9. a = c] whileTrue.
    d := r between: -12 and: 12.
    t := (LearnText linear: a plus: b in: 'x') , ' = ' , (LearnText linear: c plus: d in: 'x').
    ^self item: s
      statement: 'Résoudre l''équation : ' , t
      task: t
      answer: (LearnText number: d - b / (a - c))
      distractors: {{#'move-without-sign-change'. LearnText number: d + b / (a + c = 0 ifTrue: [a - c] ifFalse: [a + c])}.
        {#'divide-wrong-way'. (d - b) = 0 ifTrue: ['1'] ifFalse: [LearnText number: a - c / (d - b)]}}
  ]
]

ExerciseGenerator subclass: PythagorasGenerator [
  PythagorasGenerator class >> kind [ ^#pythagoras ]
  notion [ ^#pythagoras ]
  form [ ^#any ]
  build: r seed: s [
    | a b h |
    a := r between: 1 and: 15. b := r between: 1 and: 15.
    (r between: 1 and: 2) = 1
      ifTrue: [
        ^self item: s
          statement: 'ABC est rectangle en A, avec AB = ' , a printString , ' cm et AC = ' , b printString , ' cm. Calculer BC (valeur exacte, en cm).'
          task: 'sqrt(' , a printString , '^2 + ' , b printString , '^2)'
          answer: (Cas canonical: 'sqrt(' , (a * a + (b * b)) printString , ')')
          distractors: {{#'add-lengths'. (a + b) printString}}
          figure: (MathsFigures rightTriangleAB: a ac: b bc: nil)]
      ifFalse: [
        h := (a max: b) + (r between: 1 and: 6).
        ^self item: s
          statement: 'ABC est rectangle en A, avec BC = ' , h printString , ' cm et AB = ' , a printString , ' cm. Calculer AC (valeur exacte, en cm).'
          task: 'sqrt(' , h printString , '^2 - ' , a printString , '^2)'
          answer: (Cas canonical: 'sqrt(' , (h * h - (a * a)) printString , ')')
          distractors: {{#'hypotenuse-as-leg'. Cas canonical: 'sqrt(' , (h * h + (a * a)) printString , ')'}.
            {#'add-lengths'. (h - a) printString}}
          figure: (MathsFigures rightTriangleAB: a ac: nil bc: h)]
  ]
  "the square of the answer is the sum or difference of the squares"
  verify: anItem [
    | t inner |
    t := anItem task.
    inner := t copyFrom: 6 to: t size - 1.
    ^(Cas normalize: '(' , anItem answer , ')^2') constantValue = (Cas evaluate: inner at: Dictionary new)
  ]
]

ExerciseGenerator subclass: PercentageGenerator [
  PercentageGenerator class >> kind [ ^#percentages ]
  notion [ ^#percentages ]
  form [ ^#simplified ]
  build: r seed: s [
    | p n t |
    p := r pick: #(5 10 12 15 20 25 30 40 50 60 75 80 120).
    n := (r between: 1 and: 40) * 20.
    t := p printString , '/100 × ' , n printString.
    ^self item: s
      statement: 'Calculer ' , p printString , ' % de ' , n printString , '.'
      task: t
      answer: (LearnText number: p * n / 100)
      distractors: {{#'divide-by-rate'. LearnText number: n / p}. {#'percent-as-unit'. LearnText number: n - p}}
      figure: (MathsFigures percentBar: p)
  ]
]

ExerciseGenerator subclass: AffineImageGenerator [
  AffineImageGenerator class >> kind [ ^#'affine-image' ]
  notion [ ^#'affine-function' ]
  form [ ^#simplified ]
  build: r seed: s [
    | a b k |
    a := r nonZeroBetween: -9 and: 9. b := r nonZeroBetween: -12 and: 12. k := r between: -10 and: 10.
    ^self item: s
      statement: 'f est la fonction définie par f(x) = ' , (LearnText linear: a plus: b in: 'x') , '. Calculer f(' , k printString , ').'
      task: (LearnText factor: a) , ' × ' , (LearnText factor: k) , ' + ' , (LearnText factor: b)
      answer: (LearnText number: a * k + b)
      distractors: {{#'forget-constant'. LearnText number: a * k}. {#'slope-intercept-swap'. LearnText number: b * k + a}}
      figure: (MathsFigures affineGraphA: a b: b mark: k)
  ]
]

ExerciseGenerator subclass: WeightedMeanGenerator [
  WeightedMeanGenerator class >> kind [ ^#'weighted-mean' ]
  notion [ ^#'weighted-mean' ]
  form [ ^#simplified ]
  build: r seed: s [
    | values counts total n plain t |
    values := (1 to: 3) collect: [:i | r between: 0 and: 20].
    counts := (1 to: 3) collect: [:i | r between: 1 and: 6].
    [counts asSet size = 1] whileTrue: [counts at: 1 put: (counts at: 1) \\ 6 + 1].
    total := 0. n := 0.
    1 to: 3 do: [:i | total := total + ((values at: i) * (counts at: i)). n := n + (counts at: i)].
    plain := ((values at: 1) + (values at: 2) + (values at: 3)) / 3.
    t := '(' , (values at: 1) printString , ' × ' , (counts at: 1) printString , ' + ' , (values at: 2) printString , ' × ' , (counts at: 2) printString
      , ' + ' , (values at: 3) printString , ' × ' , (counts at: 3) printString , ')/' , n printString.
    ^self item: s
      statement: 'Notes : ' , (values at: 1) printString , ' (coefficient ' , (counts at: 1) printString , '), ' , (values at: 2) printString
        , ' (coefficient ' , (counts at: 2) printString , '), ' , (values at: 3) printString , ' (coefficient ' , (counts at: 3) printString
        , '). Calculer la moyenne pondérée (valeur exacte).'
      task: t
      answer: (LearnText number: total / n)
      distractors: {{#'mean-of-values-only'. LearnText number: plain}. {#'wrong-count'. LearnText number: total / 3}}
  ]
]

"requires: Array Cas Dictionary ExerciseGenerator LearnText MathsFigures Object"
