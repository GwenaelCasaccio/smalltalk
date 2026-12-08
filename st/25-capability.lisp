; Capacités qui gardent les primitives refusées dans un vat léger (plan des applications en vats
; légers, étape 1).
;
; Un processus d'un vat léger n'a pas les primitives d'autorité (genre de la table des primitives, 21-primtable : sortie,
; globales, compilation, processus, tout le tas, appels système, terminal, Lisp, conteneurs). Une
; capacité les lui rend, par genre, pour le code de confiance qui s'exécute sous
; `cap grant: [ … ]` : le droit est de posséder la capacité, jamais un test « qui suis-je ».
;
; Une capacité est une instance de Capability `[parent kinds revoked]`, que seul le runtime crée (comme
; StructureMirror : basicNew, copie, écriture des champs, sous-classe, changement de forme refusés) :
; - la racine (`st-capa`) : tous les genres ; donnée une seule fois (prim 319, prise par le noyau au
;   chargement : `Capability system`) ;
; - atténuée (prim 342) : `parent` = celle dont elle vient, `kinds` = masque des genres permis (bit k
;   pour le genre k ; les droits ne font que se restreindre) ;
; - révocable (prim 343, pas la racine) : révoquée, elle et tout ce qui en vient ne valent plus rien.
;
; `Capability>>grant: aBlock` porte la primitive 345, qui échoue toujours : son code de repli évalue
; le bloc, et son cadre reste sur la pile pendant ce temps. Quand une primitive est refusée dans un
; vat, `cap-granted?` remonte la chaîne des cadres depuis le cadre actif : un cadre de `grant:` dont le
; receveur est une capacité valide qui permet le genre de la primitive la permet ; mais la remontée
; s'arrête (refus) au premier cadre dont la méthode est du **code d'un vat** (compilée contre la table
; de symboles d'un vat : bit `meta-vatcode` de sa méta, posé par les deux compilateurs) — un rappel du
; code du vat (bloc, méthode d'un objet du vat, gestionnaire d'exception) exécuté pendant un `grant:`
; de l'hôte n'en reçoit jamais les droits. Coût : rien sur le chemin chaud (seulement quand une
; primitive est refusée dans un vat).

(define st-capa 0)
(define st-capa-given 0)
(define cls-capa 0)
(define (capa-class)
  (if (= cls-capa 0) (set! cls-capa (find-class "Capability")))
  cls-capa)
(define (capa? o) (and (ptr? o) (!= (capa-class) 0) (= (oop-class o) (capa-class))))

; genres (colonne des genres de 21-primtable) ; capa-kind-never et au-delà : jamais rendus par une capacité
; (administration des vats et des miroirs : un vat reste subordonné à l'hôte)
(define capa-kind-never 10)
(define capa-all-kinds 1022)  ; bits 1 à 9

; bit 7 de la méta d'une CompiledMethod : code compilé pour un vat (meta-escaped ne sert qu'aux
; contextes)
(define meta-vatcode 128)
(define (method-vat-code? m) (& (load (+ m 16)) meta-vatcode))
(define (method-mark-vat-code! m) (store (+ m 16) (| (load (+ m 16)) meta-vatcode)))

; la capacité c (et ses ancêtres, non révoqués) permet le genre k
(define (capa-allows? c k)
  (let ((bit (<< 1 k)) (ok 1) (done 0) (n 0))
    (if (or (< k 1) (>= k capa-kind-never)) (set! ok 0))
    (while (and ok (not done))
      (cond ((or (not (capa? c)) (> n 64)) (set! ok 0))
            ((= (oop-at c 2) st-true) (set! ok 0))
            ((and (int? (oop-at c 1)) (= (& (int-val (oop-at c 1)) bit) 0)) (set! ok 0))
            ((= c st-capa) (set! done 1))
            (else (set! c (oop-at c 0)) (set! n (+ n 1)))))
    ok))

; la capacité et ses ancêtres ne sont pas révoqués
(define (capa-valid? c)
  (let ((ok 1) (done 0) (n 0))
    (while (and ok (not done))
      (cond ((or (not (capa? c)) (> n 64)) (set! ok 0))
            ((= (oop-at c 2) st-true) (set! ok 0))
            ((= c st-capa) (set! done 1))
            (else (set! c (oop-at c 0)) (set! n (+ n 1)))))
    ok))

; masque effectif (genres permis) de c, 0 si révoquée
(define (capa-mask c)
  (let ((m capa-all-kinds) (done 0) (n 0))
    (while (and (!= m 0) (not done))
      (cond ((or (not (capa? c)) (> n 64)) (set! m 0))
            ((= (oop-at c 2) st-true) (set! m 0))
            (else
             (if (int? (oop-at c 1)) (set! m (& m (int-val (oop-at c 1)))))
             (if (= c st-capa) (set! done 1) (begin (set! c (oop-at c 0)) (set! n (+ n 1)))))))
    m))

; un cadre de grant: sur la pile du processus actif, au-dessus de tout code d'un vat, permet le genre k
(define (cap-granted? k)
  (if (or (= st-capa 0) (< k 1) (>= k capa-kind-never))
      0
      (let ((c ip-ctx) (r -1))
        (while (= r -1)
          (if (not (and (ptr? c) (= (oop-class c) cls-context)))
              (set! r 0)
              (let ((m (oop-at c c-method)))
                (cond ((not (and (ptr? m) (= (oop-class m) cls-method))) (set! r 0))
                      ((method-vat-code? m) (set! r 0))
                      ((and (= (oop-at m m-prim) (st-int 345)) (capa-allows? (oop-at c c-rcv) k)) (set! r 1))
                      (else (set! c (oop-at c c-sender)))))))
        r)))

; nouvelle capacité (seul le runtime en crée)
(define (capa-new parent kinds)
  (let ((o (oop-alloc (capa-class) fmt-ptr (class-fixed (capa-class)))))
    (oop-at-put! o 0 parent)
    (oop-at-put! o 1 kinds)
    (oop-at-put! o 2 st-false)
    o))

; prims 319, 342-348 (groupe de 47-reflect)
(define (capa-prim! n argc)
  (let ((rcv (arg! argc 0)))
    (cond
      ((= n 319)
       ; Capability class>>primSystem : la racine, la première fois seulement (nil ensuite)
       (cond ((or (!= rcv (capa-class)) (< (class-fixed rcv) 3)) 0)
             (st-capa-given (prim-return! argc st-nil))
             (else
              (gc-ensure! 256)
              (set! st-capa (capa-new st-nil st-nil))
              (set! st-capa-given 1)
              (prim-return! argc st-capa))))
      ((= n 342)
       ; Capability>>primAttenuate: mask (SmallInteger, bits des genres) → capacité atténuée
       (let ((mask (arg! argc 1)))
         (if (and (capa? rcv) (capa-valid? rcv) (int? mask))
             (begin
               (gc-ensure! 256)
               (prim-return! argc (capa-new (arg! argc 0) (st-int (& (int-val (arg! argc 1)) capa-all-kinds)))))
             0)))
      ((= n 343)
       ; Capability>>revoke : révoquée pour toujours (pas la racine)
       (if (and (capa? rcv) (!= rcv st-capa))
           (begin (oop-at-put! rcv 2 st-true) (prim-return! argc rcv))
           0))
      ((= n 344)
       ; Capability>>primMask : genres effectivement permis (0 si révoquée)
       (if (capa? rcv) (prim-return! argc (st-int (capa-mask rcv))) 0))
      ; 345 : Capability>>grant: (repère : échoue toujours, le repli évalue le bloc)
      ((= n 345) 0)
      ((= n 346)
       ; CompiledMethod>>primMarkVatCode : marque la méthode comme code d'un vat (pour toujours ; ne
       ; retire que des droits : permise à tous) ; le compilateur Smalltalk l'appelle comme le Lisp
       (if (and (ptr? rcv) (= (oop-class rcv) cls-method))
           (begin (method-mark-vat-code! rcv) (prim-return! argc rcv))
           0))
      ((= n 347)
       ; CompiledMethod>>isVatCode
       (if (and (ptr? rcv) (= (oop-class rcv) cls-method))
           (prim-return! argc (st-bool (method-vat-code? rcv)))
           0))
      ((= n 348)
       ; Capability class>>primGranted: k → une primitive refusée du genre k serait-elle permise ici ?
       ; (hors d'un vat : vrai ; dans un vat : un grant: au-dessus de tout code d'un vat le permet)
       ; une question, pas un droit : pour vérifier avant d'agir (redémarrer un cadre après avoir
       ; déroulé la pile…)
       (let ((k (arg! argc 1)))
         (if (int? k)
             (prim-return! argc (st-bool (or (not st-in-vat) (cap-granted? (int-val k)))))
             0)))
      (else prim-unknown))))
