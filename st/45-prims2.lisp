; Primitives du noyau Smalltalk (suite de 40-prims) :
;   30 hash (String/Symbol) 31 primEquals: 34 asSymbol 35 Symbol>>asString 52 primPutString:
;   60 Character class>>value: 71 superclass 72 name 73 soleInstance 74 subclass: 75 canUnderstand:
;   77 instanceVariableNames: 80 Smalltalk at:put: 81 at: 82 includesKey:
;   90 primError: 91 primDnu: 92 primBacktrace 93 gc (collecte forcée) 95 shallowCopy 96 primReplaceFrom:to:with:startingAt:
; Les primitives qui allouent appellent d'abord `gc-ensure!` puis relisent leurs arguments.

(define tmp-sb 0)

; copie temporaire (valide jusqu'au prochain appel) d'un objet d'octets, terminée par 0
(define (oop-cstr o)
  (if (= tmp-sb 0) (set! tmp-sb (sb-new)))
  (sb-reset! tmp-sb)
  (sb-putn! tmp-sb (+ o 24) (oop-size o))
  (sb-str tmp-sb))

(define (bytes-obj? o) (and (ptr? o) (= (oop-fmt o) fmt-bytes)))

; djb2 sur 30 bits (= djb2 sur 32 bits masqué : 2^30 divise 2^32)
(define (bytes-hash o) (& (mem-hash (+ o 24) (oop-size o)) 1073741823))

(define (bytes-equal? a b)
  (and (= (oop-class a) (oop-class b)) (= (oop-size a) (oop-size b))
       (= (mem-cmp (+ a 24) (+ b 24) (oop-size a)) 0)))

; classe ou métaclasse
(define (class-obj? o)
  (and (ptr? o) (or (= (oop-class o) cls-metaclass) (= (oop-class (oop-class o)) cls-metaclass))))

; nombre de champs fixes avant la partie indexable
(define (fixed-of o) (if (= (oop-fmt o) fmt-bytes) 0 (class-fixed (oop-class o))))

(define (copy-elements! dst d0 src s0 n)
  (if (> n 0)
      (if (= (oop-fmt dst) fmt-bytes)
          (mem-copy! (+ dst 24 d0) (+ src 24 s0) n)
          (begin
            (mem-copy! (+ dst 24 (* 8 d0)) (+ src 24 (* 8 s0)) (* 8 n))
            ; barrière : un ancien objet à pointeurs qui reçoit une copie peut désigner des jeunes
            (if (and (= (oop-fmt dst) fmt-ptr) (< dst nur-lo)) (begin (remember-range! dst (+ dst 24 (* 8 d0)) (* 8 n)) (gc-regray! dst)))))))

; vecteur des mots séparés par des blancs
(define (split-words s)
  (let ((v (vec-new)) (b (sb-new)) (i 0))
    (while (aref u8 s i)
      (if (= (aref u8 s i) 32)
          (if (> (sb-len b) 0) (begin (vec-push! v (strdup (sb-str b))) (sb-reset! b)))
          (sb-putc! b (aref u8 s i)))
      (set! i (+ i 1)))
    (if (> (sb-len b) 0) (vec-push! v (strdup (sb-str b))))
    v))

(define (run-prim2! n argc)
  (let ((rcv (arg! argc 0)))
    (case n
      ((30) (if (bytes-obj? rcv) (prim-return! argc (st-int (bytes-hash rcv))) 0))
      ((31)
       ; un mandataire en argument : échec, la primitive est refaite avec sa cible (33-proxy) ou le
       ; repli répond
       (let ((o (arg! argc 1)))
         (if (proxy? o)
             0
             (prim-return! argc (st-bool (and (bytes-obj? rcv) (bytes-obj? o) (bytes-equal? rcv o)))))))
      ((34)
       (if (bytes-obj? rcv)
           (begin
             (gc-ensure! (+ 64 (oop-size rcv)))
             ; dans un processus d'un vat qui a sa table : le symbole du vat (24-vatsym)
             (let ((tb (active-vat-symbols)))
               (if (= tb 0)
                   (prim-return! argc (st-symbol (oop-cstr (arg! argc 0))))
                   (begin
                     (gc-ensure! (vsym-room tb (oop-size (arg! argc 0))))
                     (set! tb (active-vat-symbols))
                     (prim-return! argc (vsym-intern tb (oop-cstr (arg! argc 0))))))))
           0))
      ((35)
       (if (bytes-obj? rcv)
           (begin
             (gc-ensure! (+ 64 (oop-size rcv)))
             (let ((src (arg! argc 0)))
               (let ((s (new-sized cls-string (oop-size src))))
                 (copy-elements! s 0 (arg! argc 0) 0 (oop-size (arg! argc 0)))
                 (prim-return! argc s))))
           0))
      ((52)
       (if (bytes-obj? (arg! argc 1)) (begin (st-put-str (arg! argc 1)) (prim-return! argc rcv)) 0))
      ((60)
       (let ((v (arg! argc 1)))
         (if (and (int? v) (>= (int-val v) 0) (< (int-val v) 1114112))
             (begin
               (gc-ensure! 64)
               (prim-return! argc (st-char (int-val (arg! argc 1)))))
             0)))
      ((71) (if (class-obj? rcv) (prim-return! argc (class-super rcv)) 0))
      ((72) (if (class-obj? rcv) (prim-return! argc (class-name rcv)) 0))
      ((73) (if (class-obj? rcv) (prim-return! argc (oop-at rcv cls-this)) 0))
      ((74)
       ; pas de sous-classe de Context ni de Process : leurs instances ne naissent que du runtime
       (if (and (smirror-ok? argc 2 rcv) (class-obj? rcv) (bytes-obj? (arg! argc 1))
                (not (vf-inherits? rcv cls-context)) (not (vf-inherits? rcv (process-class)))
                (not (and (!= (smirror-class) 0) (vf-inherits? rcv (smirror-class))))
                (not (and (!= (vatsyms-class) 0) (vf-inherits? rcv (vatsyms-class))))
                (not (and (!= (capa-class) 0) (vf-inherits? rcv (capa-class))))
                (not (and (!= (pcell-class) 0) (vf-inherits? rcv (pcell-class)))))
           (begin
             (gc-ensure! 4096)
             (let ((name (oop-cstr (arg! argc 1))) (super (arg! argc 0)))
               (let ((c (find-class name)))
                 (cond
                   ; une classe du runtime ne se redéfinit pas sous une autre superclasse
                   ((and (!= c 0) (!= (class-super c) super) (shape-fixed? c)) 0)
                   (else
                    (if (or (= c 0) (!= (class-super c) super))
                        (set! c (class-define! name super)))
                    (prim-return! argc c))))))
           0))
      ((75)
       (if (and (class-obj? rcv) (bytes-obj? (arg! argc 1)))
           (prim-return! argc (st-bool (lookup rcv (arg! argc 1))))
           0))
      ((77)
       (if (and (smirror-ok? argc 2 rcv) (class-obj? rcv) (bytes-obj? (arg! argc 1)))
           (begin
             (gc-ensure! 4096)
             (if (class-add-ivars! (arg! argc 0) (split-words (oop-cstr (arg! argc 1))))
                 (prim-return! argc (arg! argc 0))
                 0))
           0))
      ((80)
       (if (bytes-obj? (arg! argc 1))
           (begin
             (gc-ensure! 4096)
             (global-define! (oop-cstr (arg! argc 1)) (arg! argc 2))
             (prim-return! argc (arg! argc 2)))
           0))
      ((81)
       (if (bytes-obj? (arg! argc 1))
           (let ((a (global-find (oop-cstr (arg! argc 1)))))
             (if a (prim-return! argc (oop-at a 1)) 0))
           0))
      ((82)
       (if (bytes-obj? (arg! argc 1))
           (prim-return! argc (st-bool (global-find (oop-cstr (arg! argc 1)))))
           0))
      ((90)
       (repl-color! "31")
       (st-puts "Error: ")
       (if (bytes-obj? (arg! argc 1)) (st-put-str (arg! argc 1)))
       (st-putc 10)
       (st-backtrace)
       (repl-color! "0")
       (if repl-mode
           (begin (st-abort! 1) (prim-return! argc st-nil))
           (st-fatal! 9)))
      ((91)
       (repl-color! "31")
       (st-puts "doesNotUnderstand: ")
       (put-class-name! (oop-class rcv))
       (st-puts ">>")
       (st-put-str (oop-at (arg! argc 1) 0))
       (st-putc 10)
       (st-backtrace)
       (repl-color! "0")
       (if repl-mode
           (begin (st-abort! 1) (prim-return! argc st-nil))
           (st-fatal! 3)))
      ((92) (st-backtrace) (prim-return! argc rcv))
      ((95)
       (cond
         ((imm? rcv) (prim-return! argc rcv))
         ((runtime-made? rcv) 0)
         (else
          ; travail borné du GC seulement : sans place, échec (repli : collecte en Smalltalk)
          (let ((bytes (+ 24 (* 8 (data-words (oop-fmt rcv) (oop-size rcv))))))
            (cond ((> bytes (- sth-max sth-base)) 0)
                  ((= (gc-ensure-bounded! bytes) 0) 0)
                  (else
                   (let ((o (arg! argc 0)))
                     (let ((c (oop-alloc (oop-class o) (oop-fmt o) (oop-size o))))
                       (copy-elements! c 0 (arg! argc 0) 0 (oop-size (arg! argc 0)))
                       (prim-return! argc c)))))))))
      ((96)
       (let ((s (arg! argc 1)) (e (arg! argc 2)) (src (arg! argc 3)) (ss (arg! argc 4)))
         (if (and (ptr? rcv) (ptr? src) (int? s) (int? e) (int? ss) (not (frozen? rcv))
                  (= (oop-fmt rcv) (oop-fmt src)) (!= (oop-fmt rcv) fmt-words))
             (let ((cnt (+ 1 (- (int-val e) (int-val s)))))
               (if (and (>= cnt 0) (>= (int-val s) 1) (>= (int-val ss) 1)
                        (<= (- (int-val e) 0) (- (oop-size rcv) (fixed-of rcv)))
                        (<= (+ (int-val ss) (- cnt 1)) (- (oop-size src) (fixed-of src))))
                   (begin
                     (barrier! rcv)
                     (copy-elements! rcv (+ (fixed-of rcv) (- (int-val s) 1)) src (+ (fixed-of src) (- (int-val ss) 1)) cnt)
                     (prim-return! argc rcv))
                   0))
             0)))
      ((364)
       ; primWord64At: i (objet d'octets) : le mot de 64 bits petit-boutiste des octets i à i+7 ;
       ; échoue (repli : le même mot, en grand entier) s'il ne tient pas dans un SmallInteger positif
       (let ((i (arg! argc 1)))
         (if (and (bytes-obj? rcv) (int? i) (>= (int-val i) 1) (<= (+ (int-val i) 7) (oop-size rcv)))
             (let ((v (load (+ rcv (+ 23 (int-val i))))))
               (if (and (>= v 0) (fits-int? v)) (prim-return! argc (st-int v)) 0))
             0)))
      ((365)
       ; primWord64At: i put: v : écrit les 8 octets petit-boutistes de v (SmallInteger positif ou nul ;
       ; sinon échoue, le repli écrit un grand entier ou refuse) ; rend v
       (let ((i (arg! argc 1)) (v (arg! argc 2)))
         (if (and (bytes-obj? rcv) (not (frozen? rcv)) (int? i) (int? v) (>= (int-val v) 0)
                  (>= (int-val i) 1) (<= (+ (int-val i) 7) (oop-size rcv)))
             (begin
               (barrier! rcv)
               (store (+ rcv (+ 23 (int-val i))) (int-val v))
               (prim-return! argc v))
             0)))
      ((97)
       ; avec un argument (ProxyHandler>>identityHashOf:) : celui de l'argument, sans lui envoyer de
       ; message (un mandataire, 33-proxy)
       (let ((o (if (= argc 1) (arg! argc 1) rcv)))
         (if (imm? o)
             (prim-return! argc (st-int (if (int? o) (int-val o) (>>> o 3))))
             (prim-return! argc (st-int (oop-oid o))))))
      ((93) (gc-full!) (prim-return! argc (arg! argc 0)))
      ((349)
       ; Smalltalk primGcStep: état → une tranche bornée d'une collecte complète (Smalltalk gc).
       ; nil : pas encore commencée ; un cycle en cours d'avant l'appel est d'abord fini par tranches,
       ; puis la nursery est vidée dans l'ancien tas (rend -1) ; -1 : un cycle neuf
       ; commence (comme gc! ; un objet alloué entre-temps est neuf, il ne désigne aucun mort) et le
       ; nombre de cycles à dépasser est rendu. -2 : voir plus bas. Un entier : une tranche de plus ; true quand ce cycle
       ; est fini.
       (let ((t (arg! argc 1)) (c0 (gc-clock)))
         (cond ((= t st-nil)
                (if (= gc-phase 0)
                    (begin
                      (set! gc-full-steps-time 0)
                      (gc-minor-inner! 2)
                      (gc-full-step-time! c0)
                      (prim-return! argc (st-int -1)))
                    (begin (gc-full-step!) (prim-return! argc st-nil))))
               ; -3 : la dernière primitive d'allocation a-t-elle échoué faute de place ? true : le
               ; repli collecte et refait l'essai (deux fois de suite au plus) ; 2 : il compacte et
               ; refait l'essai (dernier) ; nil : toujours pas de place, essais épuisés (erreur) ;
               ; false : échec pour une autre raison
               ((= t (st-int -3))
                (let ((r (gc-alloc-retry!)))
                  (prim-return! argc (cond ((= r 1) st-true) ((= r 2) (st-int 2)) ((= r 0) st-false) (else st-nil)))))
               ; un Semaphore : signalé quand l'occupé franchit un seuil (alerte de mémoire basse,
               ; LowSpaceWatcher) ; -4 : plus aucun ; rend l'ancien (ou nil)
               ((or (= t (st-int -4)) (and (ptr? t) (= (oop-class t) (find-class "Semaphore"))))
                (let ((old low-space-sem))
                  (set! low-space-sem (if (= t (st-int -4)) 0 t))
                  (prim-return! argc (if old old st-nil))))
               ; -5 : plus longues pauses remises à zéro (Smalltalk resetGcPauses, étape 8.0)
               ((= t (st-int -5)) (gc-pause-reset!) (prim-return! argc st-true))
               ; -6 : tas compacté puis posé en segment commun (Smalltalk shareHeap : modèle d'une
               ; famille de copies, gems de la base objet #287 ; gc-share!, multicœur #226)
               ((= t (st-int -6)) (gc-share!) (prim-return! argc st-true))
               ; -2 : finir seulement le cycle en cours (Smalltalk finishGcCycle) ; true quand il n'y en a plus
               ((= t (st-int -2))
                (if (= gc-phase 0)
                    (prim-return! argc st-true)
                    (begin (gc-full-step!) (prim-return! argc (st-int -2)))))
               ((= t (st-int -1))
                (if (= gc-phase 0)
                    (begin (gc-start-cycle!) (gc-full-step-time! c0) (prim-return! argc (st-int gc-cycles)))
                    (begin (gc-full-step!) (prim-return! argc st-nil))))
               ((not (int? t)) 0)
               ((or (> gc-cycles (int-val t)) (= gc-phase 0))
                ; statistiques comme gc! (durée = celle des tranches) ; finalisations
                (set! gc-count (+ gc-count 1))
                (set! gc-t0 (- (gc-clock) gc-full-steps-time))
                (gc-note-time! (- (- sth-end sth-base) (old-free-bytes)))
                (gc-after!)
                (prim-return! argc st-true))
               ; t est un entier (ci-dessus), relu après la tranche
               (else (gc-full-step!) (gc-full-step-time! c0) (prim-return! argc (arg! argc 1))))))
      ; Smalltalk compact : collecte complète et compactage de l'ancien tas (les objets anciens bougent)
      ((266) (gc-compact-old!) (prim-return! argc (arg! argc 0)))
      ((265)
       ; Smalltalk primGcStats : #(collectes µs-total µs-max µs-dernière octets-copiés vivant taille-du-tas
       ; place-libre collectes-mineures µs-mineures µs-mineure-max octets-promus taille-de-l'eden
       ; cycles-incrémentaux µs-remarque-max compactages plus-grand-bloc-libre instructions-du-GC
       ; octets-rendus-par-le-dernier-cycle taille-maximale-de-l'ancien-tas croissances-de-l'ancien-tas
       ; occupé-en-%-du-maximum-après-le-dernier-cycle niveau-d'alerte réserve-de-secours-gardée
       ; plus-longues-pauses-en-instructions (7 genres, gc-pause!) plus-grand-ensemble-mémorisé
       ; octets-des-gros-objets-jeunes-rendus-par-la-mineure)
       (gc-ensure! 512)
       (let ((a (array-new 33)))
         (oop-at-put! a 32 (st-int by-freed))
         (let ((k 0))
           (while (< k gc-pause-kinds)
             (oop-at-put! a (+ 24 k) (st-int (gc-pause-max-at k)))
             (set! k (+ k 1))))
         (oop-at-put! a 31 (st-int gc-rs-max))
         (oop-at-put! a 23 (st-int (low-space-spare)))
         (oop-at-put! a 21 (st-int low-space-pct))
         (oop-at-put! a 22 (st-int low-space-level))
         (oop-at-put! a 17 (st-int gc-work-total))
         (oop-at-put! a 18 (st-int gc-freed-last))
         (oop-at-put! a 19 (st-int (- sth-max sth-base)))
         (oop-at-put! a 20 (st-int gc-grows))
         (oop-at-put! a 15 (st-int gc-compactions))
         (oop-at-put! a 16 (st-int (max (fl-largest) (- om-limit om-free))))
         (oop-at-put! a 13 (st-int gc-cycles))
         (oop-at-put! a 14 (st-int gc-remark-max))
         (oop-at-put! a 8 (st-int gc-minor-count))
         (oop-at-put! a 9 (st-int gc-minor-total))
         (oop-at-put! a 10 (st-int gc-minor-max))
         (oop-at-put! a 11 (st-int gc-promoted-total))
         (oop-at-put! a 12 (st-int (- eden-end eden-base)))
         (oop-at-put! a 0 (st-int gc-count))
         (oop-at-put! a 1 (st-int gc-time-total))
         (oop-at-put! a 2 (st-int gc-time-max))
         (oop-at-put! a 3 (st-int gc-time-last))
         (oop-at-put! a 4 (st-int gc-bytes-total))
         (oop-at-put! a 5 (st-int gc-live-last))
         (oop-at-put! a 6 (st-int (- sth-end sth-base)))
         (oop-at-put! a 7 (st-int (gc-free-bytes)))
         (prim-return! argc a)))
      (else prim-unknown))))
