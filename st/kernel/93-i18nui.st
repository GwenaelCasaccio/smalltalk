"Les identités des applications, actions et menus restent indépendantes de leur affichage."
Desktop extend [
  useLanguage: aSymbol [ I18n locale: aSymbol. I18n savePreferences ]
  languageChanged [
    self deferUI: [
      overlay := nil.
      opened do: [:window | (window propertyAt: #shortcutHelp) == true ifTrue: [
        window content text: self helpText. window languageChanged]].
      applications do: [:app | app post: [app languageChanged]].
      self invalidate]
  ]
]

Application extend [
  languageChanged [ windows do: [:w | w languageChanged]. desktop invalidate ]
]

Window extend [ languageChanged [ needsFull := true ] ]

LauncherApp extend [
  languageChanged [ super languageChanged. list isNil ifFalse: [self refresh] ]
]

"Les boutons ne contiennent que des libellés, contrairement aux éditeurs, titres et listes."
Button extend [
  translationKey: key [ self propertyAt: #translationKey put: key ]
  label [
    ^(self propertyAt: #translationKey)
      ifNil: [I18n ui: (label ifNil: [''])]
      ifNotNil: [:key | I18n text: key]
  ]
]
Checkbox extend [ label [ ^I18n ui: (label ifNil: ['']) ] ]

PopupMenu extend [
  "Une lettre ASCII unique par entrée anglaise ; affichée pour les collisions (Close/Commands…)."
  "gardées pour les entrées du niveau montré (même tableau) : labelOf: les demande pour chaque
   entrée dessinée, les recalculer à chaque fois rendait le dessin d'un menu quadratique (plus de
   deux milliards d'instructions pour ouvrir celui du Navigateur)"
  mnemonics [
    | kept |
    kept := self propertyAt: #mnemonics.
    (kept notNil and: [kept first == entries]) ifTrue: [^kept last].
    kept := {entries. self computeMnemonics}.
    self propertyAt: #mnemonics put: kept.
    ^kept last
  ]
  computeMnemonics [
    | used |
    used := Set new.
    ^entries collect: [:e | | ch |
      ch := e key asLowercase detect: [:c | (c between: $a and: $z) and: [(used includes: c) not]] ifNone: [
        '1234567890' detect: [:c | (used includes: c) not] ifNone: [nil]].
      ch isNil ifFalse: [used add: ch].
      ch]
  ]
  labelOf: entry [
    | label ch |
    label := (self isSubmenu: entry) ifTrue: [entry key , ' ▸'] ifFalse: [entry key].
    I18n locale = #en ifTrue: [
      ch := self mnemonics at: (entries indexOf: entry).
      ch isNil ifFalse: [label := '[' , (String with: ch) , '] ' , label]].
    ^label
  ]
]

Eval [
  #(
    #(quit 'Quitter' 'Quit')
    #(quitApp 'Quitter l''application' 'Quit application')
    #(close 'Fermer la fenêtre' 'Close window')
    #(cut 'Couper' 'Cut') #(copy 'Copier' 'Copy') #(paste 'Coller' 'Paste')
    #(selectAll 'Tout sélectionner' 'Select all') #(undo 'Annuler' 'Undo') #(redo 'Rétablir' 'Redo')
    #(run 'Exécution' 'Run') #(view 'Affichage' 'View') #(tools 'Outils' 'Tools')
    #(desktop 'Bureau' 'Desktop') #(development 'Développement' 'Development')
    #(data 'Données' 'Data') #(network 'Réseau' 'Network') #(system 'Système' 'System')
    #(containers 'Conteneurs' 'Containers') #(organization 'Organisation' 'Organization')
    #(launcher 'Lanceur' 'Launcher') #(launch 'Lancer' 'Launch')
    #(launchMenu 'Lanceur… (Alt-L)' 'Launcher… (Alt-L)')
    #(languageMenu 'Interface / langue' 'Language')
    #(windows 'Fenêtres' 'Windows') #(tiling 'Pavage (F2)' 'Tile windows (F2)')
    #(floating 'Fenêtres flottantes (F2)' 'Floating windows (F2)')
    #(closeMenu 'Fermer la fenêtre (F4)' 'Close window (F4)')
    #(commands 'Commandes' 'Commands') #(commandsMenu 'Commandes… (Alt-X)' 'Commands… (Alt-X)')
    #(helpMenu 'Aide (F1)' 'Help (F1)') #(quitMenu 'Quitter (Ctrl-Q)' 'Quit (Ctrl-Q)')
    #(floatingStatus ' flottant ' ' floating ') #(tilingStatus ' pavage ' ' tiled ')
    #(footer ' F1 aide  F9 menus  F10 ≡  Alt-L lanceur  Ctrl-Q quitter' ' F1 help  F9 menus  F10 ≡  Alt-L launcher  Ctrl-Q quit')
    #(helpNavigation 'Tab / Maj-Tab, F6 / Maj-F6 : vue suivante   clic droit : menu contextuel' 'Tab / Shift-Tab, F6 / Shift-F6: next view   right click: context menu')
    #(helpDesktop 'Bureau :' 'Desktop:')
    #(nextWindow 'Fenêtre suivante' 'Next window') #(previousWindow 'Fenêtre précédente' 'Previous window')
    #(mainMenu 'Menu principal' 'Main menu') #(appMenus 'Menus de l''application' 'Application menus')
    #(rotate 'Tourner la découpe' 'Rotate split') #(layout 'Flottant / pavage' 'Floating / tiled')
    #(browser 'Navigateur de classes' 'Class browser') #(inspector 'Inspecteur' 'Inspector')
    #(debugger 'Débogueur' 'Debugger') #(methods 'Liste de méthodes' 'Method list')
    #(history 'Historique des évaluations' 'Evaluation history') #(editor 'Editeur de texte' 'Text editor')
    #(fileReader 'Lecteur de fichier' 'File reader') #(database 'Objets (base)' 'Objects (database)')
    #(vats 'Vats légers' 'Lightweight vats') #(worldInspector 'Inspecteur de conteneur' 'Container inspector')
    #(tests 'Recette (tests)' 'Test runner') #(changes 'Changements' 'Changes')
    #(gallery 'Galerie des composants' 'Widget gallery') #(outlines 'Plans' 'Outlines')
    #(chat 'Discussion' 'Chat') #(profile 'Profil' 'Profile')
    #(lispDebugger 'Débogueur Lisp' 'Lisp debugger') #(lispSessions 'Mise au point Lisp' 'Lisp debugging')
    #(save 'Enregistrer' 'Save') #(saveAs 'Enregistrer sous…' 'Save as…')
    #(open 'Ouvrir' 'Open') #(refresh 'Actualiser' 'Refresh') #(delete 'Supprimer' 'Delete')
    #(search 'Rechercher' 'Search') #(find 'Chercher' 'Find')
    #(debug 'Déboguer' 'Debug') #(interrupt 'Interrompre' 'Interrupt')
    #(variables 'Volet des variables' 'Variables pane') #(historyPane 'Volet de l''historique' 'History pane')
    #(browseClass 'Navigateur de la classe' 'Browse class') #(accept 'Valider' 'Accept')
    #(yes 'Oui' 'Yes') #(no 'Non' 'No') #(cancel 'Annuler (Esc)' 'Cancel (Esc)')
    #(object 'Objet' 'Object') #(method 'Méthode' 'Method') #(model 'Modèle' 'Model')
    #(historyMenu 'Historique' 'History') #(cleanup 'Nettoyage' 'Cleanup')
    #(changesMenu 'Modifications' 'Changes') #(results 'Résultats' 'Results')
    #(container 'Conteneur' 'Container') #(databaseMenu 'Base' 'Database')
    #(views 'Vues' 'Views') #(tasks 'Tâches' 'Tasks') #(bases 'Bases' 'Databases')
    #(node 'Nœud' 'Node') #(function 'Fonction' 'Function') #(demo 'Démo' 'Demo')
    #(new 'Nouveau' 'New') #(openDialog 'Ouvrir…' 'Open…') #(findDialog 'Rechercher…' 'Find…')
    #(next 'Suivant' 'Next') #(replace 'Remplacer…' 'Replace…') #(goToLine 'Aller à la ligne…' 'Go to line…')
    #(nextMatch 'Occurrence suivante' 'Next occurrence') #(allMatches 'Un curseur par occurrence' 'Cursor per occurrence')
    #(lineNumbers 'Numéros de ligne' 'Line numbers') #(debugFile 'Déboguer ce fichier Lisp' 'Debug this Lisp file')
    #(clear 'Effacer' 'Clear') #(clearOutput 'Effacer la sortie' 'Clear output')
    #(keepHistory 'Garder l''historique' 'Keep history') #(private 'Ne rien garder de cette fenêtre' 'Keep nothing from this window')
    #(allHistory 'Historique de toutes les sessions' 'History of all sessions')
    #(variableTypes 'Variables (types)' 'Variables (types)') #(field 'Inspecter le champ' 'Inspect field')
    #(back 'Revenir' 'Back') #(reread 'Relire' 'Reload') #(inferred 'Types inférés des variables' 'Inferred variable types')
    #(browseObject 'Navigateur sur la classe' 'Browse class of object') #(compile 'Compiler' 'Compile')
    #(compileSource 'Compiler la source' 'Compile source') #(acceptSource 'Accepter' 'Accept')
    #(newMethod 'Nouvelle méthode' 'New method') #(newClass 'Nouvelle classe' 'New class')
    #(removeMethod 'Supprimer la méthode' 'Remove method') #(removeClass 'Supprimer la classe…' 'Remove class…')
    #(fileOut 'Enregistrer la classe (fileOut)' 'Export class (fileOut)')
    #(classTests 'Lancer les tests de la classe' 'Run class tests')
    #(sendersWindow 'Senders (fenêtre)' 'Senders (window)') #(implementorsWindow 'Implementors (fenêtre)' 'Implementors (window)')
    #(verifyModel 'Vérifier le modèle' 'Verify model') #(differences 'Différences avec le système vivant' 'Differences from live system')
    #(bootstrap 'Bootstrap (écrire et essayer)…' 'Bootstrap (write and try)…')
    #(modelCopy 'Copie du système (modèle)' 'System copy (model)') #(openChangeset 'Ouvrir un changeset…' 'Open changeset…')
    #(classTypes 'Vérifier les types de la classe' 'Check class types') #(modelTypes 'Vérifier les types du modèle' 'Check model types')
    #(acceptTypes 'Accepter les types inférés' 'Accept inferred types') #(typePragmas 'Montrer les pragmas de types' 'Show type pragmas')
    #(hideAll 'Tout masquer' 'Hide all') #(goToChange 'Aller à la modification' 'Go to change')
    #(difference 'Différence' 'Difference') #(exportChanges 'Enregistrer en changeset…' 'Export changeset…')
    #(clearChanges 'Vider le journal…' 'Clear change log…') #(browserHelp 'Aide du navigateur' 'Browser help')
    #(stepInto 'Entrer (pas à pas)' 'Step into') #(stepOver 'Passer' 'Step over') #(stepOut 'Sortir du cadre' 'Step out')
    #(runToCursor 'Jusqu''au curseur' 'Run to cursor') #(proceed 'Continuer' 'Proceed') #(restartFrame 'Redémarrer le cadre' 'Restart frame')
    #(abandon 'Abandonner' 'Abandon') #(evaluateFrame 'Évaluer dans le cadre…' 'Evaluate in frame…')
    #(inspectResult 'Inspecter le résultat' 'Inspect result') #(inspectException 'Inspecter l''exception' 'Inspect exception')
    #(reload 'Recharger' 'Reload') #(verify 'Vérifier' 'Verify') #(statistics 'Statistiques' 'Statistics')
    #(compact 'Compacter…' 'Compact…') #(backup 'Sauvegarder…' 'Back up…') #(inspectRoot 'Inspecter la racine' 'Inspect root')
    #(evaluate 'Évaluer' 'Evaluate') #(evaluateVat 'Évaluer dans le vat' 'Evaluate in vat')
    #(newWorld 'Nouveau conteneur…' 'New container…') #(inspectValue 'Inspecter la valeur' 'Inspect value')
    #(inspectExpression 'Inspecter une expression…' 'Inspect expression…') #(errorDetails 'Détails de l''erreur' 'Error details')
    #(browserShort 'Navigateur' 'Browser') #(limits 'Limites…' 'Limits…') #(priority 'Priorité…' 'Priority…')
    #(loadFile 'Charger un fichier…' 'Load file…') #(reset 'Remettre à zéro…' 'Reset…') #(destroy 'Détruire…' 'Destroy…')
    #(interruptAll 'Interrompre tout' 'Interrupt all') #(chooseBlock 'Choisir un bloc' 'Choose block')
    #(clearBlocks 'Effacer (les blocs terminés)' 'Clear finished blocks')
    #(foldAll 'Tout replier' 'Collapse all') #(unfoldAll 'Tout déplier' 'Expand all') #(blocks 'Blocs' 'Blocks')
    #(openWorkspace 'Ouvrir dans un Workspace' 'Open in Workspace')
    #(insertWorkspace 'Insérer dans le dernier Workspace' 'Insert in last Workspace')
    #(renameSession 'Renommer la session…' 'Rename session…') #(pinSession 'Épingler la session' 'Pin session')
    #(erase 'Effacer…' 'Clear…') #(purgeSessions 'Purger les sessions anciennes…' 'Purge old sessions…')
    #(compactHistory 'Compacter la base' 'Compact database') #(clearAll 'Tout effacer…' 'Clear all…')
    #(quitSelected 'Quitter l''application choisie' 'Quit selected application')
    #(return 'Retour' 'Back') #(callers 'Appelants' 'Callers') #(callees 'Appelés' 'Callees')
    #(references 'Références' 'References') #(inlined 'Inlinée dans' 'Inlined into')
    #(sourceDisassembly 'Source / désassemblage' 'Source / disassembly') #(trace 'Tracer / ne plus tracer' 'Toggle tracing')
    #(goToFunction 'Aller à une fonction…' 'Go to function…') #(lispStack 'Pile Lisp' 'Lisp stack')
    #(backMenu '‹ Retour' '‹ Back') #(newVat 'Nouveau vat léger…' 'New lightweight vat…')
    #(instantiateModule 'Instancier un module (fichier)…' 'Instantiate module (file)…')
    #(browseView 'Navigateur sur sa vue' 'Browse its view') #(inspectVat 'Inspecter le vat' 'Inspect vat')
    #(stopVat 'Arrêter le vat…' 'Stop vat…') #(restart 'Redémarrer' 'Restart')
    #(newLispVm 'Nouvelle session (VM imbriquée)…' 'New session (nested VM)…')
    #(newLispProcess 'Nouvelle session (processus)…' 'New session (process)…')
    #(closeSession 'Fermer la session' 'Close session') #(forgetSession 'Oublier la session' 'Forget session')
    #(treeFunctions 'Arbre / fonctions' 'Tree / functions')
    #(profileSort 'Trier par coût propre / cumulé' 'Sort by self / cumulative cost')
    #(writeCallgrind 'Écrire en callgrind…' 'Write callgrind…') #(openCallgrind 'Ouvrir dans KCachegrind' 'Open in KCachegrind')
    #(clearLog 'Effacer le journal' 'Clear log') #(message 'Message…' 'Message…')
    #(question 'Question…' 'Question…') #(form 'Formulaire…' 'Form…') #(progress 'Progression…' 'Progress…')
    #(allChanges 'Tout le changeset' 'Whole changeset') #(saveChangeset 'Enregistrer le changeset…' 'Save changeset…')
    #(applyChangeset 'Appliquer au système vivant…' 'Apply to live system…')
    #(nextState 'État suivant' 'Next state') #(openTask 'Ouvrir la tâche' 'Open task')
    #(shownBases 'Bases montrées…' 'Shown databases…') #(allBases 'Toutes les bases' 'All databases')
    #(chatServer 'Forum (serveur de discussion)' 'Forum (chat server)')
  ) do: [:t | I18n register: ('ui.' , t first asString) asSymbol english: (t at: 3) french: (t at: 2)].
  I18n registerMessage: #'dialog.cancel' english: 'Cancel' french: 'Annuler'.
  I18n onChange: [Desktop current isNil ifFalse: [Desktop current languageChanged]]
]

"libellés du bureau des maquettes (épique #358) : menus Évaluer et Fenêtre, zone d'état"
Eval [
  #(
    #(doIt 'Faire' 'Do it') #(printIt 'Afficher' 'Print it') #(inspectIt 'Inspecter' 'Inspect it')
    #(profileIt 'Profiler' 'Profile it') #(windowMenu 'Fenêtre' 'Window') #(tileMenu 'Paver (F2)' 'Tile (F2)')
    #(fullScreenMenu 'Plein écran (F3)' 'Full screen (F3)') #(nextWindowMenu 'Fenêtre suivante (F8)' 'Next window (F8)')
    #(tearOff '» Détacher' '» Tear off') #(minimizeMenu 'Réduire en tuile' 'Minimize to tile') #(x11Windows 'Applications X11' 'X11 applications') #(x11Workspaces 'Espaces de travail' 'Workspaces') #(detachMenu 'Détacher en fenêtre du système' 'Detach to a system window') #(keepMenu 'Garder dans le bureau' 'Keep in the desktop') #(infoMenu 'Infos' 'Info') #(hideMenu 'Cacher' 'Hide') #(newWindowMenu 'Nouvelle fenêtre' 'New window') #(hostVat 'hôte' 'host') #(memory 'Mém' 'Mem') #(processes ' processus' ' processes')
  ) do: [:t | I18n register: ('ui.' , t first asString) asSymbol english: (t at: 3) french: (t at: 2)]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Button Checkbox Desktop I18n LauncherApp PopupMenu Set String Window"
