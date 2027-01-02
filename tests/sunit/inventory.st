"Cliquet du plan « sans globales, primitives explicites » (docs/journal/explicite.md) : les comptes
 de l'inventaire du noyau ne peuvent que baisser. Quand une étape en fait baisser un, resserrer la
 borne ici (jamais l'élargir sans une raison écrite dans le journal)."
TestCase subclass: InventoryTest [
  "déclarée avant les méthodes qui la nomment (sinon le nom serait une globale créée en silence)"
  Inventory := nil.
  InventoryTest class >> defaultTimeoutMs [ ^120000 ]
  InventoryTest class >> inventory [ ^Inventory ifNil: [Inventory := BindingInventory on: (BindingInventory kernelClasses reject: [:c | c == self])] ]
  inv [ ^self class inventory ]
  "bornes : compte -> maximum. #stateClassVariables 20 -> 21 (2026-12-10) : le cache unique du rendu
   en pixels (Color caches, un PixelCache ; journal ihm-native.md, étape 1). #serviceMethods 759 ->
   760 (2026-12-10) : Fonts class >> resource:, lecture des polices embarquées par Fs (étape 3) ;
   760 -> 761 : DisplaySession class >> open:, qui cherche et lance l'assistant d'affichage (étape 5) ;
   761 -> 765 : Platform >> readPreference: et writePreference:with: (fichiers de préférences
   communs, I18n les prend aussi), UiSettings class >> load et UiSettings >> save (étape 6) ;
   765 -> 767 : NativePlatform >> displayTransport: (l'assistant, qui quitte DisplaySession class >>
   open:) et WebPlatform >> displayTransport: (la socket réservée de la page, étape 10) ; 767 -> 768
   (2026-12-12) : Node >> connect:options:, la connexion d'un nœud à un autre (Socket ; journal
   distribution.md, étape 2). primitiveMethods 310 -> 311 (2026-12-13) : CompiledMethod >>
   sendProfile, primitive d'introspection (profil des envois du JIT des méthodes, épique du JIT
   adaptatif, étape 1 ; l'épique doit en retirer d'autres, étape 9) ; 311 -> 313 : StructureMirror >>
   linkOptimized:for:dependencies: et CompiledMethod >> optimizedVersion (méthodes optimisées, étape 2) ;
   313 -> 314 : StructureMirror >> deoptimize:above:frames: (désoptimisation, étape 4) ; #serviceMethods
   768 -> 769 : Optimizer class >> mirror, qui nomme le miroir racine pour l'optimiseur et la
   désoptimisation ; 314 -> 315 : StructureMirror >> optimizerControl: (file des méthodes chaudes, étape 5) ;
   #stateClassVariables 21 -> 22 : Optimizer State, le processus unique de l'optimiseur et ses comptes ;
   22 -> 20 (mandataires, étape 7) : un objet sans aucun champ est constant (sentinelles Dictionary
   Empty et DbOidTable Absent, gestionnaires uniques MockHandler et DbStubHandler) ;
   #serviceMethods 769 -> 771 (2026-12-14) : ImageFile class >> files (le seul accès aux fichiers des
   images préservées) et ImageFile class >> currentHeader (Platform : plateforme notée dans l'en-tête)
   (migration des images, étape 1 ; journal migration-image.md) ; 771 -> 772 : ImageWriter >> processor
   (l'écriture d'une image se fait à la priorité la plus haute, étape 2) ; 772 -> 773 : ImageLoader class
   >> installed:, qui compile le texte à évaluer dans le monde d'une image importée (étape 3) ;
   #writtenClassVariables 200 -> 201 : ImageContract Current, la description du runtime analysée une
   fois (partagée : le texte ne change pas pendant une session ; étape 3) ; #primitiveMethods 315 -> 316 :
   ImageLoader >> primInstall:roots:weak:source:, l'import d'une image préservée par le runtime (prim 360,
   genre 10 ; étape 3) ; #writtenClassVariables 201 -> 202 : ImageDeferred Actions, les migrations
   différées d'une image, faites au premier démarrage avec leur suivi (étape 7) ; #serviceMethods
   773 -> 774 : ImageCommand class >> cliRun:, le rapport de la commande `st image …` sur le Transcript
   (étape 8) ; #writtenClassVariables 202 -> 203 : ImageSnapshotStore Current, le snapshot dont vient
   le système en cours (parent du snapshot suivant, partagée ; étape 9) ; #serviceMethods 774 -> 775
   (2026-12-15) : CellPainter >> formColumns:rows:, un compactage du tas quand l'image de l'écran
   plein écran n'a pas de bloc d'un seul tenant (le bureau natif s'arrêtait) ; #writtenClassVariables
   203 -> 204 (2026-12-15) : RuntimeProbe State, les sondes posées dans le runtime et ce qui a été lu de
   leur tampon (partagée : un seul runtime ; runtime vivant, piste 5) ; #serviceMethods 775 -> 778
   (2026-12-15) : Sheet class >> compileFormula:view: (Compiler : la compilation des formules du
   tableur), Sheet >> globalBinding: (StCompiler : la liaison d'une globale nommée par une formule) et
   Sheet >> startWatchdog (Processor : la limite de temps d'une formule) ; 778 -> 779 : SheetTool >> fs,
   le seul accès aux fichiers du Tableur (ouvrir, enregistrer, CSV) ; épique #168 ; 779 -> 781 :
   DeckTool >> fs (fichiers .deck) et SlideRenderer >> resultOf: (Compiler : le code « live » d'une
   présentation de confiance) ; 781 -> 782 : DeckTool >> askBroadcast (Platform : l'adresse du
   réflecteur proposée pour diffuser) ; épique #190 ; 782 -> 784 (2026-12-16) : DateTime class >>
   wallClock (seul accès à l'heure murale des heures et instants) et EventCalendar class >> fs (seul
   accès aux fichiers des calendriers) ; 784 -> 785 : AgendaTool >> askShare: (Platform : l'adresse
   du réflecteur proposée pour partager un calendrier) ; agenda, épique #202 ; 785 -> 786 : TypeStats class >> allClasses
   (Smalltalk : les classes mesurées par le typage, épique #214) ; 786 -> 789 : TypecheckCommand
   class >> cliRun: (Transcript : la sortie de st typecheck), fs (Fs : la ligne de base) et TypeCheckRun
   class >> evaluateParts:with: (VmWorld : vérification répartie dans des VM enfants), épique #214 ;
   789 -> 790 : TypeFacts>>verifyLive (Smalltalk gc : faits vérifiés contre les objets vivants, épique
   #214, étape 2). #writtenClassVariables 204 -> 205 : Optimizer TypeHints (déclarée partagée : les
   types comme points de départ de l'optimiseur, épique #214, étape 8) ; 205 -> 206 (2026-12-16) :
   SubclassIndex Cache (déclarée partagée, gardée pour l'hôte seulement), index des sous-classes refait
   quand Smalltalk classGeneration change : Behavior>>subclasses balayait toutes les classes à chaque
   appel (3,2 millions d'instructions par version de l'optimiseur : OptProof, épique #258) ;
   #serviceMethods 790 -> 791 (2026-12-17) : DbPageStore >> fs, le seul accès aux fichiers de l'index
   des versions sur disque (base objet serveur, épique #283, étape 1) ; 791 -> 792 (2026-12-17) :
   DbLog >> holdLock, le verrou du journal tenu pendant un bail du coordinateur des commits (étape 2) ;
   #primitiveMethods 316 -> 319 (2026-12-17) : Wire class >> encode:tag:, decode:from: et encodeValues:,
   les primitives wireEncode et wireDecode existantes (aucune nouvelle) appelées avec un caractère de
   tête, un décalage, sans repli : messages des vats sans concaténation ni copie, tableaux de valeurs
   en octets Wire (multicœur, épique #224, étape 2) ; #primitiveMethods 319 -> 322 (2026-12-17) :
   Proxy class >> primTarget:handler:, handlerOf: et ProxyHandler >> targetOf:, les primitives des
   mandataires (épique #259, étape 1 : la classe interceptante ne peut être faite que par le runtime) ;
   322 -> 323 : ProxyHandler >> identityHashOf:, la primitive objectIdentityHash existante appelée
   avec un argument (étape 2 : le hachage d'identité propre d'un mandataire) ; 323 -> 327 :
   LiveObjectMirror >> primClassOf:, primBasicSizeOf:, primBasicAt:of:, primInstVarAt:of:, les
   primitives existantes objectClass, objectBasicSize, objectBasicAt et objectInstVarAt avec l'objet
   en argument (étape 4 : un miroir ne déclenche pas le mandataire qu'il regarde) ; #serviceMethods 792 -> 795 (2026-12-17) : les gems
   de la base objet serveur (épique #283, étape 3) : DbGem class >> blockFrom: (Compiler : la requête
   compilée dans la gem), share (Smalltalk shareHeap : le modèle de gem en segment commun),
   DbGemPool >> setStone:warm:size: (VmWorld fromTemplate : le modèle de gem) ; #writtenClassVariables
   206 -> 207 : DbGem Current (déclarée partagée), la gem de la VM (une par VM enfant) ; #serviceMethods
   795 -> 797 (étape 5, index et requêtes) : ObjectDB >> existingSession (Processor : la session du
   processus sans la créer), DbPathIndex class >> classNamed: (Smalltalk : classe d'un type déclaré) ;
   797 -> 803 (étape 6, GC de la base) : fichiers de la base (Fs) — étiquettes (tags, writeTags:),
   segment rendu (DbLog >> retire:first:last:, goneRangeOf:), accès exclusif (exclusiveDo:), heure
   de la rétention (gcSegment:report:locking:) ; 803 -> 806 : lectures d'un seul tenant (Smalltalk
   withoutInterrupts : ObjectDB >> recordFor:at:, gcSweep:locking:, liste des versions raccourcie par
   l'élagage d'un commit concurrent) ; 806 -> 810 (étape 7, code dans la base) : StLoader (installer
   une version), Smalltalk (classe locale d'une version), Processor (whenQuiet: : les autres sessions),
   Fs (heure d'un déploiement) ; 810 -> 814 (étape 8, droits) : fichiers des utilisateurs et des
   objets rangés (DbSecurity load, save, assign:policy:), mots de passe (DbUser : Crypto) ;
   814 -> 823 (étape 9, secours) : restauration (copie des segments, horizon), trames brutes du
   secours (DbLog appendRaw:, rawFramesFrom:), verrou du journal du secours ; #serviceMethods 823 -> 824 (2026-12-18) :
   Workers >> worldAt:, les VM du parallélisme de données créées depuis le modèle (multicœur, étape 3) ;
   #writtenClassVariables 207 -> 208 : Workers Default, le groupe de VM partagé des collections ;
   824 -> 825 : SharedBuffer class >> op:data:fetch:, le seul accès à l'op des
   tampons partagés entre VM (étape 7) ; 825 -> 826 (2026-12-20) : Desktop >> statusItemsAt:, la zone
   d'état de la barre des menus de l'écran natif (thèmes des maquettes, épique #358 : vat actif et
   nombre de processus, occupation du tas) ; #writtenClassVariables 208 -> 209 (2026-12-24) :
   ImageRecipe Current, la recette de l'image en cours (épique #203, étape 2) ; #serviceMethods
   826 -> 827 : RecipeBuilder class >> extensionProblemsOf:, qui cherche par leur nom les classes
   qu'une recette étend (étape 6) ; #stateClassVariables 20 -> 21 (2026-12-24) : TypeMatcher Cache, vérificateurs des branches de
   match: rangés par site, une case par domaine (types valeurs 5) ; #serviceMethods 827 -> 828 :
   TyRefined >> predicate, qui compile le prédicat écrit d'un type raffiné (types valeurs 6) ;
   #serviceMethods 828 -> 829 (2026-12-26) : Optimizer class >> ir:, qui cherche par leur nom les
   classes de l'IR SSA, absentes du noyau des conteneurs (épique #437) ; #stateClassVariables
   21 -> 22 (2026-12-28) : NetWatch Hub, les abonnés des outils réseau (partagée : un outil ouvert suit
   tout le système ; épique #149, étape 0) ; #writtenClassVariables 209 -> 210 : VatConnection Tracer,
   le traceur des messages CapTP (partagée ; lue sans envoi de message : coupée, la sonde ne coûte
   qu'un test par message ; épique #149, étape 5) ; #serviceMethods 829 -> 831 (2026-12-29) :
   Desktop >> dropFiles:atX:y:, qui vérifie qu'un fichier déposé depuis le système existe et
   l'accorde à l'application qui le prend, et NativeCellDevice class >> fs, le seul nom des
   fichiers du périphérique natif (fichiers déposés dans la page, écrits dans ~/Dépôts ; épique
   #522, étape 6) ; #serviceMethods 843 -> 855 (2026-12-30, window manager epic #560, steps 1-2): the
   X11 client reads DISPLAY, XAUTHORITY and the host name through Platform (NativePlatform: Fs getenv
   and the hostname file; X11Connection class >> open, openDisplay:timeoutMs:, X11Auth class >>
   forPlatform), opens its socket in one method (X11Connection class >> connect:timeoutMs:), forks its
   reader (handshake:timeoutMs:); the simulated X server, its test client and the transcript replayer
   fork their processes (Processor) ; #serviceMethods 855 -> 858 (2026-12-30, window manager step 6,
   EWMH): _NET_WM_PING reads the clock (WindowManager>>ping: and checkPings, Delay millisecondClock)
   and NativePlatform>>killProcess: runs kill(1) as a Job, for the confirmed kill of a client that no
   longer answers; 858 -> 859 (2026-12-30, window manager step 7): Desktop class >> openX11 reads the
   X display of the platform (Platform current x11DisplayName) for st --gui=x11; 859 -> 860 (step 9):
   WindowManager class >> cliRun: (st wm) reads the same display and waits on a Delay between log
   prints; 860 -> 881: the tree jobs of 86-iojobs.st (stat, listings and paths of the items they walk)
   and IoManager >> partialsIn:into: (epic #573, step 4); 881 -> 882:
   Cp >> destinationOf:in:, the path a shell copy or move gives back as the user wrote it (step 5);
   882 -> 886 (TLS epic #587, step 2): TlsStream class >> sys:a:b:,
   fetch and absolute: name the file system, BytePipe >> waitUntil:timeoutMs: the clock (Delay)
   886 -> 887 (2026-12-31): VmChannel class >> atomically:, the table of child-VM channels read and
   written without preemption (flaky 99-vmworld-nested, journal conteneurs.md);
   #serviceMethods 887 -> 889: (files epic #573, step 5, the rest) IoPromptAnswerer, the terminal
   prompt of a job's questions (the conflict's names, the shell's reader and Transcript);
   #serviceMethods 889 -> 911: the file manager of 94-filemanager.st (listings, places, location
   completion, settings and status line name Fs, Platform, Processor; step 6) and NativePlatform >>
   volumes;
   #serviceMethods 911 -> 918: the file system events of 94-filewatcher.st (watcher and polling
   processes, stamps and names of the folder, the helper's transport; step 12) and NativePlatform >>
   ffiTransport;
   #stateClassVariables 23 -> 24 (2026-12-31): GioFileEvents SharedSource, the file events helper
   shared by the watchers of a domain (a DomainLocal; step 12 follow-up);
   #serviceMethods 918 -> 932: the file manager's operations (step 7: rename, new folder and file,
   properties and its scan process, clipboard, drops, the second pane's listing, open through
   Platform, free names) name Fs, Platform and Processor, and Platform >> openNative: on both
   platforms; #stateClassVariables 24 -> 25: FileClipboard Current, the file clipboard of a domain (a
   DomainLocal; step 7);
   #serviceMethods 932 -> 941: step 8's search and trash place (IoSearchJob reads chunks and lists
   folders through Fs, the trash parser and listing, the restore and delete jobs forget descriptions);
   #serviceMethods 941 -> 951: step 9's file kinds (FileKind, MimeApps and DesktopEntry read the
   host's shared-mime-info and desktop entries through Fs, Platform gives the XDG folders and
   launches entries as Jobs); #stateClassVariables 25 -> 26: FileKind Current, the MIME database of a
   domain (a DomainLocal; step 9);
   #serviceMethods 951 -> 963: step 10's archive jobs (extraction and compression read and write
   through the job's Fs calls, the Archive menu);
   #serviceMethods 963 -> 964: step 11's io extract: says the refused entries on the Transcript;
   964 -> 966 (TLS, merged meanwhile): step 3's TlsAnchorSet class >> system asks Platform current for
   the files of the system's trust anchors; step 8's Node >> connect:config:timeoutMs: opens its
   Socket itself to put a TlsStream over it;
   966 -> 968 (2026-12-31, Wayland step 1, epic #616): Descriptor class >> sys:b: (op FD through
   Socket) and Descriptor class >> fetch (Fs primFetch), the two entry points of passed descriptors;
   968 -> 969 (os-st-drivers-3 merged after Wayland): IpStackRunner >> start, the priority of the network stack's
   process (Processor), epic #631 steps 8-9;
   969 -> 983 (Wayland steps 3-13, #639, the 14 below counted from 922 on its branch):
   922 -> 924 (Wayland step 3): the simulated peers of 88-waylandsim.st, a replay server that listens
   and serves in its own process (WlReplayServer, ServerSocket and Processor) and a test client that
   connects (WlTestClient, Socket); 924 -> 929 (Wayland step 4, the core compositor): WlServer>>start
   and WlClient>>start fork the accept, frame and client processes (Processor), WlServer>>frameLoop
   waits on a Delay, WlServer>>time reads the clock for frame callbacks, WlServer class >>
   freeSocketPath asks the platform for the session's socket directory; 929 -> 933 (Wayland step 8,
   nested output): WlNestedOutput>>setPath:width:height:title: connects to the host (Socket),
   WlNestedOutput>>attach: forks the host's event process (Processor), WlNestedOutput class >>
   hostPath asks the platform for WAYLAND_DISPLAY, WlServer class >> cliRun: prints its log as it
   waits (Transcript, Delay); 933 -> 936 (Wayland step 10, Xwayland): WlXwayland>>listen opens
   the private socket of Xwayland (ServerSocket) and forks its accept loop (Processor),
   WlXwayland>>start launches Xwayland (Job); 936 -> 938 on its branch, 983 -> 985 on master (issue #672, the session on a text console):
   WlDrmOutput class >> launch: starts the helper st-session (Job, Platform for its path and the
   runtime directory), WlDrmOutput>>attach: forks the helper's event process (Processor), and
   NativePlatform>>sessionHelperPath looks for the helper (Fs, Smalltalk) as displayTransport: does;
   989 -> 992 (City Hall steps 8 and 11, #725, #728): CityHallTool >> fs (the exports and the mods the
   player reads, one method), CityHallSettings class >> platform (the preference of the language model)
   and CityText class >> register: (the texts of mods, I18n);
   985 -> 989, writtenClassVariables 210 -> 211 (bare-metal drivers steps 10-11, #656; the numbers below
   are those of its branch):
   888 -> 889 (bare-metal TCP, epic #631, step 10): the waits with a deadline of a TCP connection
   and listener (TcpConnection >> waitUntil:timeoutMs:, TcpListener >> acceptTimeoutMs:) read the
   clock (Delay) ; 889 -> 892 (step 11, #628): the sockets over the stack in Smalltalk name the
   VM's sockets they stand beside: TcpSockets class >> use: (Socket backend:), TcpSockets >> listen:
   (ServerSocket, for the machine's own connections) and TcpSocketListener >> accept (Job, waiting
   for the VM's listener); #writtenClassVariables 210 -> 211 (same step): Socket Backend (declared
   shared), the stack that takes the connections to other machines, one per VM"
  InventoryTest class >> ceilings [
    ^#(#(#service 16) #(#state 9) #(#serviceMethods 992) #(#stateMethods 18)
       #(#writtenClassVariables 211) #(#stateClassVariables 26) #(#undeclaredClassVariables 174) #(#primitiveMethods 327))
  ]
  testCeilings [
    | s |
    s := self inv summary.
    self class ceilings do: [:p |
      self assert: (s at: (p at: 1)) <= (p at: 2)
        description: (p at: 1) printString , ' = ' , (s at: (p at: 1)) printString , ' > ' , (p at: 2) printString]
  ]
  testFindsKnownReferences [
    (self expect: ((self inv globalsOfKind: #service) includes: 'Smalltalk')) to beTrue.
    (self expect: (self inv referencesTo: 'Processor') size > 10) to beTrue.
    (self expect: (self inv kindOfGlobal: 'OrderedCollection')) to equal: #constant
  ]
  testPrimitivesAreScanned [
    (self expect: ((self inv methodsWithPrimitive: 349) collect: [:m | m selector])) to equal: #(#primGcStep:).
    (self expect: (self inv primitiveNumbers allSatisfy: [:n | n > 0])) to beTrue
  ]
  "les variables de classe écrites sont vues par les affectations, même dans un bloc"
  testWrittenClassVariable [
    | inv a |
    inv := BindingInventory on: {InventoryTest}.
    a := inv classVariables detect: [:x | x value key asString = 'Inventory'].
    (self expect: (inv kindOfClassVariable: a)) to equal: #written
  ]
  testOpcodeSizes [
    (self expect: (BindingInventory sizeOfOpcode: 0)) to equal: 1.
    (self expect: (BindingInventory sizeOfOpcode: 11)) to equal: 2.
    (self expect: (BindingInventory sizeOfOpcode: 15)) to equal: 3.
    (self expect: (BindingInventory sizeOfOpcode: 20)) to equal: 3
  ]
]
