; Interruptions de la VM (signaux, touche d'interruption, `raise`) livrées au code Smalltalk.
;
; La VM n'appelle un handler qu'entre `(sti)` et `(cli)`, c'est-à-dire dans la fenêtre placée en
; tête de la boucle de `run!`, entre deux bytecodes : le runtime est alors cohérent (pas de GC en
; cours, aucun objet gardé dans une variable Lisp). `st-on-irq` injecte au-dessus du contexte actif
; un contexte de la méthode trampoline :
;     self handleInterrupt: n. pop. IRQ_RETURN
; (receveur = `st-irq-rcv`). IRQ_RETURN rend la main au contexte interrompu sans rien empiler : le
; code interrompu reprend exactement là où il était.
;
; Masque Smalltalk : posé à l'injection, levé par IRQ_RETURN, par `primInterruptMask: false`, ou
; quand un déroulement (prim 122) abandonne un contexte trampoline. Les vecteurs reçus pendant le
; masquage sont relevés (`raise`) au démasquage. Le handler Smalltalk peut démasquer plus tôt.
;
; Prims : 158 `primInterrupt: n enable: bool` (receveur = destinataire de handleInterrupt:),
; 159 `primInterruptMask: bool` (vrai = masqué, renvoie l'ancien), 160 `primInterruptKey: ev`
; (touche qui lève SIGINT, nil = aucune ; renvoie l'ancienne), 161 `primRaise: n` (interruption
; logicielle), 162 `primInterrupted` (UserInterrupt non traitée : `^C Interrupted` et retour au
; prompt du REPL, sinon message, pile d'appels et `trap 9`), 163 `primQuit` (arrête le REPL).

(define irq-vectors 32)
(define st-irq-rcv 0)
(define st-irq-method 0)
(define st-irq-mask 0)
(define st-irq-pending 0)
(define st-irq-key 0)
; 162 a signalé une UserInterrupt non traitée ; 163 : SystemExit (le REPL s'arrête)
(define st-interrupted 0)
(define st-quit 0)
; Ctrl-C, touche d'interruption du REPL pendant une évaluation
(define ctrl-c-key (+ 99 (<< 4 24)))

(define (st-irq-key! k)
  (set! st-irq-key k)
  (set-irq-key k))

(define (st-irq-trampoline!)
  (if (= st-irq-method 0)
      (let ((a (asm-new 1 0)))
        (asm-op! a op-push-self 0 0)
        (asm-op! a op-push-temp 0 0)
        (asm-op! a op-send (asm-lit! a (st-symbol "handleInterrupt:")) 1)
        (asm-op! a op-pop 0 0)
        (asm-op! a op-irq-return 0 0)
        (set! st-irq-method (asm-finish! a (st-symbol "interrupt") cls-object)))))

; handler de la VM (appelé dans la fenêtre de `run!`, IF = 0)
(define (st-on-irq n)
  (if (or st-irq-mask (= st-irq-rcv 0))
      (set! st-irq-pending (| st-irq-pending (<< 1 n)))
      (begin
        (gc-ensure! 1024)
        (ctx-save!)
        (let ((c (new-context st-irq-method st-irq-rcv ip-ctx st-nil)))
          (oop-at-put! c c-fixed (st-int n))
          (ctx-load! c))
        (set! st-irq-mask 1))))

; lève le masque et relève les vecteurs reçus entre-temps (livrés à la prochaine fenêtre)
(define (st-irq-unmask!)
  (set! st-irq-mask 0)
  (if st-irq-pending
      (let ((n 0))
        (while (< n irq-vectors)
          (if (& st-irq-pending (<< 1 n)) (raise n))
          (set! n (+ n 1)))
        (set! st-irq-pending 0))))

; démasquage par le processus lui-même (IRQ_RETURN, primInterruptMask: false) : la bascule vers un
; processus plus prioritaire réveillé pendant le masquage (sched-preempt!, 46-sched) a lieu ici ;
; pas dans st-irq-unmask!, appelé aussi par sched-switch!
(define (st-irq-unmask-preempt!)
  (st-irq-unmask!)
  (if st-preempt-due
      (begin (set! st-preempt-due 0) (sched-preempt!))))
; IRQ_RETURN : retour au contexte interrompu, sans valeur
(define (st-irq-return!)
  (let ((sender (oop-at ip-ctx c-sender)))
    (oop-at-put! ip-ctx c-sender st-nil)
    (ctx-load! sender)
    (st-irq-unmask-preempt!)))

; déroulement de `from` jusqu'à `to` (exclu) : un trampoline abandonné lève le masque
(define (st-irq-unwinding! from to)
  (let ((c from))
    (while (and (!= c to) (!= c st-nil))
      (if (= (oop-at c c-method) st-irq-method) (st-irq-unmask!))
      (set! c (oop-at c c-sender)))))

(define (irq-vector? v) (and (int? v) (>= (int-val v) 0) (< (int-val v) irq-vectors)))

(define (run-prim6! n argc)
  (let ((rcv (arg! argc 0)))
    (case n
      ((158)
       (let ((v (arg! argc 1)) (on (arg! argc 2)))
         (if (and (irq-vector? v) (or (= on st-true) (= on st-false)))
             (begin
               (st-irq-trampoline!)
               (set! st-irq-rcv rcv)
               (if (= on st-true) (set-handler (int-val v) st-on-irq) (set-handler (int-val v) -1))
               (prim-return! argc rcv))
             0)))
      ((159)
       (let ((on (arg! argc 1)) (old st-irq-mask))
         (if (or (= on st-true) (= on st-false))
             (begin
               (if (= on st-true) (set! st-irq-mask 1) (st-irq-unmask!))
               (prim-return! argc (st-bool old))
               (if (= on st-false) (st-irq-unmask-preempt!))
               1)
             0)))
      ((160)
       (let ((k (arg! argc 1)) (old (if st-irq-key (st-int st-irq-key) st-nil)))
         (cond ((= k st-nil) (st-irq-key! 0) (prim-return! argc old))
               ((and (int? k) (> (int-val k) 0)) (st-irq-key! (int-val k)) (prim-return! argc old))
               (else 0))))
      ((161)
       (let ((v (arg! argc 1)))
         (if (irq-vector? v)
             (begin (raise (int-val v)) (prim-return! argc rcv))
             0)))
      ((162)
       (repl-color! "33")
       (st-puts (if repl-mode "^C Interrupted" "Interrupted"))
       (st-putc 10)
       (if (not repl-mode) (st-backtrace))
       (repl-color! "0")
       (if repl-mode
           (begin (st-abort! 1) (set! st-interrupted 1) (prim-return! argc st-nil))
           (st-fatal! 9)))
      ((163) (set! st-quit 1) (prim-return! argc st-nil))
      (else prim-unknown))))

; --- aiguillage des primitives : chaque groupe run-primK! traite ses numéros et rend
; prim-unknown pour les autres. Le groupe d'un numéro est appris à sa première exécution (essai
; des groupes dans l'ordre) puis retenu dans prim-group (0 = pas encore vu).
(define prim-max 512)
(define prim-group 0)
(define prim-groups 0)
; groupe des primitives sans autorité (genre 0) déjà vues, 0 pour les autres : appel direct depuis le
; code traduit (31-stjit : stjit-prim!), sans contrôle d'autorité ni de numéro
(define prim-direct 0)

(define (prim-group-learn! n k)
  (aset! u8 prim-group n k)
  (if (= (prim-genre-of n) 0) (aset! u8 prim-direct n k)))

(define (prim-dispatch-init!)
  (set! prim-group (malloc prim-max))
  (set! prim-direct (malloc prim-max))
  (let ((i 0))
    (while (< i prim-max)
      (aset! u8 prim-group i 0)
      (set! i (+ i 1))))
  (set! prim-groups (malloc (* 8 12)))
  (aset! prim-groups 1 run-prim!)
  (aset! prim-groups 2 run-prim2!)
  (aset! prim-groups 3 run-prim3!)
  (aset! prim-groups 4 run-prim4!)
  (aset! prim-groups 5 run-prim5!)
  (aset! prim-groups 6 run-prim6!)
  (aset! prim-groups 7 run-prim7!)
  (aset! prim-groups 8 run-prim8!)
  (aset! prim-groups 9 run-prim9!)
  (aset! prim-groups 10 run-prim10!)
  (aset! prim-groups 11 run-prim11!))

(prim-dispatch-init!)

; primitive n dont le dernier des argc arguments est une capacité vérifiée : exécutée sans elle
(define (run-prim-with-capa! n argc)
  (set! ip-sp (- ip-sp 1))
  (let ((r (run-prim-group! n (- argc 1))))
    (if (= r 0) (set! ip-sp (+ ip-sp 1)))
    r))

; groupe de la primitive n (appris à sa première exécution)
(define (run-prim-group! n argc)
  (let ((g (if (and (> n 0) (< n prim-max)) (aref u8 prim-group n) 0)))
    (if (> g 0)
        (call (aref prim-groups g) n argc)
        (let ((r prim-unknown) (k 1))
          (while (and (= r prim-unknown) (<= k 11))
            (set! r (call (aref prim-groups k) n argc))
            (if (and (!= r prim-unknown) (> n 0) (< n prim-max)) (prim-group-learn! n k))
            (set! k (+ k 1)))
          (if (= r prim-unknown) 0 r)))))

; exécute la primitive n : 1 si réussie, 0 si elle échoue ou n'existe pas
(define (run-prim-dispatch! n argc)
  ; transférés (becomeForward: paresseux) : receveur et arguments suivis avant la primitive
  (if fwd-live (fwd-fix-stack! (+ argc 1)))
  (let ((g (if (and (> n 0) (< n prim-max)) (aref u8 prim-group n) 0)))
    (cond
     ; conteneur : primitives refusées (terminal, interruptions, fichiers…) : la primitive échoue
     ; VmWorld scellé (st/58-vmworld.lisp) : mêmes refus qu'un monde scellé
     ((and vmw-sealed (vmw-sealed-denied? n)) 0)
     ; primitive sans autorité (genre 0, le cas courant) : ni port, ni capacité, ni refus d'un vat
     ((and (> g 0) (= (prim-genre-of n) 0)) (call (aref prim-groups g) n argc))
     ; port de primitives du processus (26-ports) : il répond à la place d'une primitive d'autorité
     ((port-wanted? n) (port-dispatch! n argc))
     ; capacité explicite (plan « sans globales, primitives explicites », étape 3) : une primitive
     ; d'autorité appelée avec une Capability en dernier argument ne dépend que d'elle (genre permis,
     ; pas révoquée) ; la capacité est retirée de la pile pendant la primitive, remise si elle échoue
     ; (le repli de la méthode la retrouve)
     ((and (> (prim-genre-of n) 0) (> argc 0) (capa? (arg! argc argc)))
      (if (capa-allows? (arg! argc argc) (prim-genre-of n)) (run-prim-with-capa! n argc) 0))
     ; processus d'un vat léger : primitives d'autorité refusées (24-vatsym)
     ; sauf sous un grant: d'une capacité qui permet son genre (25-capability)
     ((and st-in-vat (vat-denied? n) (not (cap-granted? (vat-denied? n)))) (vat-deny-note! n) 0)
     ((> g 0) (call (aref prim-groups g) n argc))
     (else
      (let ((r prim-unknown) (k 1))
        (while (and (= r prim-unknown) (<= k 11))
          (set! r (call (aref prim-groups k) n argc))
          (if (and (!= r prim-unknown) (> n 0) (< n prim-max)) (prim-group-learn! n k))
          (set! k (+ k 1)))
        (if (= r prim-unknown) 0 r))))))