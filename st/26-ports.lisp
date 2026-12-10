; Ports de primitives (plan des primitives distantes, étape 2).
;
; Un processus peut avoir un port : un objet Smalltalk à qui le runtime confie ses primitives
; d'autorité (genres 1 à 9 de la table, 21-primtable) au lieu de les exécuter. Le port répond à la
; place de la primitive : il l'exécute (`aPrimitive value: r withArguments: args`), la refuse (il rend
; ce qu'elle rendrait en refusant, ou lève une erreur), l'enregistre, la simule ou l'envoie ailleurs.
; Un port n'ajoute jamais de droits : ce qu'il fait exécuter passe par les contrôles habituels (refus
; dans un vat, capacité, conteneur scellé).
;
; Le champ `port` du processus (15) tient une chaîne de cellules `PortCell [port outer imposed]`
; (outer : la cellule d'en dessous, ou nil). Seul le runtime crée une cellule (comme une Capability :
; basicNew, sous-classe, écriture des champs refusés) :
; - `PortCell class>>primPush: aPort on: aProcess` (prim 352) empile un port pour le processus
;   actif, ou, imposé, pour un processus neuf (jamais lancé) qui ne pourra pas le retirer ;
;   `primPop: aPort` (353) le dépile s'il est en haut et n'est pas imposé (usePort:during:) ;
; - un processus créé hérite de la chaîne de son créateur.
;
; Quand une primitive d'autorité est appelée et que le processus a un port, le runtime remplace
; l'appel par l'envoi `cellule dispatch: #(n méthode receveur arguments)` (PortCell>>dispatch:, qui
; porte la primitive 351 : elle échoue toujours, son code demande au port de répondre). Le cadre de
; dispatch: reste sur la pile pendant que le port répond : une primitive que le code du port appelle
; alors va au port d'en dessous (la cellule `outer`), ou s'exécute directement s'il n'y en a pas — pas
; de boucle. Le runtime le reconnaît en remontant les cadres (comme grant:, 25-capability) : un cadre
; de la méthode 351 dont le receveur est une cellule de la chaîne du processus. Coût sans port : la
; lecture d'un champ du processus, pour les seules primitives d'autorité.

(define proc-port 15)
; une cellule a-t-elle jamais été créée ? (sinon rien d'autre n'est regardé : une globale testée par
; toutes les primitives)
(define ports-used 0)
(define pcell-marker 351)
(define cls-pcell 0)
(define (pcell-class)
  (if (= cls-pcell 0) (set! cls-pcell (find-class "PortCell")))
  cls-pcell)
(define (pcell? o) (and (ptr? o) (!= o st-nil) (!= (pcell-class) 0) (= (oop-class o) (pcell-class))))

; chaîne des ports du processus p (nil sans port)
(define (proc-port-of p)
  (if (and (!= p 0) (> (oop-size p) proc-port)) (oop-at p proc-port) st-nil))
(define (proc-port-cell) (proc-port-of ip-proc))

(define (pcell-in-chain? cell top)
  (let ((c top) (r 0))
    (while (and (= r 0) (pcell? c))
      (if (= c cell) (set! r 1) (set! c (oop-at c 1))))
    r))

; cellule en vigueur pour une primitive appelée maintenant : celle du processus, ou, sous le cadre de
; dispatch: d'une cellule de sa chaîne (le code d'un port qui répond), celle d'en dessous ; nil : aucune
(define (port-effective-cell)
  (let ((top (proc-port-cell)))
    (if (not (pcell? top))
        st-nil
        (let ((c ip-ctx) (r -1))
          (while (= r -1)
            (if (not (and (ptr? c) (= (oop-class c) cls-context)))
                (set! r top)
                (let ((m (oop-at c c-method)) (k (oop-at c c-rcv)))
                  (if (and (ptr? m) (= (oop-class m) cls-method) (= (oop-at m m-prim) (st-int pcell-marker))
                           (pcell? k) (pcell-in-chain? k top))
                      (set! r (oop-at k 1))
                      (set! c (oop-at c c-sender))))))
          (if (pcell? r) r st-nil)))))

; la primitive n (genre 1 à 9) doit-elle aller à un port ?
(define (port-wanted? n)
  (and ports-used
       (let ((g (prim-genre-of n)))
         (and (> g 0) (< g capa-kind-never) (!= (proc-port-cell) st-nil) (pcell? (port-effective-cell))))))

; pile [rcv a1 … ak] → [cellule #(n méthode rcv #(a1 … ak))] puis envoi de dispatch: (une case de plus
; au plus, quand k = 0 : comme doesNotUnderstand:)
(define (port-dispatch! n argc)
  (gc-ensure! (* 8 (+ argc 16)))
  (let ((args (array-new argc)) (i 0))
    (while (< i argc)
      (ctx-at-put! args i (arg! argc (+ i 1)))
      (set! i (+ i 1)))
    (let ((info (array-new 4)))
      (ctx-at-put! info 0 (st-int n))
      (ctx-at-put! info 1 prim-method)
      (ctx-at-put! info 2 (arg! argc 0))
      (ctx-at-put! info 3 args)
      (set! ip-sp (- ip-sp (+ argc 1)))
      (push! (port-effective-cell))
      (push! info)
      (send! (st-symbol "dispatch:") 1 0)
      1)))

; nouvelle cellule (seul le runtime en crée)
(define (pcell-new port outer imposed)
  (set! ports-used 1)
  (let ((o (oop-alloc (pcell-class) fmt-ptr (class-fixed (pcell-class)))))
    (ctx-at-put! o 0 port)
    (ctx-at-put! o 1 outer)
    (ctx-at-put! o 2 (st-bool imposed))
    o))

; processus neuf : suspendu, jamais lancé (comme primSetVat:, 46-sched)
(define (proc-fresh? p)
  (and (proc-obj? p) (= (proc-state p) 4) (ptr? (oop-at p 0))
       (= (oop-at (oop-at p 0) c-pc) (st-int 0)) (= (oop-at (oop-at p 0) 0) st-nil)))

; processus visé par primPush:on: (nil : le processus actif)
(define (port-target p) (if (= p st-nil) ip-proc p))

; prims 351-354 (groupe de 47-reflect)
(define (port-prim! n argc)
  (let ((rcv (arg! argc 0)))
    (cond
      ; PortCell>>dispatch: : échoue toujours (son code demande au port de répondre ; le cadre marque
      ; la cellule dont le port répond)
      ((= n 351) 0)
      ((= n 352)
       ; PortCell class>>primPush: aPort on: aProcess : port empilé pour le processus actif (nil : lui),
       ; ou imposé à un processus neuf (il ne peut pas le retirer)
       (let ((p (port-target (arg! argc 2))))
         (if (and (= rcv (pcell-class)) (!= (arg! argc 1) st-nil) (proc-obj? p) (> (oop-size p) proc-port)
                  (or (= (arg! argc 2) st-nil) (proc-fresh? p)))
             (begin
               (gc-ensure! 64)
               (let ((c (pcell-new (arg! argc 1) (proc-port-of (port-target (arg! argc 2))) (!= (arg! argc 2) st-nil))))
                 (oop-at-put! (port-target (arg! argc 2)) proc-port c)
                 (prim-return! argc (arg! argc 1))))
             0)))
      ((= n 353)
       ; PortCell class>>primPop: aPort : dépilé s'il est en haut de la chaîne et n'est pas imposé
       (let ((c (proc-port-cell)))
         (if (and (= rcv (pcell-class)) (pcell? c) (= (oop-at c 0) (arg! argc 1)) (= (oop-at c 2) st-false))
             (begin (oop-at-put! ip-proc proc-port (oop-at c 1)) (prim-return! argc (arg! argc 1)))
             0)))
      ((= n 354)
       ; PortCell class>>primCurrent : le port en vigueur (sous un dispatch:, celui d'en dessous), nil
       (if (= rcv (pcell-class))
           (let ((c (port-effective-cell))) (prim-return! argc (if (pcell? c) (oop-at c 0) st-nil)))
           0))
      (else prim-unknown))))
