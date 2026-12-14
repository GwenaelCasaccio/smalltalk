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

(define image-contract-version 1)

; racines du GC, dans l'ordre de roots-map! (vérifié par tests/image_contract.rs)
(define image-root-names
  "st-nil st-true st-false cls-object cls-class cls-metaclass cls-undefined cls-boolean cls-true cls-false cls-smallint cls-float cls-smallfloat cls-boxedfloat cls-lpi cls-lni cls-array cls-string cls-symbol cls-bytearray cls-method cls-context cls-block cls-assoc cls-character cls-process cls-smirror cls-vatsyms cls-vat st-smirror cls-capa cls-pcell st-capa st-chartab st-globals ip-ctx prim-method st-result st-procs st-ready weak-sem low-space-sem step-proc step-ctx step-home step-target step-last step-block step-stop-ctx ip-proc st-irq-rcv st-irq-method st-idle-proc st-inject-method st-input-sem st-sys-early st-dirty prof-objs stjit-profiles opt-entries opt-queue opt-sem opt-map-class")

; racines de l'état d'une exécution en cours (contexte et processus actifs, pas à pas du débogueur,
; profileur, JIT, optimiseur, liste des objets surveillés modifiés…) : écrites 0 dans une image
; préservée, posées par le runtime qui l'importe
(define image-transient-roots
  "ip-ctx prim-method st-result step-proc step-ctx step-home step-target step-last step-block step-stop-ctx ip-proc st-sys-early st-dirty prof-objs stjit-profiles opt-entries opt-queue opt-map-class")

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
    b))
