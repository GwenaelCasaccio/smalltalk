; Mandataires (épique #259, étape 1 : #261). La classe Proxy (noyau, 81-proxy.st) n'a ni
; superclasse ni méthode d'instance ; une instance [cible][gestionnaire] n'est faite que par la
; primitive proxyNew (Proxy class>>target:handler:). Tout envoi à un mandataire échoue à la
; recherche (il n'y a rien à trouver) et send-dnu! le confie au gestionnaire, activé directement :
; ni Message, ni case de pile de plus que l'envoi d'origine (le contexte de l'appelant n'a que la
; place de son envoi le plus profond). Le gestionnaire reçoit :
;   proxy: p target: t send: sel                              (envoi sans argument)
;   proxy: p target: t send: sel with: a [with: b [with: c]]  (1 à 3 arguments)
;   proxy: p target: t send: sel withArguments: tableau       (4 et plus : seul cas qui alloue)
; (la cible est passée : le gestionnaire est celui du mandataire, il l'aurait par targetOf:)
; La méthode du gestionnaire est activée par son code (une primitive ou une méthode rapide n'est
; pas exécutée : son code de repli l'est, même résultat). Le gestionnaire n'est jamais lui-même
; intercepté pour cet appel (c'est le receveur du nouveau contexte).
(define cls-proxy 0)
(define (proxy-class)
  (if (= cls-proxy 0) (set! cls-proxy (find-class "Proxy")))
  cls-proxy)
(define proxy-target 0)
(define proxy-handler 1)
; true : son gestionnaire accepte qu'une primitive en échec reçoive la cible à sa place
; (ProxyHandler>>allowsUnwrapping, lu à la création)
(define proxy-unwrap 2)
; cls-proxy est posé à la fin du chargement du noyau (55-world) : sans la classe (noyau réduit des
; conteneurs), rien n'est cherché
(define (proxy? o) (and (!= cls-proxy 0) (ptr? o) (= (oop-class o) cls-proxy)))

; primitive en échec (send!, stjit-send!) : les arguments qui sont des mandataires déballables
; remplacés par leur cible (#263), puis la primitive refaite une fois ; sinon, ou si elle échoue
; encore, le code de repli de la méthode (avec ce qui est alors sur la pile)
(define (prim-failed! argc)
  (if (and (!= cls-proxy 0) (proxy-unwrap-args! argc)
           (do-prim! (meth-prim prim-method) argc))
      0
      (activate! prim-method argc st-nil)))

; 1 si au moins un argument a été remplacé (mandataires de mandataires suivis jusqu'au bout)
(define (proxy-unwrap-args! argc)
  (let ((k 1) (changed 0))
    (while (<= k argc)
      (let ((v (arg! argc k)) (n 0))
        (while (and (proxy? v) (= (oop-at v proxy-unwrap) st-true) (< n 1000))
          (set! v (oop-at v proxy-target))
          (set! n (+ n 1)))
        (if n
            (begin (ctx-at-put! ip-ctx (arg-slot argc k) v) (set! changed 1))))
      (set! k (+ k 1)))
    changed))

; sélecteurs du gestionnaire, par nombre d'arguments (0 à 3, puis tableau) : Array racine
; (15-gc), refait au besoin (0 dans une image préservée : racine transitoire, 88-image)
(define proxy-sels 0)
(define (proxy-intercept-selector argc)
  (if (= proxy-sels 0)
      (let ((a (array-new 13)) (ch (find-class "CoreHandler")))
        (set! proxy-sels a)
        (oop-at-put! a 0 (st-symbol "proxy:target:send:"))
        (oop-at-put! a 1 (st-symbol "proxy:target:send:with:"))
        (oop-at-put! a 2 (st-symbol "proxy:target:send:with:with:"))
        (oop-at-put! a 3 (st-symbol "proxy:target:send:with:with:with:"))
        (oop-at-put! a 4 (st-symbol "proxy:target:send:withArguments:"))
        ; 5 : la classe CoreHandler (mandataires à cœur, 81-proxy.st) ; 6-12 : les sélecteurs que
        ; son gestionnaire traite lui-même (proxy-core-direct?)
        (oop-at-put! a 5 (if (= ch 0) st-nil ch))
        (oop-at-put! a 6 (st-symbol "identityHash"))
        (oop-at-put! a 7 (st-symbol "~~"))
        (oop-at-put! a 8 (st-symbol "perform:"))
        (oop-at-put! a 9 (st-symbol "perform:with:"))
        (oop-at-put! a 10 (st-symbol "perform:with:with:"))
        (oop-at-put! a 11 (st-symbol "perform:with:with:with:"))
        (oop-at-put! a 12 (st-symbol "perform:withArguments:"))))
  (oop-at proxy-sels (min argc 4)))

; mandataire à cœur (gestionnaire CoreHandler, 81-proxy.st) et sélecteur ordinaire : le message va
; droit au cœur, comme CoreHandler le ferait par perform: (le cœur ne rend jamais self : ses
; méthodes rendent proxy, vérifié par tests/sunit/proxytransparency.st)
(define (proxy-core-direct? h sel)
  (and (= (oop-class h) (oop-at proxy-sels 5))
       (let ((k 6) (ok 1))
         (while (and ok (<= k 12))
           (if (= sel (oop-at proxy-sels k)) (set! ok 0))
           (set! k (+ k 1)))
         ok)))

; rcv : le mandataire, sous ses argc arguments au sommet de la pile
(define (proxy-send! sel argc rcv)
  (let ((h (oop-at rcv proxy-handler)) (isel (proxy-intercept-selector argc)))
    (if (proxy-core-direct? (fwd h) sel)
        (begin
          (ctx-at-put! ip-ctx (- ip-sp (+ argc 1)) (fwd (oop-at rcv proxy-target)))
          (send! sel argc 0))
        (proxy-send-handler! h isel sel argc rcv))))

(define (proxy-send-handler! h isel sel argc rcv)
  (begin
    (let ((m (lookup (oop-class (fwd h)) isel)))
      (if (or (= m 0) (= m -1) (!= (meth-nargs m) (+ 3 (if (> argc 3) 1 argc))))
          ; gestionnaire qui ne répond pas au protocole (Proxy class>>target:handler: exige un
          ; ProxyHandler, qui y répond) : comme un message incompris
          (send-dnu-message! sel argc rcv)
          (begin
            (if (> argc 3) (proxy-pack-args! argc))
            (proxy-activate! m sel (if (> argc 3) 1 argc)))))))

; les argc arguments du sommet remplacés par un tableau
(define (proxy-pack-args! argc)
  (let ((a (array-new argc)) (i 0))
    (while (< i argc)
      (ctx-at-put! a i (oop-at ip-ctx (+ (- ip-sp argc) i)))
      (set! i (+ i 1)))
    (set! ip-sp (- ip-sp argc))
    (push! a)))

; active m (méthode du gestionnaire) : receveur le gestionnaire, arguments le mandataire, sa
; cible, le sélecteur, puis les n valeurs du sommet de la pile (au-dessus du mandataire) ; comme
; activate!
(define (proxy-activate! m sel n)
  (if (prof-counting?) (prof-call! m))
  (let ((base (- ip-sp n)))
    (set! ip-sp (- base 1))
    (ctx-save!)
    (let ((j (oop-at m m-jit)))
      (if (and (& j 1) (> j 3))
          (ctx-at-put! m m-jit (- j 2))
          (if (> j -1) (stjit-count! m j) (if opt-threshold (opt-sample! m j)))))
    (let ((nt (+ (meth-nargs m) (meth-ntemps m))))
      (let ((nn (+ c-fixed nt (meth-stack m))) (c 0))
        (ctx-alloc-into! c nn)
        (ctx-at-put! c c-sender ip-ctx)
        (ctx-at-put! c c-pc (st-int 0))
        (ctx-at-put! c c-sp (st-int (+ c-fixed nt)))
        (ctx-at-put! c c-method m)
        (let ((p (oop-at ip-ctx (- base 1))))
          (ctx-at-put! c c-rcv (fwd (oop-at p proxy-handler)))
          (ctx-at-put! c c-outer st-nil)
          (ctx-at-put! c c-fixed p)
          (ctx-at-put! c (+ c-fixed 1) (oop-at p proxy-target))
          (ctx-at-put! c (+ c-fixed 2) sel)
          (if n (mem-copy! (+ c (* 8 (+ 3 c-fixed 3))) (+ ip-ctx (* 8 (+ 3 base))) (* 8 n))))
        (set! ip-ctx c)
        (set! ip-pc 0)
        (set! ip-sp (+ c-fixed nt))
        (if (< c nur-lo) (ctx-cache!) (ctx-cache-young! m))))))

;  primitives 361-363 (groupe run-prim4!, 47-reflect)
;   361 proxyNew        Proxy class>>primTarget: t handler: h unwrap: b (h : un ProxyHandler)
;   362 proxyTargetOf   ProxyHandler>>targetOf: p : la cible, seulement pour le gestionnaire de p
;                       (un gestionnaire ne déballe que ses propres mandataires)
;   363 proxyHandlerOf  Proxy class>>handlerOf: p, Proxy class>>field: i of: p (genre 10 : outils,
;                       miroirs, écrivain d'image)
(define (proxy-prim! n argc)
  (let ((rcv (arg! argc 0)))
    (cond
      ((= n 361)
       (let ((hc (find-class "ProxyHandler")))
         (if (or (!= argc 3) (!= rcv (proxy-class)) (= hc 0) (not (ptr? (arg! argc 2)))
                 (not (vf-inherits? (oop-class (arg! argc 2)) hc)))
             0
             (begin
               (gc-ensure! 56)
               (let ((p (oop-alloc (proxy-class) fmt-ptr 3)))
                 (ctx-at-put! p proxy-target (arg! argc 1))
                 (ctx-at-put! p proxy-handler (arg! argc 2))
                 (ctx-at-put! p proxy-unwrap (st-bool (= (arg! argc 3) st-true)))
                 (prim-return! argc p))))))
      ((= n 362)
       (let ((p (arg! argc 1)))
         (if (and (= argc 1) (proxy? p) (fwd-same? (oop-at p proxy-handler) rcv))
             (prim-return! argc (oop-at p proxy-target))
             0)))
      ((= n 363)
       (cond
         ((and (= argc 1) (= rcv (proxy-class)) (proxy? (arg! argc 1)))
          (prim-return! argc (oop-at (arg! argc 1) proxy-handler)))
         ; Proxy class>>field: i of: p : le champ i (1-3) du mandataire, tel quel (l'écrivain d'image)
         ((and (= argc 2) (= rcv (proxy-class)) (int? (arg! argc 1)) (proxy? (arg! argc 2))
               (>= (int-val (arg! argc 1)) 1) (<= (int-val (arg! argc 1)) 3))
          (prim-return! argc (oop-at (arg! argc 2) (- (int-val (arg! argc 1)) 1))))
         (else 0)))
      (else prim-unknown))))
