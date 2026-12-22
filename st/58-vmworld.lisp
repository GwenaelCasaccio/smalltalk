; Conteneurs en VM (plan des conteneurs en VM, étape 4) : un conteneur est une VM enfant, copie
; exacte de celle-ci (`VM_SPAWN` de la VM, comme `fork`), qui tourne par tranches dans cette VM
; (green) ou seule dans son fil (natif), sans jamais la bloquer. Côté Smalltalk : `VmWorld`
; (st/kernel/88-vmworld.st). Dixième groupe de primitives :
;   272 VmWorld class>>primSpawn: options  → numéro (≥ 1) dans le parent, 0 dans l'enfant, nil
;       (refusé dans un monde de 55-world, options fausses, capacité retirée)
;   273 primSend: id bytes: aString        → statut (0, ou -errno)
;   274 primReceive: id                    → String, ou statut négatif (-11 rien, -3 inconnu)
;   275 primState: id                      → bits VMS_* (1 vivant 2 garé 4 fini 8 mort en erreur
;       16 messages), ou -3
;   276 primKill: id                       → 0 ou -3
;   277 primFailure: id                    → message de mort d'un enfant, ou nil
;   278 primBudget: id n: n                → l'enfant peut faire n instructions puis se met en
;       pause (nil : sans limite) ; statut
;   279 primSeal                           → dans un enfant : scellé, pour toujours (pas de
;       modification des classes, méthodes, globales : mêmes primitives refusées que dans un monde
;       scellé de 55-world, world-sealed-denied?)
;   280 primCompileRequest: source         → (le noyau ne l'appelle plus : épique #299, étape 7f ; gardée pour les images de contrat 2) CompiledMethod du do-it (compilateur du runtime,
;       permis sous scellé : c'est ainsi que l'enfant scellé évalue les demandes), ou
;       #(ligne message)
;   281 primLispUsed                       → heap-ptr (mémoire Lisp utilisée, octets)
;   282 primDie: code                      → l'enfant meurt (trap : 4 mémoire Lisp, 5 temps)
;   300 primVmOp: op args: texte           → op des VM enfants à argument texte (86
;       VM_PRIORITY, 87 VM_MAXVMS, 92 REPLICA_CLOCK) : son statut ; 91 MEM_DIGEST : empreinte de la mémoire
;       de cette VM (texte ignoré) ; autre op refusée (échec)
; Dans l'enfant, juste après la copie : seul le processus qui a fait la copie reste (il devient
; le principal) ; les autres (bureau, shells, calculs…), le processus idle, l'attente de
; l'entrée et la touche d'interruption sont oubliés (l'enfant n'a ni terminal ni fichiers).

(define vmw-op-spawn 76)
(define vmw-op-send 77)
(define vmw-op-recv 78)
(define vmw-op-state 79)
(define vmw-op-kill 80)
(define vmw-op-len 20)
(define vmw-op-fetch 21)
(define vmw-op-budget 81)
(define vmw-sealed 0)
; refusées dans un VmWorld scellé : celles d'un monde scellé (classes, méthodes, globales), le Lisp
; du runtime (miroirs, compilation, débogueur : ils contourneraient le scellé en écrivant dans la
; mémoire) et le profileur
; la prim 237 (StCompiler class>>primGlobalAt:create:) lit la liaison d'une globale existante : le
; compilateur Smalltalk de l'enfant en a besoin pour une évaluation, et c'est ce que tient déjà tout
; code compilé qui lit cette globale ; la primitive refuse elle-même d'en créer une sous scellé
; (épique #299, étape 7d)
(define (vmw-sealed-denied? n)
  (if (= n 237) (return 0))
  (or (world-sealed-denied? n) (= n 245) (= n 246) (and (>= n 247) (<= n 249)) (and (>= n 267) (<= n 270))))

; texte du numéro (tampon réutilisé)
(define vmw-num 0)
(define (vmw-id-str! id)
  (if (= vmw-num 0) (set! vmw-num (sb-new)))
  (set-sbuf-len! vmw-num 0)
  (sb-uint! vmw-num id)
  vmw-num)
(define (vmw-sys-id op id p l)
  (let ((b (vmw-id-str! id)))
    (sys op (sb-str b) (sb-len b) p l)))

; l'enfant : seul le processus actif reste, et devient le principal
; vrai dans une VM enfant (copiée ou démarrée depuis des fichiers) : miroir brut permis (23-structure)
(define vmw-child 0)
; l'ancien tas de l'enfant ramené à la taille de départ de l'hôte (gc-heap-initial, celle d'avant le
; tas extensible), ou à deux fois son occupé et deux nurseries (objectif à la Go, plus serré que
; celui de l'hôte : le noyau seul prend déjà les deux tiers de 16 Mo) : seulement si sa zone
; d'allocation (non copiée) est à la fin et qu'aucun balayage n'est déjà passé au-delà de son début ;
; sinon il garde la taille héritée. Un tas trois fois plus grand rendait la récursion sans fin d'un
; conteneur trois fois plus profonde, et sa mort (tas plein) neuf fois plus lente : chaque collecte
; mineure reparcourt les contextes anciens (88-vathostile au-delà de son délai)
(define (vmw-child-shrink!)
  (if (> gc-heap-initial 0)
      (let ((ne (max (max (+ sth-base gc-heap-initial)
                          (+ sth-base (+ (* 2 (- (- ol-free sth-base) fl-total)) (* 2 (- nur-hi nur-lo)))))
                     (+ ol-free (* 2 (- nur-hi nur-lo))))))
        (set! ne (+ sth-base (* 65536 (/ (+ (- ne sth-base) 65535) 65536))))
        (if (and (= ol-limit sth-end) (< ne sth-end) (<= ol-free ne) (or (!= gc-phase 2) (<= sw-pos ol-free)))
            (begin
              (set! sth-end ne)
              (set! ol-limit ne)
              (gc-reserve-setup!)
              (set! gc-trigger (if gc-eager sth-end (max (+ gc-want (* 2 (- nur-hi nur-lo))) (/ (old-free-bytes) 2)))))))))
(define (vmw-child-reset!)
  (set! vmw-child 1)
  ; un conteneur cloné ne grandit pas (la place réservée au-delà n'a pas été copiée) ; il repart de
  ; la taille de départ de l'hôte, pas de celle que l'hôte a atteinte (étape 7 du plan mémoire)
  (vmw-child-shrink!)
  (set! sth-max sth-end)
  ; l'alerte de mémoire basse n'est pas celle de l'hôte (LowSpaceWatcher resetAfterCopy)
  (set! low-space-sem 0)
  ; ni réserve de secours : le clone ne grandit pas
  (set! low-space-spare-on 0)
  ; un emballement y est mortel (low-space-notify!)
  (set! gc-runaway-fatal 1)
  ; ni optimiseur adaptatif (son processus n'est pas copié) ni profils des envois : ils changeraient
  ; la mémoire du conteneur au rythme du JIT (empreintes de deux conteneurs aux mêmes demandes :
  ; 89-replica) ; les versions déjà liées par l'hôte continuent de servir
  (set! opt-threshold 0)
  (set! opt-countdown 0)
  (set! opt-sem 0)
  (set! opt-qn 0)
  (set! stjit-profiling 0)
  (if st-procs
      (let ((i 0))
        (while (< i (oop-size st-procs))
          (let ((p (oop-at st-procs i)))
            (if (and (!= p st-nil) (!= p ip-proc))
                (begin
                  (proc-set-state! p 5)
                  (oop-at-put! st-procs i st-nil))))
          (set! i (+ i 1)))))
  (if (!= ip-proc 0) (oop-at-put! ip-proc 6 (st-int 1)))
  (set! st-idle-proc 0)
  (set! st-input-sem 0)
  (set! st-next-deadline 0)
  (st-irq-key! 0)
  (st-retune!))

; copie : options du Smalltalk, puis la mémoire Lisp utilisée [0, heap-ptr) sans les places libres
; de l'eden et de l'ancien tas, et la pile de la VM (depuis la fin du tas Lisp)
; mot w (chaîne Lisp) dans les options (chaîne Smalltalk), séparé par des espaces
(define (vmw-opt? opts w)
  (let ((n (oop-size opts)) (k (strlen w)) (i 0) (found 0))
    (while (and (not found) (<= (+ i k) n))
      (if (and (or (= i 0) (= (oop-byte-at opts (- i 1)) 32))
               (or (= (+ i k) n) (= (oop-byte-at opts (+ i k)) 32)))
          (let ((j 0))
            (while (and (< j k) (= (oop-byte-at opts (+ i j)) (load u8 (+ w j)))) (set! j (+ j 1)))
            (if (= j k) (set! found 1))))
      (set! i (+ i 1)))
    found))

; le texte est refait tant que heap-ptr a bougé en l'écrivant (tampon agrandi au-delà de la valeur
; notée : bloc que la copie n'a pas, rendu par elle avec un en-tête à 0)
(define (vmw-spawn! opts)
  (let ((b (sb-new)) (shared (vmw-opt? opts "shared")) (h -1))
    (while (!= h heap-ptr)
      (set! h heap-ptr)
      (sb-reset! b)
      (sb-putn! b (+ opts 24) (oop-size opts))
      (sb-putc! b 32) (sb-int! b h)
      (sb-putc! b 32) (sb-int! b (heap-end))
      (sb-putc! b 32) (sb-int! b om-free) (sb-putc! b 32) (sb-int! b om-limit)
      (if (< ol-free ol-limit)
          (begin (sb-putc! b 32) (sb-int! b ol-free) (sb-putc! b 32) (sb-int! b ol-limit)))
      (heap-reserved-skip! b))
    (let ((r (sys vmw-op-spawn (sb-str b) (sb-len b) 0 0)))
      (sb-free! b)
      ; option « shared » (modèle des conteneurs) : segment commun posé dans la copie (gc-share!)
      (if (= r 0) (begin (vmw-child-reset!) (if shared (gc-share!))))
      r)))

; empreinte de la mémoire de cette VM (op MEM_DIGEST, 91) : les zones d'une copie (vmw-spawn!)
(define (vmw-digest!)
  (let ((b (sb-new)))
    (sb-int! b heap-ptr)
    (sb-putc! b 32) (sb-int! b (heap-end))
    (sb-putc! b 32) (sb-int! b om-free) (sb-putc! b 32) (sb-int! b om-limit)
    (if (< ol-free ol-limit)
        (begin (sb-putc! b 32) (sb-int! b ol-free) (sb-putc! b 32) (sb-int! b ol-limit)))
    (heap-reserved-skip! b)
    (let ((r (sys 91 (sb-str b) (sb-len b) 0 0)))
      (sb-free! b)
      r)))

(define (vmw-str? o) (and (ptr? o) (= (oop-fmt o) fmt-bytes)))

; VM_SNAPSHOT (op 93, plan Croquet, étape 4) par primVmOp: 93 args: texte [data: octets] : `read …`
; rend les octets lus (chaîne), les autres un entier (statut) ; `append K` envoie ses octets
(define (vmw-snapshot-op! argc)
  (let ((t (arg! argc 2)) (d (if (= argc 3) (arg! argc 3) st-nil)))
    (if (or (not (vmw-str? t)) (= (oop-size t) 0) (and (!= d st-nil) (not (vmw-str? d))))
        0
        (let ((r (if (!= d st-nil)
                     (sys 93 (+ t 24) (oop-size t) (+ d 24) (oop-size d))
                     (sys 93 (+ t 24) (oop-size t) 0 0))))
          (if (or (< r 0) (!= (oop-byte-at t 0) 114))
              (prim-return! argc (st-int r))
              (begin
                ; le résultat attend dans la VM (sys_result) : rien à relire après la collecte
                (gc-ensure! (+ r 64))
                (let ((s (oop-alloc cls-string fmt-bytes r)))
                  (sys vmw-op-fetch (+ s 24) r 0 0)
                  (prim-return! argc s))))))))

; --- VmWorld démarré depuis des fichiers (VmWorld bootFrom:size:, prim 283) : l'enfant refait son
; système Smalltalk à vide (globales Lisp de l'instantané du premier om-init!, nouveau tas), charge
; les sources, puis sert les demandes par une boucle écrite en Lisp (le noyau réduit n'a ni Wire ni
; Job) : demande = un octet (e évaluer, l charger, s sceller, q quota) puis le texte ; réponse en
; Wire, comme VmWorld class>>serveParent ; premier message envoyé : le résultat du démarrage.
(define vmw-out 0)
(define vmw-booted 0)
(define vmw-op-watch 82)
(define vmw-lisp-mark 0)
(define vmw-lisp-quota 0)

; Wire (88-wire.st) : 0 nil 1 true 2 false 3 entier (zigzag) 4 chaîne 5 symbole 6 tableau
; 7 caractère 8 ByteArray 9 flottant (écriture la plus courte, 64 octets au plus) 10 grand entier
; (varint 2 × taille + signe, magnitude petit-boutiste) ; 11 fraction : seulement le code Smalltalk
(define (vmw-varint! b n)
  (while (>= n 128)
    (sb-putc! b (+ (mod n 128) 128))
    (set! n (/ n 128)))
  (sb-putc! b n))
(define (vmw-zigzag! b v)
  (let ((u (if (< v 0) (- (+ v 1)) v)))
    (let ((first (+ (* (mod u 64) 2) (if (< v 0) 1 0))) (r (/ u 64)))
      (if (= r 0)
          (sb-putc! b first)
          (begin (sb-putc! b (+ first 128)) (vmw-varint! b r))))))
(define (vmw-wire-bytes! b tag p n)
  (sb-putc! b tag)
  (vmw-varint! b n)
  (sb-putn! b p n))
(define (vmw-wire-cstr! b s) (vmw-wire-bytes! b 4 s (str-len s)))
; valeur Smalltalk : 1 si écrite, 0 si Wire ne sait pas la copier (le tampon est alors à reprendre)
(define (vmw-wire! b v d)
  (cond
    ((> d 64) 0)
    ((= v st-nil) (sb-putc! b 0) 1)
    ((= v st-true) (sb-putc! b 1) 1)
    ((= v st-false) (sb-putc! b 2) 1)
    ((int? v) (sb-putc! b 3) (vmw-zigzag! b (int-val v)) 1)
    ((float-value? v)
     (let ((k (fl-text! (float-bits v))))
       (sb-putc! b 9)
       (vmw-varint! b k)
       (sb-putn! b (+ fl-buf 8) k))
     1)
    ((large? v)
     (sb-putc! b 10)
     (vmw-varint! b (+ (* 2 (oop-size v)) (if (lg-neg? v) 1 0)))
     (sb-putn! b (+ v 24) (oop-size v))
     1)
    ; symbole non global (vat, module) : laissé au code Smalltalk (Wire class>>checkSymbol:)
    ((= (oop-class v) cls-symbol) (if (global-symbol? v) (begin (vmw-wire-bytes! b 5 (+ v 24) (oop-size v)) 1) 0))
    ((= (oop-class v) cls-string) (vmw-wire-bytes! b 4 (+ v 24) (oop-size v)) 1)
    ((= (oop-class v) cls-bytearray) (vmw-wire-bytes! b 8 (+ v 24) (oop-size v)) 1)
    ((= (oop-class v) cls-character) (sb-putc! b 7) (vmw-varint! b (int-val (oop-at v 0))) 1)
    ((= (oop-class v) cls-array)
     (sb-putc! b 6)
     (vmw-varint! b (oop-size v))
     (let ((i 0) (ok 1))
       (while (and ok (< i (oop-size v)))
         (set! ok (vmw-wire! b (oop-at v i) (+ d 1)))
         (set! i (+ i 1)))
       ok))
    (else 0)))

(define vmw-reply 0)
(define (vmw-reply-begin! n kind)
  (if (= vmw-reply 0) (set! vmw-reply (sb-new)))
  (set-sbuf-len! vmw-reply 0)
  (sb-putc! vmw-reply 6)
  (vmw-varint! vmw-reply n)
  (vmw-wire-bytes! vmw-reply 5 kind (str-len kind)))
; quota de mémoire Lisp dépassé par la demande : l'enfant meurt au lieu de répondre
(define (vmw-reply-send!)
  (if (and (> vmw-lisp-quota 0) (> (- heap-ptr vmw-lisp-mark) vmw-lisp-quota)) (trap 4))
  (vmw-sys-id vmw-op-send 0 (sb-str vmw-reply) (sb-len vmw-reply)))
(define (vmw-out-cstr) (sb-putc! vmw-out 0) (set-sbuf-len! vmw-out (- (sb-len vmw-out) 1)) (sb-str vmw-out))
(define (vmw-send-error! msg)
  (vmw-reply-begin! 3 "error")
  (vmw-wire-cstr! vmw-reply msg)
  (vmw-wire-bytes! vmw-reply 4 (sb-str vmw-out) (sb-len vmw-out))
  (vmw-reply-send!))
; {#ok. valeur (nil si non copiable). printString. sortie}
(define (vmw-send-ok! v ps)
  (vmw-reply-begin! 4 "ok")
  (let ((mark (sb-len vmw-reply)))
    (if (= (vmw-wire! vmw-reply v 0) 0)
        (begin (set-sbuf-len! vmw-reply mark) (sb-putc! vmw-reply 0))))
  (if (= ps st-nil) (vmw-wire-cstr! vmw-reply "nil") (vmw-wire-bytes! vmw-reply 4 (+ ps 24) (oop-size ps)))
  (vmw-wire-bytes! vmw-reply 4 (sb-str vmw-out) (sb-len vmw-out))
  (vmw-reply-send!))

(define (vmw-send-compile-error! msg)
  (let ((b (sb-new)))
    (sb-puts! b "erreur de compilation : ")
    (sb-puts! b msg)
    (vmw-send-error! (sb-str b))))

; évaluation d'un texte : enveloppé comme World>>wrap: (une erreur ordinaire est rattrapée)
; arbres et tampons de la compilation dans une arène, rendue à la fin (stdlib : region-enter!)
; (le compilateur Smalltalk de l'enfant, s'il y est, travaille hors de l'arène : ce qu'il crée —
; symboles, globales — doit survivre)
(define (vmw-eval! src)
  (if (global-find "StCompiler")
      (vmw-eval-in! src)
      (let ((r (region-enter!)))
        (vmw-eval-in! src)
        (region-leave! r)))
  0)

(define (vmw-eval-in! src)
  (let ((b (sb-new)))
    (sb-puts! b "| worldValue worldError |")
    (sb-putc! b 10)
    (sb-puts! b "worldValue := [[")
    (sb-putc! b 10)
    (sb-puts! b src)
    (sb-putc! b 10)
    (sb-puts! b "] value] on: Error do: [:e | worldError := e messageText. nil].")
    (sb-putc! b 10)
    (sb-puts! b "{worldValue. [worldValue printString] on: Error do: [:e | 'an object']. worldError}")
    (set! st-abort 0)
    (gc-ensure! (+ 65536 (* 64 (sb-len b))))
    (if (global-find "StCompiler") (begin (vmw-eval-by-smalltalk! (sb-str b)) (return 0)))
    (let ((node (parse-doit-source (sb-str b))))
      (if (= node 0)
          (vmw-send-compile-error! (if pe-msg pe-msg "syntax error"))
          (let ((m (compile-doit-for! cls-undefined (node-a node) (node-b node))))
            (if (= m 0)
                (vmw-send-compile-error! (if cg-msg cg-msg "compile error"))
                (vmw-eval-result! (st-run-method m st-nil))))))))

; do-it enveloppé compilé par le compilateur Smalltalk de l'enfant (StCompiler class>>compileDoIt:in:,
; s'il est dans ses fichiers : étape 7b de #299)
(define (vmw-eval-by-smalltalk! src)
  (let ((m (st-send2 (oop-at (global-find "StCompiler") 1) (st-symbol "compileDoItOrError:in:") (st-string src) cls-undefined)))
    (cond
      ((!= st-abort 0) (vmw-send-error! "évaluation abandonnée"))
      ((and (ptr? m) (= (oop-class m) cls-method))
       (if (method-verify-top! m cls-undefined)
           (vmw-eval-result! (st-run-method m st-nil))
           (vmw-send-compile-error! vf-msg)))
      (else
       (let ((t (st-send0 m (st-symbol "messageText"))))
         (vmw-send-compile-error! (if (vmw-str? t) (oop-cstr t) "compile error")))))))

; résultat d'un do-it enveloppé : {valeur. printString. erreur}
(define (vmw-eval-result! r)
  (cond
    ((or (int? r) (!= (oop-class r) cls-array) (< (oop-size r) 3))
     (vmw-send-error! "évaluation abandonnée"))
    ((!= (oop-at r 2) st-nil)
     (let ((e (oop-at r 2)))
       (vmw-send-error! (if (vmw-str? e) (oop-cstr e) "error"))))
    (else (vmw-send-ok! (oop-at r 0) (oop-at r 1)))))

; do-it compilé par le parent (demande o, VmWorld>>objectRequest:) : l'objet (ou ! et l'erreur de
; compilation), un octet nul, le texte ; chargé par le chargeur de l'objet du noyau (SysRtKernel), ou
; compilé ici si le runtime ne le lit pas (étage 0)
(define (kernel-object-doit! text) (return -1))
(define (vmw-eval-object! text)
  (if (= (aref u8 text 0) 33)
      (vmw-send-compile-error! (+ text 1))
      (let ((errs (sb-new)) (saved load-capture) (ok 0))
        (set! load-capture errs)
        (set! st-abort 0)
        (set! st-result st-nil)
        (set! ok (kernel-object-doit! text))
        (set! load-capture saved)
        (cond
          ((< ok 0) (vmw-eval! (+ text (str-len text) 1)))
          ((or (!= ok 1) (> (sb-len errs) 0)) (sb-putc! errs 0) (vmw-send-compile-error! (sb-str errs)))
          (else (vmw-eval-result! st-result))))))

(define (vmw-load! src)
  (let ((errs (sb-new)) (saved load-capture) (ok 0))
    (set! load-capture errs)
    (set! st-abort 0)
    (set! ok (st-load! src))
    (set! load-capture saved)
    (if (and ok (= (sb-len errs) 0))
        (vmw-send-ok! st-nil st-nil)
        (begin (sb-putc! errs 0) (vmw-send-error! (sb-str errs))))))

(define (vmw-on-msg n) 0)

; boucle de service (ne rend jamais la main)
(define (vmw-serve-raw!)
  (sys vmw-op-watch 0 0 0 0)
  (set-handler 19 vmw-on-msg)
  (while 1
    (let ((n (vmw-sys-id vmw-op-recv 0 0 0)))
      (if (< n 0)
          (idle-quiet -1)
          (let ((req (xmalloc (+ n 1))))
            (sys vmw-op-fetch req n 0 0)
            (aset! u8 req n 0)
            (set-sbuf-len! vmw-out 0)
            (let ((k (aref u8 req 0)) (text (+ req 1)))
              (cond
                ((= k 101) (vmw-eval! text))
                ((= k 111) (vmw-eval-object! text))
                ((= k 108) (if vmw-sealed (vmw-send-error! "conteneur scellé : chargement refusé") (vmw-load! text)))
                ((= k 115) (set! vmw-sealed 1) (vmw-send-ok! st-true st-nil))
                ((= k 113) (set! vmw-lisp-mark heap-ptr) (set! vmw-lisp-quota (atoi-dec text)) (vmw-send-ok! st-true st-nil))
                (else (vmw-send-error! "demande invalide"))))
            0)))))

(define (atoi-dec s)
  (let ((v 0) (i 0))
    (while (and (>= (aref u8 s i) 48) (<= (aref u8 s i) 57))
      (set! v (+ (* v 10) (- (aref u8 s i) 48)))
      (set! i (+ i 1)))
    v))

; enfant neuf (VM_SPAWN fresh : mémoire vide, programme repris au début ; rien n'est hérité du
; parent) : appelé par boot-item (90-boot.lisp) avant le pilote ; éléments de démarrage = taille du
; tas puis, pour chaque source, son nom (vide hors du noyau) et son texte ; ne revient pas. Les
; fichiers du noyau sont chargés depuis l'objet du noyau compilé (élément k, hérité du parent), les
; autres fichiers de l'objet passés ; une source qu'il n'a pas est compilée ensuite par le
; compilateur Smalltalk, s'il est dans les fichiers donnés (étape 7b de #299)
(define vmw-op-fresh 83)
(define (vmw-fresh-main!)
  (set! vmw-booted 1)
  (set! vmw-child 1)
  (set! vmw-out (sb-new))
  (om-init! (boot-int (boot-item 0) 0))
  ; erreur : « @rang message » (rang de la source, à partir de 1, ou 1), le parent y met le nom du fichier
  (let ((n 0) (ok 1) (errs (sb-new)))
    (while (boot-item (+ 1 (* 2 n)))
      (kernel-source-note! (boot-item (+ 1 (* 2 n))) (boot-item (+ 2 (* 2 n))))
      (set! n (+ n 1)))
    (set! load-capture errs)
    (set! st-abort 0)
    (set! kernel-object-only 1)
    (set! ok (st-load-noted-kernel!))
    (set! load-capture 0)
    ; chargements suivants (demande l) par le compilateur Smalltalk, s'il est dans les fichiers
    (if (global-find "StLoader") (set! st-compiler 1))
    (if (and (= ok 1) (= (sb-len errs) 0))
        (vmw-send-ok! st-nil st-nil)
        (let ((m (sb-new)))
          (sb-putc! m 64) (sb-int! m (if kernel-load-rank kernel-load-rank 1)) (sb-putc! m 32)
          (sb-putn! m (sb-str errs) (sb-len errs))
          (vmw-send-error! (sb-str m)))))
  (vmw-serve-raw!))


; --- Wire en primitives (prims 284-285) : mêmes octets et mêmes valeurs que Wire et WireReader
; (88-wire.st, référence et repli) ; tout cas inhabituel (classe dérivée, erreur, symbole avec un
; octet nul, entier hors des SmallIntegers) fait échouer la primitive : le code Smalltalk s'en charge
(define wire-buf 0)
(define wire-sym-b 0)
; décodage : position, fin, valeurs lues, place à réserver dans le tas (première passe)
(define wd-base 0)
(define wd-pos 0)
(define wd-end 0)
(define wd-count 0)
(define wd-bytes 0)
(define (wd-byte)
  (if (>= wd-pos wd-end)
      -1
      (let ((b (load u8 (+ wd-base wd-pos)))) (set! wd-pos (+ wd-pos 1)) b)))
; entier variable (5 octets au plus), -1 si invalide
(define (wd-varint)
  (let ((n 0) (m 1) (k 0) (b 128) (bad 0))
    (while (and (not bad) (>= b 128))
      (set! b (wd-byte))
      (set! k (+ k 1))
      (if (or (< b 0) (> k 5))
          (set! bad 1)
          (begin (set! n (+ n (* (mod b 128) m))) (set! m (* m 128)))))
    (if bad -1 n)))
; entier en zigzag (9 octets au plus) ; wd-ok à 0 si invalide ou hors des SmallIntegers
(define wd-ok 1)
(define (wd-zigzag)
  (let ((f (wd-byte)) (u 0) (n 0) (m 1) (k 0) (b 128) (r 0))
    (if (< f 0)
        (begin (set! wd-ok 0) 0)
        (begin
          (set! u (/ (mod f 128) 2))
          (if (>= f 128)
              (begin
                (while (and wd-ok (>= b 128))
                  (set! b (wd-byte))
                  (set! k (+ k 1))
                  (if (or (< b 0) (> k 8))
                      (set! wd-ok 0)
                      (begin
                        (set! n (+? n (*? (mod b 128) m 0) 0))
                        (if (>= b 128) (set! m (*? m 128 0))))))
                (set! u (+? u (*? n 64 -1) -1))
                (if (< u 0) (set! wd-ok 0))))
          (set! r (if (= (mod f 2) 1) (- (- u) 1) u))
          (if (or (> r 4611686018427387903) (< r -4611686018427387904)) (set! wd-ok 0))
          r))))
; première passe : la valeur est valide et le reste du texte aussi ; compte la place à réserver
(define (wd-scan d)
  (set! wd-count (+ wd-count 1))
  (if (or (> d 64) (> wd-count 100000))
      0
      (let ((t (wd-byte)) (n 0) (i 0) (ok 1))
        (cond
          ((< t 0) 0)
          ((<= t 2) 1)
          ((= t 3) (wd-zigzag) wd-ok)
          ((or (= t 4) (= t 5) (= t 8))
           (set! n (wd-varint))
           (cond
             ((or (< n 0) (> n (- wd-end wd-pos))) 0)
             (else
              (if (= t 5)
                  (while (< i n) (if (= (load u8 (+ wd-base wd-pos i)) 0) (set! ok 0)) (set! i (+ i 1))))
              (set! wd-pos (+ wd-pos n))
              (set! wd-bytes (+ wd-bytes 32 n))
              ok)))
          ((= t 7)
           (set! n (wd-varint))
           (if (or (< n 0) (> n 1114111)) 0 (begin (set! wd-bytes (+ wd-bytes 32)) 1)))
          ((= t 9)
           (set! n (wd-varint))
           (cond ((or (< n 0) (> n 64) (> n (- wd-end wd-pos))) 0)
                 ((= (text->float (+ wd-base wd-pos) n) -1) 0)
                 (else (set! wd-pos (+ wd-pos n)) (set! wd-bytes (+ wd-bytes 32)) 1)))
          ((= t 10)
           (set! n (wd-varint))
           (if (or (< n 0) (> (/ n 2) lg-max) (> (/ n 2) (- wd-end wd-pos)))
               0
               (begin
                 (set! wd-pos (+ wd-pos (/ n 2)))
                 (set! wd-bytes (+ wd-bytes (lg-room (/ n 2))))
                 1)))
          ((= t 6)
           (set! n (wd-varint))
           (if (or (< n 0) (> n (- wd-end wd-pos)))
               0
               (begin
                 (set! wd-bytes (+ wd-bytes 32 (* 8 n)))
                 (while (and ok (< i n)) (set! ok (wd-scan (+ d 1))) (set! i (+ i 1)))
                 ok)))
          (else 0)))))
; seconde passe : les objets (le texte est valide)
(define (wd-bytes-obj cls n)
  (let ((o (oop-alloc cls fmt-bytes n)))
    (memcpy (+ o 24) (+ wd-base wd-pos) n)
    (set! wd-pos (+ wd-pos n))
    o))
(define (wd-build)
  (let ((t (wd-byte)) (n 0) (i 0))
    (cond
      ((= t 0) st-nil)
      ((= t 1) st-true)
      ((= t 2) st-false)
      ((= t 3) (st-int (wd-zigzag)))
      ((= t 4) (wd-bytes-obj cls-string (wd-varint)))
      ((= t 8) (wd-bytes-obj cls-bytearray (wd-varint)))
      ((= t 5)
       (set! n (wd-varint))
       (if (= wire-sym-b 0) (set! wire-sym-b (sb-new)))
       (set-sbuf-len! wire-sym-b 0)
       (sb-putn! wire-sym-b (+ wd-base wd-pos) n)
       (sb-putc! wire-sym-b 0)
       (set! wd-pos (+ wd-pos n))
       (st-symbol (sb-str wire-sym-b)))
      ((= t 7) (st-char (wd-varint)))
      ((= t 9)
       (set! n (wd-varint))
       (let ((w (text->float (+ wd-base wd-pos) n)))
         (set! wd-pos (+ wd-pos n))
         (float-obj w)))
      ((= t 10)
       (set! n (wd-varint))
       (let ((o (lg-make (+ wd-base wd-pos) (/ n 2) (= (mod n 2) 1))))
         (set! wd-pos (+ wd-pos (/ n 2)))
         o))
      (else
       (set! n (wd-varint))
       (let ((a (oop-alloc cls-array fmt-ptr n)))
         (while (< i n) (oop-at-put! a i (wd-build)) (set! i (+ i 1)))
         a)))))
; caractère c (code < 128) écrit en tête de b ; 0 si ce n'en est pas un
(define (wire-tag! b c)
  (if (or (int? c) (!= (oop-class c) cls-character) (not (int? (oop-at c 0))))
      0
      (let ((k (int-val (oop-at c 0))))
        (if (or (< k 0) (> k 127))
            0
            (begin (sb-putc! b k) 1)))))
(define (wire-prim! n argc)
  (cond
    ((= n 284)
     ; Wire class>>encode: (vmw-wire! : classes exactes seulement) ; encode:tag: aCharacter : ce
     ; caractère (< 128) en tête de la même chaîne (canal des vats : pas de concaténation)
     (if (= wire-buf 0) (set! wire-buf (sb-new)))
     (set-sbuf-len! wire-buf 0)
     (if (and (= argc 2) (= (wire-tag! wire-buf (arg! argc 2)) 0))
         0
     (if (= (vmw-wire! wire-buf (arg! argc 1) 0) 0)
         0
         (let ((k (sb-len wire-buf)))
           (gc-ensure! (+ k 64))
           (let ((s (oop-alloc cls-string fmt-bytes k)))
             (memcpy (+ s 24) (sb-str wire-buf) k)
             (prim-return! argc s))))))
    ((= n 285)
     ; Wire class>>decode: aString ; decode: aString from: i (texte à partir de l'indice i, 1 ≤ i ≤
     ; taille + 1 : le message d'un canal sans son caractère de tête, sans copie)
     (let ((s (arg! argc 1))
           (from (if (= argc 2) (arg! argc 2) (st-int 1))))
       (if (or (int? s) (!= (oop-class s) cls-string) (not (int? from))
               (< (int-val from) 1) (> (int-val from) (+ (oop-size s) 1)))
           0
           (begin
             (set! wd-base (+ s 23 (int-val from))) (set! wd-pos 0) (set! wd-end (- (oop-size s) (- (int-val from) 1)))
             (set! wd-count 0) (set! wd-bytes 0) (set! wd-ok 1)
             (if (or (= (wd-scan 0) 0) (< wd-pos wd-end))
                 0
                 (begin
                   (gc-ensure! (+ wd-bytes 64))
                   ; une collecte a pu déplacer le texte
                   (set! s (arg! argc 1))
                   (set! wd-base (+ s 23 (int-val from))) (set! wd-pos 0) (set! wd-ok 1)
                   (prim-return! argc (wd-build))))))))
    (else prim-unknown)))

; --- cellules faibles (15-gc.lisp) : prims 286-290 de WeakRef (81-weak.st)
(define (weak-prim! n argc)
  (cond
    ((= n 286) (prim-return! argc (st-int (weak-new! (arg! argc 1)))))
    ((= n 287)
     (let ((i (arg! argc 1)))
       (if (and (int? i) (weak-valid? (int-val i))) (prim-return! argc (weak-get (int-val i))) 0)))
    ((= n 288)
     (let ((i (arg! argc 1)))
       (if (and (int? i) (weak-valid? (int-val i))) (begin (weak-free! (int-val i)) (prim-return! argc st-nil)) 0)))
    ((= n 289)
     (let ((s (arg! argc 1)) (old weak-sem))
       (if (imm? s)
           0
           (begin
             (set! weak-sem (if (= s st-nil) 0 s))
             (prim-return! argc (if old old st-nil))))))
    ((= n 290) (prim-return! argc (st-int weak-cleared)))
    (else prim-unknown)))

(define (run-prim10! n argc)
  (if (= n 280)
      (let ((r (region-enter!)) (v 0))
        (set! v (run-prim10-in! n argc))
        (region-leave! r)
        v)
      (run-prim10-in! n argc)))

(define (run-prim10-in! n argc)
  (case n
    ((286 287 288 289 290) (weak-prim! n argc))
    ((292 293 294 295 296) (step-prim! n argc))
    ((291)
     ; VmWorld class>>primLink: a with: b : lien direct entre deux enfants (VM_LINK) → 'pa pb', ou nil
     (let ((a (arg! argc 1)) (b (arg! argc 2)))
       (if (or (not (int? a)) (not (int? b)))
           0
           (let ((s (sb-new)))
             (sb-uint! s (int-val a)) (sb-putc! s 32) (sb-uint! s (int-val b))
             (if (< (sys 84 (sb-str s) (sb-len s) 0 0) 0)
                 (prim-return! argc st-nil)
                 (let ((k (sys 20 0 0 0 0)))
                   (gc-ensure! (+ k 64))
                   (let ((r (oop-alloc cls-string fmt-bytes k)))
                     (sys 21 (+ r 24) k 0 0)
                     (prim-return! argc r))))))))
    ((284 285) (wire-prim! n argc))
    ((300)
     (let ((op (arg! argc 1)) (t (arg! argc 2)))
       (cond ((and (int? op) (= (int-val op) 91)) (prim-return! argc (st-int (vmw-digest!))))
             ((and (int? op) (= (int-val op) 93)) (vmw-snapshot-op! argc))
             ((or (not (int? op)) (not (or (= (int-val op) 86) (= (int-val op) 87) (= (int-val op) 92))) (not (vmw-str? t))) 0)
             (else (prim-return! argc (st-int (sys (int-val op) (+ t 24) (oop-size t) 0 0)))))))
    ((272)
     (let ((o (arg! argc 1)))
       (if (or (not (vmw-str? o)))
           0
           (let ((r (vmw-spawn! (arg! argc 1))))
             (prim-return! argc (if (< r 0) st-nil (st-int r)))))))
    ((273)
     (let ((id (arg! argc 1)) (m (arg! argc 2)))
       (if (or (not (int? id)) (< (int-val id) 0) (not (vmw-str? m)))
           0
           (prim-return! argc (st-int (vmw-sys-id vmw-op-send (int-val id) (+ m 24) (oop-size m)))))))
    ((274)
     (let ((id (arg! argc 1)))
       (if (or (not (int? id)) (< (int-val id) 0))
           0
           (let ((k (vmw-sys-id vmw-op-recv (int-val id) 0 0)))
             (if (< k 0)
                 (prim-return! argc (st-int k))
                 (begin
                   (gc-ensure! (+ k 64))
                   (let ((s (oop-alloc cls-string fmt-bytes k)))
                     (sys vmw-op-fetch (+ s 24) k 0 0)
                     (prim-return! argc s))))))))
    ((275)
     ; primState: id (bits VMS_*), ou primState: id detail: true (aussi le placement, bit 64)
     (let ((id (arg! argc 1)) (detail (if (= argc 2) (= (arg! argc 2) st-true) 0)))
       (if (or (not (int? id)))
           0
           (prim-return! argc (st-int (vmw-sys-id vmw-op-state (int-val id) (if detail "1" 0) (if detail 1 0)))))))
    ((276)
     (let ((id (arg! argc 1)))
       (if (or (not (int? id)))
           0
           (prim-return! argc (st-int (vmw-sys-id vmw-op-kill (int-val id) 0 0))))))
    ((277)
     (let ((id (arg! argc 1)))
       (if (or (not (int? id)))
           0
           (let ((bits (vmw-sys-id vmw-op-state (int-val id) 0 0)))
             (if (or (< bits 0) (= (& bits 8) 0))
                 (prim-return! argc st-nil)
                 (let ((k (sys vmw-op-len 0 0 0 0)))
                   (gc-ensure! (+ k 64))
                   (let ((s (oop-alloc cls-string fmt-bytes k)))
                     (sys vmw-op-fetch (+ s 24) k 0 0)
                     (prim-return! argc s))))))))
    ((278)
     (let ((id (arg! argc 1)) (k (arg! argc 2)))
       (if (or (not (int? id)) (and (!= k st-nil) (not (and (int? k) (>= (int-val k) 0)))))
           0
           (let ((b (sb-new)))
             (sb-int! b (int-val id)) (sb-putc! b 32)
             (if (= k st-nil) (sb-putc! b 45) (sb-int! b (int-val k)))
             (prim-return! argc (st-int (sys vmw-op-budget (sb-str b) (sb-len b) 0 0)))))))
    ((279) (set! vmw-sealed 1) (prim-return! argc st-true))
    ((280)
     (if (vmw-str? (arg! argc 1))
         (begin
           (gc-ensure! (+ 65536 (* 64 (oop-size (arg! argc 1)))))
           (let ((e (parse-doit-source (oop-cstr (arg! argc 1)))))
             (if (= e 0)
                 (prim-return! argc (compile-error-array pe-line pe-msg))
                 (let ((m (compile-doit-for! cls-undefined (node-a e) (node-b e))))
                   (if (= m 0)
                       (prim-return! argc (compile-error-array cg-err-line cg-msg))
                       (begin
                         (oop-at-put! m m-source (arg! argc 1))
                         (prim-return! argc m)))))))
         0))
    ((281) (prim-return! argc (st-int heap-ptr)))
    ((282)
     (let ((c (arg! argc 1)))
       (cond ((= c (st-int 5)) (trap 5))
             (else (trap 4)))))
    ((283)
     ; VmWorld class>>primBoot: options sources: anArray size: octets : VM enfant neuve
     ; (vmw-fresh-main! : tas, sources, service) ; numéro, ou nil
     (let ((o (arg! argc 1)) (a (arg! argc 2)) (z (arg! argc 3)))
       (if (or (not (vmw-str? o)) (int? a) (!= (oop-class a) cls-array) (not (int? z)))
           0
           (let ((items (sb-new)) (args (sb-new)) (i 0) (bad 0))
             (sb-int! items (int-val z))
             ; un symbole = un fichier du noyau, pris dans les sources gardées au démarrage (sans
             ; passer par le tas Smalltalk de l'hôte) ; une chaîne = le texte d'une source ; chaque
             ; source précédée de son nom (vide hors du noyau : l'enfant la charge depuis l'objet du
             ; noyau compilé par son nom, sinon la compile)
             (while (< i (oop-size a))
               (let ((x (oop-at a i)))
                 (cond
                   ((and (vmw-str? x) (= (oop-class x) cls-symbol))
                    (let ((src (kernel-source (oop-cstr x))))
                      (if src
                          (begin (sb-putc! items 0) (sb-puts! items (oop-cstr x)) (sb-putc! items 0) (sb-puts! items src))
                          (set! bad 1))))
                   ((vmw-str? x) (sb-putc! items 0) (sb-putc! items 0) (sb-putn! items (+ x 24) (oop-size x)))
                   (else (set! bad 1))))
               (set! i (+ i 1)))
             (sb-puts! args "fresh ")
             (sb-putn! args (+ o 24) (oop-size o))
             (if bad
                 0
                 (let ((r (sys vmw-op-spawn (sb-str args) (sb-len args) (sb-str items) (sb-len items))))
                   (prim-return! argc (if (< r 0) st-nil (st-int r)))))))))
    ((297)
     ; Array>>primAllStringsMax: n : vrai si chaque élément est une String (classe exacte) d'au plus
     ; n octets (registre de données : tableau de chaînes vérifié d'un coup)
     (let ((rcv (arg! argc 0)) (m (arg! argc 1)))
       (if (or (int? rcv) (!= (oop-class rcv) cls-array) (not (int? m)))
           0
           (let ((i 0) (k (oop-size rcv)) (ok 1) (mx (int-val m)))
             (while (and ok (< i k))
               (let ((e (oop-at rcv i)))
                 (if (or (int? e) (!= (oop-class e) cls-string) (> (oop-size e) mx)) (set! ok 0)))
               (set! i (+ i 1)))
             (prim-return! argc (if ok st-true st-false))))))
    (else prim-unknown)))
