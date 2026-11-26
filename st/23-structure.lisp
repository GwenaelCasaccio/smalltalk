; Miroirs de structure par capacité (plan des vats légers, étape 2).
;
; Écrire la structure du système (créer une classe, lui ajouter des variables, installer ou retirer une
; méthode, changer une forme, retirer une globale, charger du code, redémarrer un cadre) demande un
; miroir de structure : le droit est de le posséder, jamais un test « qui suis-je ». Un miroir est une
; instance de StructureMirror `[parent classes revoked]`, que seul le runtime crée (basicNew,
; shallowCopy refusés ; champs en lecture seule ; ni sous-classe ni changement de forme) :
; - la racine (`st-smirror`) : tous les droits ; donnée une seule fois (prim 303, prise par le noyau
;   au chargement : `StructureMirror system`) ;
; - un miroir atténué (prim 304) : `parent` = le miroir dont il vient, `classes` = Array de classes
;   (une classe permise et ses sous-classes), ou nil (les droits du parent) ;
; - révocable (prim 305, pas la racine) : un miroir révoqué, et tout ce qui en vient, ne vaut plus rien.
; Chaque primitive d'écriture de la structure prend le miroir en dernier argument (nombre d'arguments
; exact) et le vérifie (`smirror-ok?`) contre la classe touchée (côté instance pour une métaclasse ;
; 0 = opération sans classe : seul un miroir sans restriction convient).

(define st-smirror 0)
(define st-smirror-given 0)
(define cls-smirror 0)
(define (smirror-class)
  (if (= cls-smirror 0) (set! cls-smirror (find-class "StructureMirror")))
  cls-smirror)

(define (smirror? o) (and (not (int? o)) (!= (smirror-class) 0) (= (oop-class o) (smirror-class))))

; classe côté instance (une métaclasse désigne sa classe)
(define (smirror-target c)
  (if (and (class-obj? c) (= (oop-class c) cls-metaclass)) (oop-at c cls-this) c))

; c (ou une de ses superclasses) est dans le tableau a
(define (smirror-in? a c)
  (let ((r 0) (i 0))
    (while (and (not r) (< i (oop-size a)))
      (if (and (class-obj? (oop-at a i)) (vf-inherits? c (oop-at a i))) (set! r 1))
      (set! i (+ i 1)))
    r))

; le miroir m permet de toucher la classe c (0 : opération sans classe)
(define (smirror-allows? m c)
  (let ((t (if (= c 0) 0 (smirror-target c))) (ok 1) (done 0) (k 0))
    (while (and ok (not done))
      (cond ((or (not (smirror? m)) (> k 64)) (set! ok 0))
            ((= m st-smirror) (set! done 1))
            ((= (oop-at m 2) st-true) (set! ok 0))
            ((and (!= (oop-at m 1) st-nil) (or (= t 0) (not (class-obj? t)) (not (smirror-in? (oop-at m 1) t))))
             (set! ok 0))
            (else (set! m (oop-at m 0)) (set! k (+ k 1)))))
    ok))

; la primitive a exactement `n` arguments, le dernier un miroir qui permet de toucher c
(define (smirror-ok? argc n c)
  (and (= argc n) (smirror-allows? (arg! argc argc) c)))

; tous les classes des spécifications d'un changement de forme (prim 186)
(define (smirror-allows-specs? m specs)
  (if (not (and (not (int? specs)) (= (oop-class specs) cls-array)))
      0
      (let ((ok 1) (i 0))
        (while (and ok (< i (oop-size specs)))
          (let ((sp (oop-at specs i)))
            (if (or (int? sp) (!= (oop-class sp) cls-array) (< (oop-size sp) 1)
                    (not (smirror-allows? m (oop-at sp 0))))
                (set! ok 0)))
          (set! i (+ i 1)))
        ok)))

; nouvelle instance de StructureMirror (seul le runtime en crée)
(define (smirror-new parent classes)
  (let ((o (oop-alloc (smirror-class) fmt-ptr (class-fixed (smirror-class)))))
    (oop-at-put! o 0 parent)
    (oop-at-put! o 1 classes)
    (oop-at-put! o 2 st-false)
    o))

; prims 303-306 (groupe de 47-reflect)
(define (smirror-prim! n argc)
  (let ((rcv (arg! argc 0)))
    (cond
      ((= n 303)
       ; StructureMirror class>>primSystem : la racine, la première fois seulement (nil ensuite)
       (cond ((or (!= rcv (smirror-class)) (< (class-fixed rcv) 3)) 0)
             (st-smirror-given (prim-return! argc st-nil))
             (else
              (gc-ensure! 256)
              (set! st-smirror (smirror-new st-nil st-nil))
              (set! st-smirror-given 1)
              (prim-return! argc st-smirror))))
      ((= n 304)
       ; StructureMirror>>primAttenuate: classes (Array de classes, ou nil) → miroir atténué
       (let ((a (arg! argc 1)))
         (if (and (smirror? rcv) (smirror-allows-chain? rcv)
                  (or (= a st-nil) (and (not (int? a)) (= (oop-class a) cls-array))))
             (begin
               (gc-ensure! (+ 256 (* 8 (if (= (arg! argc 1) st-nil) 0 (oop-size (arg! argc 1))))))
               (let ((src (arg! argc 1)))
                 (let ((copy (if (= src st-nil) st-nil (array-new (oop-size src)))) (i 0))
                   (if (!= copy st-nil)
                       (while (< i (oop-size src))
                         (oop-at-put! copy i (oop-at src i))
                         (set! i (+ i 1))))
                   (prim-return! argc (smirror-new (arg! argc 0) copy)))))
             0)))
      ((= n 305)
       ; StructureMirror>>primRevoke : révoqué pour toujours (pas la racine)
       (if (and (smirror? rcv) (!= rcv st-smirror))
           (begin (oop-at-put! rcv 2 st-true) (prim-return! argc rcv))
           0))
      ((= n 306)
       ; StructureMirror>>primAllows: aClass (nil : opération sans classe) → booléen
       (let ((c (arg! argc 1)))
         (prim-return! argc (st-bool (and (smirror? rcv)
                                          (if (= c st-nil) (smirror-allows? rcv 0)
                                              (and (class-obj? c) (smirror-allows? rcv c))))))))
      ((= n 307)
       ; StructureMirror>>primUnsafeAt: i of: obj put: v (miroir brut) : écrit la case i (à partir de 1 :
       ; champs nommés puis indexés ; un octet pour un objet d'octets) sans aucun contrôle de structure
       ; (objet gelé, champ du runtime), dans les bornes de l'objet ; seulement la racine et dans une VM
       ; enfant (une panne y reste contenue) ; rend heap-verify (0 : tas cohérent)
       (let ((i (arg! argc 1)) (o (arg! argc 2)) (v (arg! argc 3)))
         (if (and (= rcv st-smirror) (!= st-smirror 0) vmw-child (= argc 3) (int? i) (not (int? o))
                  (>= (int-val i) 1) (<= (int-val i) (oop-size o)) (!= (oop-fmt o) fmt-free)
                  (or (!= (oop-fmt o) fmt-bytes) (and (int? v) (>= (int-val v) 0) (<= (int-val v) 255)))
                  (or (!= (oop-fmt o) fmt-words) (int? v)))
             (begin
               (cond ((= (oop-fmt o) fmt-bytes) (oop-byte-at-put! o (- (int-val i) 1) (int-val v)))
                     ((= (oop-fmt o) fmt-words) (store (+ o 24 (* 8 (- (int-val i) 1))) (int-val v)))
                     (else (oop-at-put! o (- (int-val i) 1) v)))
               (set! smirror-unsafe-count (+ smirror-unsafe-count 1))
               (prim-return! argc (st-int (heap-verify))))
             0)))
      ((= n 308)
       ; StructureMirror class>>primUnsafeCount : écritures brutes faites dans cette VM
       (prim-return! argc (st-int smirror-unsafe-count)))
      (else prim-unknown))))

(define smirror-unsafe-count 0)

; le miroir et ses ancêtres ne sont pas révoqués (atténuer un miroir révoqué ne donne rien)
(define (smirror-allows-chain? m)
  (let ((ok 1) (done 0) (k 0))
    (while (and ok (not done))
      (cond ((or (not (smirror? m)) (> k 64)) (set! ok 0))
            ((= m st-smirror) (set! done 1))
            ((= (oop-at m 2) st-true) (set! ok 0))
            (else (set! m (oop-at m 0)) (set! k (+ k 1)))))
    ok))
