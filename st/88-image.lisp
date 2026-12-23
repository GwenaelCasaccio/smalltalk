; Contrat runtime ↔ image (épique #70, étape 1 ; docs/journal/migration-image.md).
;
; Ce que le runtime suppose des objets d'une image, écrit comme une donnée : en-tête des objets,
; immédiats, formats, champs que le runtime lit à place fixe (classes de shape-fixed?, 22-verify),
; racines du GC dans l'ordre de roots-map! (15-gc), bytecodes, sélecteurs de SEND_ARITH et
; SEND_SPECIAL, table des primitives, hachage des dictionnaires de méthodes. Lu depuis le Smalltalk
; par le miroir du Lisp (prim 245, requête 24 : ImageContract, st/kernel/88-imagefile.st) et gardé
; dans l'en-tête de chaque image préservée ; le dépôt garde une description par version
; (st/contract/N.txt) : tests/image_contract.rs échoue si le runtime ne correspond plus à celle de sa
; version. Changer l'une de ces choses : incrémenter image-contract-version et ajouter le fichier de
; la version suivante (le test donne le texte attendu).

(define image-contract-version 5)

; racines du GC, dans l'ordre de roots-map! (vérifié par tests/image_contract.rs)
(define image-root-names
  "st-nil st-true st-false cls-object cls-class cls-metaclass cls-undefined cls-boolean cls-true cls-false cls-smallint cls-float cls-smallfloat cls-boxedfloat cls-lpi cls-lni cls-array cls-string cls-symbol cls-bytearray cls-method cls-context cls-block cls-assoc cls-character cls-process cls-smirror cls-vatsyms cls-vat st-smirror cls-capa cls-pcell st-capa st-chartab st-globals ip-ctx prim-method st-result st-procs st-ready weak-sem low-space-sem step-proc step-ctx step-home step-target step-last step-block step-stop-ctx ip-proc st-irq-rcv st-irq-method st-idle-proc st-inject-method st-input-sem st-sys-early st-dirty prof-objs stjit-profiles opt-entries opt-queue opt-sem opt-map-class cls-proxy proxy-sels")

; racines de l'état d'une exécution en cours (contexte et processus actifs, pas à pas du débogueur,
; profileur, JIT, optimiseur, liste des objets surveillés modifiés…) : écrites 0 dans une image
; préservée, posées par le runtime qui l'importe
(define image-transient-roots
  "ip-ctx prim-method st-result step-proc step-ctx step-home step-target step-last step-block step-stop-ctx ip-proc st-sys-early st-dirty prof-objs stjit-profiles opt-entries opt-queue opt-map-class proxy-sels")

; 1 si le mot w (chaîne C) est l'un des mots de s (séparés par une espace)
(define (image-word-in? s w)
  (let ((i 0) (r 0) (at-start 1))
    (while (and (= r 0) (load u8 (+ s i)))
      (if (and at-start (image-word-at? (+ s i) w)) (set! r 1))
      (set! at-start (= (load u8 (+ s i)) 32))
      (set! i (+ i 1)))
    r))
(define (image-word-at? p w)
  (let ((j 0))
    (while (and (load u8 (+ w j)) (= (load u8 (+ p j)) (load u8 (+ w j)))) (set! j (+ j 1)))
    (and (= (load u8 (+ w j)) 0) (or (= (load u8 (+ p j)) 0) (= (load u8 (+ p j)) 32)))))

; classes dont le runtime lit les instances à place fixe (et leurs ancêtres : shape-fixed?), par nom
(define image-contract-classes
  "Object Behavior Class Metaclass UndefinedObject Boolean True False Magnitude Number Integer SmallInteger Float SmallFloat64 BoxedFloat64 LargePositiveInteger LargeNegativeInteger Collection SequenceableCollection ArrayedCollection Array String Symbol ByteArray CompiledMethod Context BlockClosure Association Character Process Semaphore Message Screen Rect")

; mot k (à partir de 0) d'une chaîne de mots séparés par des blancs, dans b (rend b)
(define (image-word! b s k)
  (sb-reset! b)
  (let ((i 0) (n 0))
    (while (and (load u8 (+ s i)) (<= n k))
      (if (= (load u8 (+ s i)) 32)
          (set! n (+ n 1))
          (if (= n k) (sb-putc! b (load u8 (+ s i)))))
      (set! i (+ i 1))))
  (sb-putc! b 0)
  b)

(define (image-words s)
  (let ((i 0) (n 1))
    (while (load u8 (+ s i))
      (if (= (load u8 (+ s i)) 32) (set! n (+ n 1)))
      (set! i (+ i 1)))
    n))

; ligne « class NOM format champs-fixes ivars… » (absente : « class NOM absent »)
(define (image-contract-class! b name c)
  (sb-puts! b "class ")
  (sb-puts! b name)
  (if (or (= c 0) (not (ptr? c)) (= c st-nil) (not (class-obj? c)))
      (sb-puts! b " absent")
      (let ((iv (oop-at c cls-ivars)) (i 0))
        (sb-putc! b 32) (sb-int! b (class-fmt c))
        (sb-putc! b 32) (sb-int! b (class-fixed c))
        (if (and (ptr? iv) (!= iv st-nil))
            (while (< i (oop-size iv))
              (sb-putc! b 32)
              (if (ptr? (oop-at iv i)) (sb-oop! b (oop-at iv i)) (sb-putc! b 63))
              (set! i (+ i 1))))))
  (sb-putc! b 10))

; description complète, écrite dans le tampon b (rendu) ; n'alloue rien dans le tas Smalltalk
(define image-contract-sb 0)
(define (image-contract-into! b)
  (if (= image-contract-sb 0) (set! image-contract-sb (sb-new)))
  (let ((w image-contract-sb) (i 0))
    (sb-puts! b "contract ") (sb-int! b image-contract-version) (sb-putc! b 10)
    (sb-puts! b "word 8 little-endian\n")
    (sb-puts! b "header class 0 oid 8 meta 16 fields 24\n")
    (sb-puts! b "meta size-shift 8 format-mask 3 used 4 frozen 8 mark 16 replaced 32 watched 64 escaped-or-vatcode 128\n")
    (sb-puts! b "immediate smallinteger mask 1 tag 1 shift 1\n")
    (sb-puts! b "immediate smallfloat mask 7 tag 2 spur64\n")
    (sb-puts! b "format pointers ") (sb-int! b fmt-ptr) (sb-putc! b 10)
    (sb-puts! b "format bytes ") (sb-int! b fmt-bytes) (sb-putc! b 10)
    (sb-puts! b "format words ") (sb-int! b fmt-words) (sb-putc! b 10)
    (sb-puts! b "format free 3\n")
    (sb-puts! b "methods open-addressing pairs selector-method hash oid*2654435769>>3 nil-empty\n")
    ; méthodes rapides (quick-kind, 70-codegen) : champ primitive négatif ; lecteur de la variable i :
    ; getter - i, écrivain : setter - i, constante k : const - k
    (sb-puts! b "quick self ") (sb-int! b quick-self) (sb-puts! b " getter ") (sb-int! b quick-getter)
    (sb-puts! b " setter ") (sb-int! b quick-setter) (sb-puts! b " const ") (sb-int! b quick-const) (sb-putc! b 10)
    ; hachage des chaînes (prim stringHash, bytes-hash de 45-prims2 : mem-hash de la VM, djb2 sur 32
    ; bits, masqué sur 30) : une autre fonction demande de ranger à nouveau les tables de l'image
    (sb-puts! b "hash string djb2 30\n")
    (sb-puts! b "class-slots ") (sb-int! b cls-slots) (sb-putc! b 10)
    ; champs des classes (Behavior n'a pas de noms déclarés) : rang dans la classe
    (sb-puts! b "class-field superclass ") (sb-int! b cls-super) (sb-putc! b 10)
    (sb-puts! b "class-field methods ") (sb-int! b cls-methods) (sb-putc! b 10)
    (sb-puts! b "class-field format ") (sb-int! b cls-format) (sb-putc! b 10)
    (sb-puts! b "class-field fixed ") (sb-int! b cls-fixed) (sb-putc! b 10)
    (sb-puts! b "class-field name ") (sb-int! b cls-name) (sb-putc! b 10)
    (sb-puts! b "class-field this ") (sb-int! b cls-this) (sb-putc! b 10)
    (sb-puts! b "class-field ivars ") (sb-int! b cls-ivars) (sb-putc! b 10)
    (sb-puts! b "class-field cvars ") (sb-int! b cls-cvars) (sb-putc! b 10)
    (sb-puts! b "class-field mcount ") (sb-int! b cls-mcount) (sb-putc! b 10)
    (sb-puts! b "method-slots ") (sb-int! b m-size) (sb-putc! b 10)
    (set! i 0)
    (while (< i (image-words image-contract-classes))
      (image-word! w image-contract-classes i)
      (image-contract-class! b (sb-str w) (find-class (sb-str w)))
      (set! i (+ i 1)))
    (set! i 0)
    (while (< i (image-words image-root-names))
      (image-word! w image-root-names i)
      (sb-puts! b "root ") (sb-int! b i) (sb-putc! b 32) (sb-puts! b (sb-str w))
      (if (image-word-in? image-transient-roots (sb-str w)) (sb-puts! b " transient"))
      (if (image-word-in? image-required-roots (sb-str w)) (sb-puts! b " required"))
      (sb-putc! b 10)
      (set! i (+ i 1)))
    (set! i 0)
    (while (< i op-count)
      (sb-puts! b "opcode ") (sb-int! b i) (sb-putc! b 32) (sb-puts! b (op-name i))
      (sb-putc! b 32) (sb-int! b (op-kind i)) (sb-putc! b 10)
      (set! i (+ i 1)))
    (set! i 0)
    (while (< i (vec-len arith-ops))
      (sb-puts! b "arith ") (sb-int! b i) (sb-putc! b 32) (sb-puts! b (vec-get arith-ops i)) (sb-putc! b 10)
      (set! i (+ i 1)))
    (set! i 0)
    (while (< i (vec-len special-sels))
      (sb-puts! b "special ") (sb-int! b i) (sb-putc! b 32) (sb-puts! b (vec-get special-sels i)) (sb-putc! b 10)
      (set! i (+ i 1)))
    (set! i 1)
    (while (< i prim-table-size)
      (if (prim-name-of i)
          (begin
            (sb-puts! b "primitive ") (sb-int! b i) (sb-putc! b 32) (sb-puts! b (prim-name-of i))
            (sb-putc! b 32) (sb-int! b (prim-genre-of i))
            (if (prim-fast? i) (sb-puts! b " fast"))
            (sb-putc! b 10)))
      (set! i (+ i 1)))
    (set! i 0)
    (while (and prim-retired (< i (vec-len prim-retired)))
      (sb-puts! b "retired ") (sb-int! b (vec-get prim-retired i)) (sb-putc! b 32) (sb-puts! b (vec-get prim-retired (+ i 1)))
      (sb-putc! b 10)
      (set! i (+ i 2)))
    b))

; racines sans lesquelles le runtime ne marche pas (celles que roots-map! relit sans condition) : une
; image qui ne les a pas est refusée
(define image-required-roots
  "st-nil st-true st-false cls-object cls-class cls-metaclass cls-undefined cls-boolean cls-true cls-false cls-smallint cls-float cls-smallfloat cls-boxedfloat cls-lpi cls-lni cls-array cls-string cls-symbol cls-bytearray cls-method cls-context cls-block cls-assoc cls-character st-chartab st-globals")

;  --- import d'une image préservée (étape 3, #74 ; prim 360, ImageLoader de 88-imageheap.st).
; Le Smalltalk lit l'image, la vérifie (ImageVerifier) et passe ses sections : `objects` (les mots
; des objets, contigus à partir de image-base, dans un objet d'octets du tas), `roots` (un mot par
; racine du contrat, 0 = absente) et `weak` (paires cellule, cible des WeakRef). Le runtime ne refait
; que les contrôles qui gardent sa mémoire (chaque objet tient dans la section, chaque pointeur
; désigne le début d'un objet, racines indispensables présentes) ; rien n'est changé avant qu'ils
; soient tous passés. Puis les objets sont installés là où sont leurs octets : l'objet d'octets
; devient une chaîne vide suivie des objets de l'image (ancien tas, jamais déplacés), chaque pointeur
; décalé ; les racines prennent celles de l'image, les tables du Lisp (symboles, globales, cellules
; faibles, processus prêts) sont refaites, les caches vidés ; le monde d'avant n'est plus désigné
; que par l'exécution interrompue, et la collecte le rend. L'exécution continue dans un processus
; principal neuf qui envoie `installed:` (avec le texte donné) à la globale ImageLoader de l'image :
; sa valeur finit le run! en cours (l'évaluation qui a demandé l'import).
(define image-base 4096)
(define image-bits 0)
(define image-bits-n 0)

; un bit par mot de la section : début d'un objet
(define (image-bit! off) (let ((k (>> off 3))) (aset! u8 image-bits (>> k 3) (| (load u8 (+ image-bits (>> k 3))) (<< 1 (& k 7))))))
(define (image-start? off) (let ((k (>> off 3))) (& (load u8 (+ image-bits (>> k 3))) (<< 1 (& k 7)))))

; mot w de l'image : pointeur vers le début d'un objet de la section de n octets
(define (image-ptr-ok? w n)
  (and (= (& w 7) 0) (>= w image-base) (< (- w image-base) n) (image-start? (- w image-base))))
; valeur d'un champ : SmallInteger, SmallFloat64 ou pointeur
(define (image-value-ok? w n)
  (or (& w 1) (= (& w 7) 2) (image-ptr-ok? w n)))

; objets de la section [p, p + n) parcourus : rend leur nombre, -1 si l'un ne tient pas ou a une
; méta impossible (bloc libre, marque, remplacé, surveillé)
(define (image-scan! p n)
  (let ((off 0) (count 0) (ok 1))
    (while (and ok (< off n))
      (if (> (+ off 24) n)
          (set! ok 0)
          (let ((meta (load (+ p off 16))))
            (let ((fmt (& meta 3)) (size (>>> meta 8)))
              (if (or (= fmt 3) (& meta 112) (> size n))
                  (set! ok 0)
                  (let ((next (+ off 24 (* 8 (data-words fmt size)))))
                    (if (> next n)
                        (set! ok 0)
                        (begin (image-bit! off) (set! count (+ count 1)) (set! off next)))))))))
    (if ok count -1)))

; classes et champs de pointeurs : tous désignent un objet de la section
(define (image-check-refs? p n)
  (let ((off 0) (ok 1))
    (while (and ok (< off n))
      (let ((meta (load (+ p off 16))))
        (let ((fmt (& meta 3)) (size (>>> meta 8)) (i 0))
          (if (not (image-ptr-ok? (load (+ p off)) n)) (set! ok 0))
          (if (= fmt fmt-ptr)
              (while (and ok (< i size))
                (if (not (image-value-ok? (load (+ p off 24 (* 8 i))) n)) (set! ok 0))
                (set! i (+ i 1))))
          (set! off (+ off 24 (* 8 (data-words fmt size)))))))
    ok))

; adresse de la globale Lisp nommée (chaîne C), 0 si elle n'existe pas
(define (image-global-addr name)
  (let ((i 0) (a 0))
    (while (and (= a 0) (< i (vec-len dbg-globals)))
      (if (= (strcmp (dbg-global-name (vec-get dbg-globals i)) name) 0) (set! a (dbg-global-addr (vec-get dbg-globals i))))
      (set! i (+ i 1)))
    a))

; racines (chaîne de n mots) : chacune 0 ou un objet de la section, les indispensables présentes
(define image-root-sb 0)
(define (image-roots-ok? r n)
  (if (= image-root-sb 0) (set! image-root-sb (sb-new)))
  (let ((i 0) (ok (= (oop-size r) (* 8 (image-words image-root-names)))))
    (while (and ok (< i (image-words image-root-names)))
      (let ((w (load (+ r 24 (* 8 i)))))
        (image-word! image-root-sb image-root-names i)
        (if (= w 0)
            (if (image-word-in? image-required-roots (sb-str image-root-sb)) (set! ok 0))
            (if (not (image-ptr-ok? w n)) (set! ok 0)))
        (if (= (image-global-addr (sb-str image-root-sb)) 0) (set! ok 0)))
      (set! i (+ i 1)))
    ok))

; cellules faibles : paires (rang, cible), rang < 2^24, cible 0 (morte) ou une valeur de l'image
(define (image-weak-ok? w n)
  (let ((i 0) (ok (= (& (oop-size w) 15) 0)))
    (while (and ok (< i (oop-size w)))
      (let ((k (load (+ w 24 i))) (v (load (+ w 32 i))))
        (if (or (< k 0) (>= k 16777216) (and (!= v 0) (not (image-value-ok? v n)))) (set! ok 0)))
      (set! i (+ i 16)))
    ok))

; mot de la racine nommée dans la chaîne des racines
(define (image-root-word r name)
  (let ((i 0) (k -1))
    (while (and (< k 0) (< i (image-words image-root-names)))
      (image-word! image-root-sb image-root-names i)
      (if (= (strcmp (sb-str image-root-sb) name) 0) (set! k i))
      (set! i (+ i 1)))
    (load (+ r 24 (* 8 k)))))

; valeur d'un mot de l'image une fois les objets installés en p
(define (image-reloc w p) (if (and (!= w 0) (= (& w 7) 0)) (+ w (- p image-base)) w))

; objets décalés en place ; jitState des méthodes remis à nil ; rend le plus grand oid
(define (image-relocate! p n mcls nilv)
  (let ((off 0) (maxoid 0))
    (while (< off n)
      (let ((o (+ p off)) (meta (load (+ p off 16))))
        (let ((fmt (& meta 3)) (size (>>> meta 8)) (i 0))
          (store o (image-reloc (load o) p))
          (if (> (load (+ o 8)) maxoid) (set! maxoid (load (+ o 8))))
          (if (= fmt fmt-ptr)
              (while (< i size)
                (store (+ o 24 (* 8 i)) (image-reloc (load (+ o 24 (* 8 i))) p))
                (set! i (+ i 1))))
          (if (and (= (load o) mcls) (= fmt fmt-ptr) (> size m-jit)) (store (+ o 24 (* 8 m-jit)) nilv))
          (set! off (+ off 24 (* 8 (data-words fmt size)))))))
    maxoid))

; racines de l'image posées (les transitoires gardent leur valeur ou sont remises plus loin)
(define (image-set-roots! r p)
  (let ((i 0))
    (while (< i (image-words image-root-names))
      (image-word! image-root-sb image-root-names i)
      (if (not (image-word-in? image-transient-roots (sb-str image-root-sb)))
          (store (image-global-addr (sb-str image-root-sb)) (image-reloc (load (+ r 24 (* 8 i))) p)))
      (set! i (+ i 1)))))

; tables du Lisp refaites d'après les objets installés
(define (image-rebuild-tables! p n)
  (set! sym-table (hash-new 1))
  (let ((off 0))
    (while (< off n)
      (let ((o (+ p off)))
        (if (and (= (load o) cls-symbol) (= (oop-fmt o) fmt-bytes))
            (hash-put! sym-table (strdup (oop-cstr o)) o))
        (set! off (+ off (- (heap-next o) o))))))
  (set! glob-index (hash-new 1))
  (set! glob-names (vec-new))
  (set! glob-count 0)
  (while (and (< glob-count (oop-size st-globals)) (ptr? (oop-at st-globals glob-count)) (!= (oop-at st-globals glob-count) st-nil))
    (let ((name (oop-cstr (oop-at (oop-at st-globals glob-count) 0))))
      (set! glob-count (+ glob-count 1))
      (hash-put! glob-index (strdup name) glob-count)
      (vec-push! glob-names (strdup name))))
  (set! st-ready-n 0)
  (if st-ready
      (while (and (< st-ready-n (oop-size st-ready)) (!= (oop-at st-ready st-ready-n) st-nil))
        (set! st-ready-n (+ st-ready-n 1))))
  ; processus terminés (celui qui a écrit l'image) retirés
  (if st-procs
      (let ((i 0))
        (while (< i (oop-size st-procs))
          (let ((pr (oop-at st-procs i)))
            (if (and (ptr? pr) (!= pr st-nil) (int? (oop-at pr 2)) (>= (proc-state pr) 5)) (oop-at-put! st-procs i st-nil)))
          (set! i (+ i 1))))))

; cellules faibles de l'image (les autres rangs libres)
(define (image-set-weak! w p)
  (set! weak-cells (vec-new))
  (set! weak-free (vec-new))
  (let ((i 0))
    (while (< i (oop-size w))
      (let ((k (load (+ w 24 i))) (v (load (+ w 32 i))))
        (while (<= (vec-len weak-cells) k) (vec-push! weak-cells 0))
        (vec-set! weak-cells k (if (= v 0) st-nil (image-reloc v p))))
      (set! i (+ i 16))))
  (let ((i 0))
    (while (< i (vec-len weak-cells))
      (if (= (vec-get weak-cells i) 0) (vec-push! weak-free i))
      (set! i (+ i 1)))))

; ImageLoader>>primInstall: objets roots: racines weak: faibles source: texte (argc 4) ; texte nil :
; contrôles seulement (rend true ou false, rien n'est changé)
(define (image-install-prim! argc)
  (if (= (arg! argc 4) st-nil)
      (prim-return! argc (st-bool (image-acceptable? (arg! argc 1) (arg! argc 2) (arg! argc 3))))
      (begin
        ; ancien tas seulement, aucun cycle en cours : l'objet d'octets ne bougera plus
        (gc!)
        (let ((b (arg! argc 1)) (r (arg! argc 2)) (w (arg! argc 3)) (s (arg! argc 4)))
          (if (not (and (bytes-obj? s) (image-acceptable? b r w) (not (young? b)) (not (frozen? b))))
              0
              (let ((p (+ b 24)) (n (oop-size b)) (src (strdup (oop-cstr s))))
                (prim-return! argc st-nil)
                (opt-before-image!)
                (let ((maxoid (image-relocate! p n (image-reloc (image-root-word r "cls-method") p) (image-reloc (image-root-word r "st-nil") p))))
                  ; l'objet d'octets devient une chaîne vide : les objets de l'image le suivent
                  (store (+ b 16) fmt-bytes)
                  (image-set-roots! r p)
                  (image-set-weak! w p)
                  (if (>= maxoid next-oid) (set! next-oid (+ maxoid 1))))
                (image-rebuild-tables! p n)
                ; état d'une exécution : remis
                (set! st-result st-nil)
                (set! step-proc 0) (set! step-ctx 0) (set! step-home 0) (set! step-target 0)
                (set! step-last 0) (set! step-block 0) (set! step-stop-ctx 0)
                (set! st-sys-early 0)
                (set! st-dirty 0) (set! st-dirty-count 0) (set! st-dirty-overflow 0)
                (set! opt-map-class 0)
                (opt-after-import!)
                ; sélecteurs et classe CoreHandler des mandataires (33-proxy) : refaits dans ce monde
                (set! proxy-sels 0)
                (class-gen-bump!)
                (mc-flush!)
                (rs-remember-contexts!)
                (image-start! src)
                (free src)
                1))))))

; sections passées par le Smalltalk : objets entiers, pointeurs vers des débuts d'objets, racines et
; cellules faibles valides
(define (image-acceptable? b r w)
  (if (not (and (bytes-obj? b) (bytes-obj? r) (bytes-obj? w) (= (& (oop-size b) 7) 0) (> (oop-size b) 0)))
      0
      (let ((p (+ b 24)) (n (oop-size b)) (ok 0))
        (set! image-bits (xmalloc (+ 8 (>> n 6))))
        (set! ok (and (> (image-scan! p n) 0) (image-check-refs? p n) (image-roots-ok? r n) (image-weak-ok? w n)))
        (free image-bits)
        (set! image-bits 0)
        ok)))

; processus principal neuf : ImageLoader installed: texte
; L'ancien monde est oublié (contexte actif, processus, méthode de la primitive d'installation :
; prim-method retenait par ses littéraux ses classes, son SystemDictionary, ses processus) puis
; rendu par une collecte complète. Sinon il restait vivant jusqu'à l'appel de primitive suivant,
; assez pour qu'un cycle en cours le garde comme déchet flottant ; ses contextes, d'une classe
; Context qui n'est plus cls-context, échappés (bit 128), passaient alors pour des gros objets
; jeunes (by?) et ce qui les désignait pour des anciens non mémorisés (ST_GC_VERIFY : 275
; « barrières manquantes » après un snapshot, 88-imagesnapshot)
(define (image-start! src)
  (set! ip-proc 0)
  (set! ip-ctx 0)
  (set! prim-method 0)
  ; racines posées par des run! imbriqués en cours (contexte de l'appelant d'une méthode exécutée
  ; par la prim 242 ou d'un chargement par la prim 205, résultat d'un run! englobant) : de l'ancien
  ; monde, remises à nil sans changer la pile (chacun retire les siennes en revenant). Le programme
  ; chargé par le compilateur Smalltalk passe par la prim 242 : sa racine gardait vivant l'ancien
  ; monde, dont les contextes passaient pour de gros objets jeunes (ST_GC_VERIFY : barrières
  ; manquantes, 85-optimizerwarm et 88-imagesnapshot)
  (let ((i 0))
    (while (< i (vec-len st-roots))
      (vec-set! st-roots i st-nil)
      (set! i (+ i 1))))
  (gc!)
  (gc-ensure! (+ 65536 (* 2 (strlen src))))
  (set! run-epoch (+ run-epoch 1))
  (sched-ensure-main!)
  (let ((asm (asm-new 0 0)) (cls (global-find "ImageLoader")))
    (asm-reserve! asm 4)
    (asm-op! asm op-send (asm-lit! asm (st-symbol "installed:")) 1)
    (asm-op! asm op-return-top 0 0)
    (let ((m (asm-finish! asm st-nil cls-object)))
      (let ((ctx (new-context m st-nil st-nil st-nil)))
        (set! ip-ctx ctx)
        (ctx-cache!)
        (set! ip-pc 0)
        (set! ip-sp c-fixed)
        (push! (if cls (oop-at cls 1) st-nil))
        (push! (st-string src))
        (st-irq-unmask!)))))
