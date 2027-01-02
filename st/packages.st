"Paquets du noyau (épique #203, étape 1) : chaque unité de st/kernel dans un paquet, et pour chaque
 paquet les paquets qu'il requiert au chargement (superclasses, extensions, Eval, valeurs initiales).
 Lu sans exécution par KernelPackages (un tableau littéral, rien n'est évalué) ; vérifié par
 tests/sunit/kernelpackages.st. Un paquet « X-outils » réunit les outils du bureau d'une fonctionnalité.
 Forme : #(nom description #(requis…) #(unités…))"
#(
  #('Noyau' 'objets, nombres, collections, texte, flux, processus, exceptions, réflexion, unités et domaines'
    #()
    #('10-object' '30-number' '40-collection' '41-pcollections' '50-string' '60-stream' '70-process' '80-exception'
      '81-atomic' '81-interrupt' '81-lowspace' '81-objectmirror' '81-proxy' '81-proxypatterns' '81-weak' '82-categories'
      '82-classhash' '82-domainlocal' '82-inventory' '82-ports' '82-reflect' '82-units' '82-unitspackages' '82-unitsrecipe' '83-delay' '86-date'
      '86-datetime'))
  #('Données' 'registre de données et Wire'
    #('Noyau')
    #('82-datareg' '88-wire'))
  #('Code' 'changements, historique des classes, composition, modèles'
    #('Noyau')
    #('83-changes' '83-composite' '89-classhistory' '89-classmigrate' '93-mirror' '93-model' '93-modelboot'))
  #('Langages' 'grammaires PEG à la OMeta, expressions régulières, syntaxes'
    #('Noyau')
    #('83-grammar' '83-grammarmeta' '84-regex' '84-syntaxes'))
  #('Compilateur' 'compilateur Smalltalk, optimiseur adaptatif, Smalltalk système et runtime'
    #('Langages' 'Noyau')
    #('84-stast' '84-stcache' '84-stcompiler' '84-stloader' '84-stparser' '84-stscanner' '85-optimizer' '85-optimizerssa' '99-lisp' '99-lispprobes'
      '99-runtimeinvariants' '99-runtimeupdate' '99-xkernelobject' '99-xsystem' '99-xsystemcompile' '99-xsystemfacts'
      '99-xsystemtypes' '99-xsystemzruntime' '99-xsystemzupdate'))
  #('Types' 'typage structurel graduel'
    #('Langages' 'Noyau')
    #('84-types' '84-typesboundary' '84-typesenv' '84-typeskernel' '84-typeskernelfacts' '84-typesprims' '84-typesvalues'
      '84-typesvaluesbuild' '84-typesvaluesdecode' '84-typesvaluesgen'
      '84-typesvaluesfacet' '84-typesvaluesschema' '84-typesvaluesmatch'
      '84-typesvaluesrefined' '84-typesvaluesform' '84-typesvaluesprovider' '84-typesvaluesstorage'
      '84-typesverify' '84-typeszfacts' '84-typeszinit' '94-typescontracts' '94-typesrefactor' '94-typesspeculation'
      '99-xtypesextracted'))
  #('Système' 'fichiers, plateforme, images, programmes, FFI, RPC'
    #('Compilateur' 'Noyau')
    #('85-files' '86-files2' '86-iojob' '86-iojobs' '86-iomanager' '86-trash' '86-filekinds' '86-archives' '88-ffi' '88-image' '88-imageheap' '88-imageverify' '88-imagezcommand'
      '88-imagezmigrate' '88-imagezrecompile' '88-imagezsemantic' '88-imagezsnapshot' '88-imagezzbuild' '88-jobs' '88-open' '88-platform'
      '88-rpc' '88-rpcprims'))
  #('Shell' 'shell et commandes'
    #('Langages' 'Noyau' 'Système')
    #('87-alias' '89-grep' '95-shell' '95-shellcmd' '95-shellcomplete' '96-display' '96-shellactions' '97-pipe'))
  #('Terminal' 'terminal'
    #('Noyau')
    #('90-terminal'))
  #('Conteneurs' 'VM enfants et conteneurs'
    #('Compilateur' 'Noyau')
    #('88-vmworld' '88-vmworldparallel' '88-vmworldshared' '99-world'))
  #('Vats' 'vats et vats légers, domaines'
    #('Conteneurs' 'Noyau')
    #('88-vat' '88-vatmodule' '88-vatprocess' '88-vatpublish' '89-domain' '89-vatlink' '89-vatmembrane'))
  #('Bureau' 'bureau, écran, widgets, pixels, applications'
    #('Compilateur' 'Noyau' 'Système' 'Terminal' 'Vats')
    #('88-clipboard' '88-i18n' '89-views' '91-display' '91-fonts' '91-icons' '91-keys' '91-pixels' '91-raster'
      '91-screen' '91-theme' '91-widgetlook' '92-widgets' '92-wlayout' '92-wmsg' '92-wparts' '92-wxdata' '92-wyinputs' '92-wynav' '92-wypanels' '92-wyviews' '92-wzdrag' '92-wzfocus' '93-desktop'
      '93-desktopapps' '93-desktopmonolithe' '93-desktopnative' '93-desktopvat' '93-dialogs' '93-dialogswizard' '93-filedialog' '93-i18nui'
      '93-remoteapp' '94-iojobstool' '99-zzwarmup'))
  #('Outils' 'navigateur, workspace, inspecteur, débogueur, éditeur, profileur'
    #('Bureau' 'Noyau' 'Système')
    #('87-profile' '89-evalhistory' '94-browser' '94-filemanager' '94-filewatcher' '94-shelltool' '94-tools' '95-codenav' '95-evalhistorytool'
      '95-profiletool' '98-editor' '99-debugger'))
  #('Réseau' 'sockets, TLS and the TCP/IP stack in Smalltalk'
    #('Noyau')
    #('88-net' '88-netip' '88-nettcp' '88-tls'))
  #('X11' 'X11 client protocol, simulated X server and transcripts'
    #('Bureau' 'Noyau' 'Réseau' 'Système')
    #('88-x11' '88-x11server'))
  #('Wayland' 'Wayland wire protocol, interface tables from the protocol XML, simulated peers and transcripts'
    #('Noyau' 'Réseau' 'Système')
    #('88-wayland' '88-waylandprotocols' '88-waylandsim'))
  #('Window manager' 'window manager for native X applications'
    #('Bureau' 'Noyau' 'X11')
    #('95-wm' '95-wmdisplay' '95-wmframe' '95-wmmove' '95-wmnet' '95-wmpanel' '95-wmpolicy' '95-wmpopup' '95-wmtile'))
  #('Wayland compositor' 'Wayland compositor: surfaces, shared-memory buffers, composition, shell, seat'
    #('Bureau' 'Noyau' 'Réseau' 'Wayland' 'Window manager')
    #('95-wlserver' '95-wlshell' '95-wlznested' '95-wlzseat' '95-wlzclipboard' '95-wlzdisplay' '95-wlzsession' '95-xwayland'))
  #('Base objet' 'base objet transactionnelle et serveur'
    #('Noyau' 'Réseau' 'Système')
    #('89-db' '89-dbbase' '89-dbcode' '89-dbconcur' '89-dbgc' '89-dbgem' '89-dbindex' '89-dblog' '89-dbquery'
      '89-dbstone' '89-dbstoneha' '89-dbstonesec' '89-dbtools' '89-dbtree' '89-dbweb'))
  #('Répliques' 'VM répliquées à la Croquet'
    #('Conteneurs' 'Données')
    #('89-reflector' '89-replica' '89-replicarecord' '89-replicasession'))
  #('Distribution' 'nœuds à la Erlang'
    #('Noyau')
    #('89-captrace' '89-netwatch' '89-vatnode'))
  #('Texte' 'tampons de texte et tables de morceaux'
    #('Noyau')
    #('91-textbuffer' '96-piecetable'))
  #('Code-outils' 'outils du bureau : changements, historique des classes, composition, modèles'
    #('Bureau' 'Code' 'Noyau' 'Outils' 'Système')
    #('93-modeldiff' '93-modelpush' '93-modeltext' '94-classversions'))
  #('Répliques-outils' 'outils du bureau : VM répliquées à la Croquet'
    #('Bureau')
    #('93-sharedscreen' '93-sharedworkspace' '99-reflectortool' '99-sessionmonitor' '99-sharedsession' '99-timetravel'))
  #('Types-outils' 'outils du bureau : typage structurel graduel'
    #('Code-outils' 'Outils' 'Système' 'Types')
    #('94-typestools' '94-typestoolstats'))
  #('Texte-outils' 'outils du bureau : tampons de texte et tables de morceaux'
    #('Bureau' 'Système')
    #('96-filetext'))
  #('Shell-outils' 'outils du bureau : shell et commandes'
    #('Noyau' 'Système' 'Texte-outils')
    #('97-textcmds'))
  #('Agenda' 'agenda et calendriers'
    #('Noyau')
    #('99-calendar' '99-calendarics' '99-planner'))
  #('Plans' 'plans (outline)'
    #('Noyau')
    #('99-outline' '99-outlinebase' '99-outlinedsl' '99-outlineedit' '99-outlinesandbox'))
  #('Plans-outils' 'outils du bureau : plans (outline)'
    #('Bureau' 'Plans' 'Répliques-outils' 'Système')
    #('99-outlinetool' '99-outlineviews' '99-outlinewidgets' '99-outlinexport' '99-outlinezshared'))
  #('Agenda-outils' 'outils du bureau : agenda et calendriers'
    #('Bureau' 'Plans-outils' 'Répliques-outils')
    #('99-calendarshared' '99-plannertool' '99-plannerview'))
  #('Discussion' 'discussion'
    #('Noyau')
    #('99-chat' '99-chatclient'))
  #('Discussion-outils' 'outils du bureau : discussion'
    #('Bureau' 'Répliques-outils' 'Système')
    #('99-chatserver' '99-chatshared' '99-chattool'))
  #('Base objet-outils' 'outils du bureau : base objet transactionnelle et serveur'
    #('Bureau')
    #('99-dbtool'))
  #('Présentations' 'présentations'
    #('Noyau')
    #('99-deck' '99-deckexport'))
  #('Tableur' 'tableur'
    #('Noyau')
    #('99-sheet' '99-sheetfile' '99-sheetscript'))
  #('Tableur-outils' 'outils du bureau : tableur'
    #('Bureau' 'Système' 'Tableur')
    #('99-sheetchart' '99-sheettool'))
  #('Hôtel de Ville' 'jeu de gestion politique d''une commune : moteur déterministe, modèle, événements'
    #('Noyau' 'Types')
    #('99-cityhall' '99-cityhallevents' '99-cityhallinfo' '99-cityhallmod' '99-cityhallmodel' '99-cityhallnation' '99-cityhallorg' '99-cityhallpolitics' '99-cityhalltown' '99-cityhalltowntable' '99-cityhalltowneconomy' '99-cityhalltownlarge' '99-cityhalltownmetro' '99-cityhalltownwar' '99-cityhalltownworld' '99-cityhalltownzgen'))
  #('Hôtel de Ville-outils' 'outils du bureau : Hôtel de Ville'
    #('Agenda' 'Bureau' 'Conteneurs' 'Distribution' 'Hôtel de Ville' 'Llm' 'Plans-outils' 'Réseau' 'Répliques' 'Répliques-outils' 'Tableur-outils' 'Types' 'Vats' 'Vectoriel')
    #('99-cityhalladviser' '99-cityhallart' '99-cityhalldraw' '99-cityhallui' '99-cityhallview' '99-cityhallzbalance' '99-cityhallzonline'))
  #('Llm' 'language model behind a local command (the Claude CLI): requests, cache, journal'
    #('Base objet' 'Noyau' 'Système' 'Types')
    #('89-llm'))
  #('Vectoriel' 'vector drawings: scenes, SVG, raster, Braille console, native view'
    #('Bureau' 'Noyau')
    #('93-vector' '93-vectorfigure'))
  #('Présentations-outils' 'outils du bureau : présentations'
    #('Bureau' 'Plans' 'Plans-outils' 'Présentations' 'Répliques-outils' 'Système' 'Tableur' 'Tableur-outils')
    #('99-deckshared' '99-decktool' '99-deckview' '99-slideobjects'))
  #('Conteneurs-outils' 'outils du bureau : VM enfants, conteneurs et constructeur d''images'
    #('Bureau' 'Code' 'Conteneurs' 'Outils' 'Système')
    #('99-domaintool' '99-multicoretool' '99-recipetool' '99-worldtool'))
  #('Compilateur-outils' 'outils du bureau : compilateur Smalltalk, optimiseur adaptatif, Smalltalk système et runtime'
    #('Bureau' 'Compilateur' 'Noyau')
    #('99-lispbrowser' '99-optimizertool' '99-xsystemztools'))
  #('Distribution-outils' 'outils du bureau : nœuds à la Erlang'
    #('Bureau')
    #('99-captracetool' '99-nodemap' '99-nodetool' '99-peerworkspace' '99-supervisortool'))
  #('Vats-outils' 'outils du bureau : vats et vats légers, domaines'
    #('Bureau' 'Code')
    #('99-vattool'))
  #('Tests' 'framework de tests'
    #('Langages' 'Noyau' 'Système')
    #('99-xunit' '99-xunitexpect' '99-xunitgherkin' '99-xunitmock' '99-xunitrun' '99-xunitsteps' '99-xunitstepslib'
      '99-xunitstub' '99-zfuzz'))
  #('Tutoriels' 'tutoriels, assistant, galerie'
    #('Noyau' 'Plans' 'Système' 'Tests' 'Types')
    #('99-xtutorial' '99-ztutorials2-collections' '99-ztutorials3-language' '99-ztutorials4-tools'
      '99-ztutorials6-reference' '99-ztutorials7-reflanguage'
      '99-ztutorials8-refcollections'))
  #('Tutoriels-outils' 'outils du bureau : tutoriels, assistant, galerie'
    #('Agenda' 'Base objet' 'Bureau' 'Code' 'Conteneurs' 'Distribution' 'Noyau' 'Outils' 'Présentations' 'Répliques' 'Système' 'Tableur' 'Tutoriels' 'Vats')
    #('99-xtutorialtools' '99-zassistant' '99-zgallery' '99-ztutorials' '99-ztutorials5-system'
      '99-ztutorials9-apps' '99-ztutorials9-system'))
  #('Tests-outils' 'outils du bureau : framework de tests'
    #('Bureau' 'Outils')
    #('99-xunittool'))
)
