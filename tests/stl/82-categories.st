"Catégories de classes : ClassCategory et SystemOrganizer (objets), pragma <category: '…'> (les deux
 chargeurs), catégorie des fichiers du noyau, journal et commandes Changes, miroirs, modèles,
 différences, et le volet des catégories du Browser"
Object subclass: CatA [
  <category: 'Essai-Cat'>
  | a |
  a [ ^a ]
]
CatA subclass: CatB [
  <category: 'Essai-Cat'>
  b [ ^2 ]
]
Object subclass: CatSans [ c [ ^3 ] ]
CatA extend [
  <category: 'Ignorée'>
  "une extension ne change pas la catégorie"
  a2 [ ^a ]
]

Eval [
  | org c k env m cl cmds s d br typeIn labels text o |
  "--- catégories des classes du noyau (fichier d'origine) et du pragma"
  Object category printNl.
  OrderedCollection category printNl.
  Browser category printNl.
  StParser category printNl.
  CatA category printNl.
  CatA class category printNl.
  CatB category printNl.
  CatSans category printNl.
  (CatA classCategory isKindOf: ClassCategory) printNl.
  CatA classCategory classNames printNl.
  CatA classCategory classes printNl.
  (SystemOrganization == SystemOrganizer live) printNl.
  (SystemOrganization categoryNamed: 'Ignorée') printNl.
  (SystemOrganizer categoryForUnit: '40-collection.st') printNl.
  (SystemOrganizer categoryForUnit: '/x/y/12-mes-outils.st') printNl.
  (SystemOrganizer isKernelUnit: '94-browser.st') printNl.
  (SystemOrganizer isKernelUnit: 'zoo.st') printNl.
  "toutes les classes du noyau sont rangées"
  ((Smalltalk allClasses select: [:x | x category isNil]) collect: [:x | x name]) printNl.

  "--- organisateur à part (les mêmes objets que celui du système)"
  org := SystemOrganizer new.
  c := org addCategory: 'Un'.
  (org addCategory: ' Un ') == c.
  ((org addCategory: 'Un') == c) printNl.
  org classify: 'Pomme' under: 'Un'.
  org classify: 'Abricot' under: 'Un'.
  org classify: #Poire under: 'Deux'.
  org categoryNames printNl.
  c classNames printNl.
  (org categoryOfClassNamed: 'Poire') printNl.
  org classify: 'Poire' under: 'Un'.
  c classNames printNl.
  (org categoryNamed: 'Deux') isEmpty printNl.
  [org removeCategory: 'Un'] on: CategoryError do: [:e | e messageText printNl].
  (org removeCategory: 'Deux') name printNl.
  (org includesCategory: 'Deux') printNl.
  k := org renameCategory: 'Un' to: 'Premier'.
  (k == c) printNl.
  c name printNl.
  (org categoryOfClassNamed: 'Pomme') name printNl.
  org addCategory: 'Autre'.
  [org renameCategory: 'Premier' to: 'Autre'] on: CategoryError do: [:e | e messageText printNl].
  [org addCategory: '  '] on: CategoryError do: [:e | e messageText printNl].
  [org addCategory: 'a''b'] on: CategoryError do: [:e | e messageText printNl].
  (org forgetClassNamed: 'Pomme') name printNl.
  c classNames printNl.
  (org categoryOfClassNamed: 'Pomme') printNl.
  "classes nommées qui n'existent pas : sautées"
  (org classesIn: 'Premier') printNl.

  "--- category: (journalisé) et subclass:…category:"
  CodeChanges live clear.
  (CatSans category: 'Essai-Autre') name printNl.
  CatSans category printNl.
  CatSans category: 'Essai-Autre'.
  (CodeChanges live entries collect: [:e | e change label]) asArray printNl.
  CodeChanges live entries first change displayText printNl.
  CodeChanges live commandText printNl.
  (Object subclass: #CatQ instanceVariableNames: 'x' classVariableNames: '' poolDictionaries: '' category: 'Essai-Q') category printNl.
  (Changes defineCommandFor: (Smalltalk at: #CatQ)) printNl.
  CatA definitionString printNl.
  CatSans fileOutString printNl.

  "--- commandes Changes relues et appliquées (système vivant)"
  cl := ChangeList fromCommands: (Changes classifyCommand: 'CatSans' under: 'Essai-Cmd') ,
    (Changes addCategoryCommand: 'Essai-Vide') , (Changes renameCategoryCommand: 'Essai-Vide' to: 'Essai-Vide2') ,
    (Changes removeCategoryCommand: 'Essai-Vide2').
  (cl changes collect: [:x | x label]) asArray printNl.
  (cl changes collect: [:x | x kind]) asArray printNl.
  cl applyCommands printNl.
  CatSans category printNl.
  (SystemOrganization includesCategory: 'Essai-Vide2') printNl.
  cl := ChangeList fromCommands: (Changes removeCategoryCommand: 'Essai-Cmd').
  [cl applyCommands] on: DeployError do: [:e | e messageText printNl].

  "--- miroirs du système vivant"
  env := LiveEnvironment default.
  env canOrganize printNl.
  (env classNamed: 'CatA') category printNl.
  (env classNamed: 'CatA') classSide category printNl.
  (env classesInCategory: 'Essai-Cat') printNl.
  ((env categories collect: [:x | x name]) includes: 'Essai-Cat') printNl.
  (env uncategorizedClasses collect: [:x | x name]) printNl.
  (env classNamed: 'CatSans') category: 'Essai-Cat'.
  (env classesInCategory: 'Essai-Cat') printNl.
  CatSans category: 'Essai-Cmd'.

  "--- modèle : copie du système, catégorie changée, différences"
  m := ModelEnvironment fromLive.
  (m classNamed: 'CatA') category printNl.
  (m classNamed: 'Object') category printNl.
  m canOrganize printNl.
  (m classNamed: 'CatB') category: 'Essai-Modèle'.
  (m classNamed: 'CatB') category printNl.
  CatB category printNl.
  (m journal entries collect: [:e | e change label]) asArray printNl.
  (m classesInCategory: 'Essai-Modèle') printNl.
  ((m definitionTextOf: (m modelClassNamed: 'CatB')) includesSubstring: '<category: ''Essai-Modèle''>') printNl.
  cl := ChangeList from: env to: m.
  (cl changes collect: [:x | x label]) asArray printNl.
  cl gnuText printNl.
  (m renameCategory: 'Essai-Modèle' to: 'Essai-M2') name printNl.
  (m classNamed: 'CatB') category printNl.
  "appliqué au système vivant"
  (ChangeList from: env to: m) applyToLive printNl.
  CatB category printNl.
  CatB category: 'Essai-Cat'.
  "nouvelle classe du modèle : sa catégorie suit dans le changeset (une copie du système à la fois :
   le tas de 16 Mo des tests n'en tient pas deux avec le Browser)"
  cl := nil. m := nil.
  m := ModelEnvironment fromLive.
  m defineClass: 'CatNeuve' superclass: 'Object' instVarNames: #() classVarNames: #() unit: 'CatNeuve.st'.
  m classify: 'CatNeuve' under: 'Essai-Neuve'.
  (ChangeList from: env to: m) gnuText printNl.

  "--- modèle de fichiers : pragma, classe de la base, classe nouvelle sans catégorie"
  m := ModelEnvironment named: 'fichiers'.
  m base: env.
  m load: 'Object subclass: F1 [ <category: ''Fichier-Un''> x [ ^1 ] ]
CatA extend [ z [ ^0 ] ]
Object subclass: F2 [ ]
Object subclass: CatSans [ c [ ^4 ] ]' unit: 'zoo.st'.
  (m classNamed: 'F1') category printNl.
  (m classNamed: 'F2') category printNl.
  (m classNamed: 'CatA') category printNl.
  (m classNamed: 'CatSans') category printNl.
  (m categories collect: [:x | x name]) printNl.
  (m uncategorizedClasses collect: [:x | x name]) printNl.
  (m classNamed: 'F1') fileOutString printNl.
  "un fichier du noyau donne sa catégorie à une classe qui n'en a pas"
  m load: 'Object subclass: F3 [ ]' unit: '40-collection.st'.
  (m classNamed: 'F3') category printNl.
  (m removeClassNamed: 'F1').
  ((m categoryNamed: 'Fichier-Un') classNames) printNl.

  m := nil.
  "--- Browser : volet des catégories"
  typeIn := [:str | (Utf8 decode: str) do: [:ch | d handleEvent: ch]].
  s := Screen width: 140 height: 40.
  d := Desktop on: s.
  br := Browser openIn: d.
  (br catList items first) printNl.
  (br catList labels includes: 'Essai-Cat (2)') printNl.
  (br catList labels includes: '— non classées —') printNl.
  ((br catList items detect: [:e | (e isKindOf: ClassCategory) and: [e name = 'Essai-Cat']]) isKindOf: ClassCategory) printNl.
  br selectCategoryNamed: 'Essai-Cat'.
  (br classList labels) printNl.
  br categoryFilter name printNl.
  "choisir une classe d'une autre catégorie montre sa catégorie"
  br selectClass: CatSans.
  br categoryFilter name printNl.
  br current name printNl.
  (br classList labels) printNl.
  "la définition montre la catégorie"
  br selectClass: CatA.
  br categoryFilter name printNl.
  (br source text includesSubstring: '<category: ''Essai-Cat''>') printNl.
  "toutes les classes : la hiérarchie entière, la classe choisie le reste"
  br showAllClasses.
  br categoryFilter printNl.
  br current name printNl.
  (br classList labels anySatisfy: [:l | l trimSeparators = 'Object']) printNl.
  br classList selectedItem key name printNl.
  "changer la catégorie de la classe (invite) : le volet suit la classe"
  br selectCategoryNamed: 'Essai-Cat'.
  br current name printNl.
  br classifyClass.
  typeIn value: 'Essai-Navigateur'.
  d handleEvent: Key enter.
  CatA category printNl.
  br categoryFilter name printNl.
  br classList labels printNl.
  "nouvelle catégorie (invite), choisie ensuite ; vide"
  br newCategory.
  typeIn value: 'Essai-Vide'.
  d handleEvent: Key enter.
  br categoryFilter name printNl.
  br classList labels printNl.
  (br catList labels includes: 'Essai-Vide (0)') printNl.
  "nouvelle classe : la définition proposée porte la catégorie choisie"
  br newClass.
  (br source text includesSubstring: '<category: ''Essai-Vide''>') printNl.
  br source text: 'Object subclass: CatDuNavigateur [
  <category: ''Essai-Vide''>
  | v |
]'.
  br accept.
  (Smalltalk at: #CatDuNavigateur) category printNl.
  br categoryFilter name printNl.
  br classList labels printNl.
  br current name printNl.
  "modifier le pragma de la définition change la catégorie"
  br source text: 'Object subclass: CatDuNavigateur [
  <category: ''Essai-Cat''>
  | v |
]'.
  br accept.
  (Smalltalk at: #CatDuNavigateur) category printNl.
  br categoryFilter name printNl.
  "renommer la catégorie choisie"
  br renameCategory.
  typeIn value: 'Essai-Renommée'.
  d handleEvent: Key enter.
  CatB category printNl.
  br categoryFilter name printNl.
  "supprimer une catégorie : refusé si elle contient des classes, sinon après confirmation"
  br removeCategory.
  br selectCategoryNamed: 'Essai-Vide'.
  br removeCategory.
  d handleEvent: $o value.
  (SystemOrganization includesCategory: 'Essai-Vide') printNl.
  br categoryFilter printNl.
  "volet Modifications : aller à une catégorie renommée"
  o := CodeChanges live entries detect: [:e | e change kind == #category] ifNone: [nil].
  o change label printNl.
  "le Browser sur un modèle : catégories du modèle"
  m := ModelEnvironment fromLive.
  m classify: 'CatSans' under: 'Essai-DuModèle'.
  br := Browser openIn: d on: m.
  (br catList labels includes: 'Essai-DuModèle (1)') printNl.
  br selectCategoryNamed: 'Essai-DuModèle'.
  br classList labels printNl.
  CatSans category printNl.
  'fin' printNl
]
