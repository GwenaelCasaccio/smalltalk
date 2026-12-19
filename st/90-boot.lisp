; Démarrage de la CLI `st` avec une image sur disque (src/image.rs).
; Le pilote est toujours le même texte (`(st-cli-main!)`) : les
; adresses des fonctions sont rangées dans la mémoire, le code doit être identique d'une exécution
; à l'autre. Ce qui change (réglages, noyau, extensions, fichiers) arrive par les éléments de
; démarrage (Sys BOOT_ITEM) :
;   0 : « tas modèle mode nk nl après amorce » (entiers : taille d'un demi-espace, 1 = modèle des
;       conteneurs, mode 0 fichiers / 1 REPL / 2 bureau, nk fichiers du noyau, nl textes chargés
;       ensuite, compilateur après le démarrage 1 Smalltalk / 0 runtime, amorce 1 : méthodes du
;       noyau recompilées par le compilateur Smalltalk avant l'image), seuil du JIT des méthodes
;       Smalltalk + 1 (0 = défaut), taille maximale du tas, 1 : une image sera écrite (ses caches
;       de l'écran natif sont préparés avant, Platform class>>warmUpBinaryImage)
;   1 .. 2nk : nom puis source de chaque fichier du noyau
;   2nk+1 .. : textes chargés après le noyau (globales du système, extensions, fichiers)
; Image (Sys IMAGE_LOAD) : si une image valide de ce programme existe, la mémoire et l'état de la
; VM sont rétablis et le noyau n'est pas rechargé ; sinon le noyau est chargé puis l'image écrite
; (IMAGE_SAVE, après une collecte : le demi-espace inactif et la fin libre du tas ne sont pas
; sauvés).

; repère du profileur (`st --profile`) : le comptage commence à son premier appel (return :
; jamais inliné, l'appel doit rester)
(define (profile-start!) (return 0))
; fenêtre de st --profile-evals (src/profile.rs) : exécution d'un do-it (st-run-method), sans la
; compilation des fichiers chargés ; fonctions vides, repérées à leur entrée
(define (profile-run-enter!) (return 0))
(define (profile-run-leave!) (return 0))

(define boot-op-load 58)
(define boot-op-save 59)
(define boot-op-item 60)
(define boot-op-fetch 21)

; élément de démarrage n (chaîne C allouée), ou 0
; VM enfant neuve (VmWorld bootFrom:, st/58-vmworld.lisp) : le pilote, quel qu'il soit, prend le
; chemin des conteneurs à sa première lecture d'un élément de démarrage
(define vmw-fresh-checked 0)
(define (boot-item n)
  (if (= vmw-fresh-checked 0)
      (begin
        (set! vmw-fresh-checked 1)
        (if (= (sys vmw-op-fresh 0 0 0 0) 1) (vmw-fresh-main!))))
  (let ((b (sb-new)))
    (sb-int! b n)
    (let ((len (sys boot-op-item (sb-str b) (sb-len b) 0 0)))
      (if (< len 0)
          0
          (let ((buf (xmalloc (+ len 1))))
            (sys boot-op-fetch buf len 0 0)
            (aset! u8 buf len 0)
            buf)))))

; k-ième entier (à partir de 0) d'une chaîne C d'entiers séparés par des blancs
(define (boot-int s k)
  (let ((i 0) (n 0) (v 0) (neg 0) (in 0) (r 0) (done 0))
    (while (and (not done) (!= (load u8 (+ s i)) 0))
      (let ((c (load u8 (+ s i))))
        (if (or (= c 32) (= c 9) (= c 10))
            (if in
                (begin
                  (if (= n k) (begin (set! r (if neg (- 0 v) v)) (set! done 1)))
                  (set! n (+ n 1)) (set! in 0) (set! v 0) (set! neg 0)))
            (begin
              (set! in 1)
              (if (= c 45) (set! neg 1) (set! v (+ (* v 10) (- c 48)))))))
      (set! i (+ i 1)))
    (if (and (not done) in (= n k)) (set! r (if neg (- 0 v) v)))
    r))

(define (boot-image-load!)
  (let ((b (sb-new)))
    (sb-int! b heap-ptr)
    (sys boot-op-load (sb-str b) (sb-len b) 0 0)))

(define (boot-image-save!)
  ; les méthodes optimisées ne sont pas gardées dans l'image (32-optimized)
  (opt-before-image!)
  (gc-compact!)
  (let ((b (sb-new)))
    (sb-int! b heap-ptr)
    (gc-image-skips! b)
    (sys boot-op-save (sb-str b) (sb-len b) 0 0)))

(define (st-cli-main!)
  (let ((cfg (boot-item 0)))
    (let ((heap (boot-int cfg 0)) (tmpl (boot-int cfg 1)) (mode (boot-int cfg 2))
          (nk (boot-int cfg 3)) (nl (boot-int cfg 4)) (after (boot-int cfg 5)) (amorce (boot-int cfg 6))
          (stjit (boot-int cfg 7)) (heap-max (boot-int cfg 8)) (warm (boot-int cfg 9)) (opt (boot-int cfg 10))
          (opstats (boot-int cfg 11)))
      (stjit-configure! stjit)
      (if (= (boot-image-load!) 0)
          (begin
            ; ancien tas réservé à sa taille maximale, qui part de la taille demandée (--heap)
            (if (> heap-max heap) (begin (set! gc-heap-initial heap) (om-init! heap-max)) (om-init! heap))
            (if (= tmpl 0) (set! st-boot-template 0))
            (if (= (st-load-kernel-items! nk) 0) (trap 9))
            (st-kernel-loaded!)
            (if (= amorce 1) (st-send0 (oop-at (global-find "StCompiler") 1) (st-symbol "recompileKernel")))
            ; caches de l'écran natif emportés par l'image du binaire (Platform class>>warmUpBinaryImage) :
            ; seulement pour une image écrite (≈ 4 s), jamais au chargement du noyau des harnais
            (if (= warm 1) (st-send0 (oop-at (global-find "Platform") 1) (st-symbol "warmUpBinaryImage")))
            (boot-image-save!)))
      ; seuil du JIT des méthodes Smalltalk (31-stjit) : n + 1, 0 = défaut
      (stjit-configure! stjit)
      ; compilateur des sources après le démarrage (Compiler useSmalltalk:)
      (set! st-compiler (if (= after 1) 1 0))
      ; optimiseur adaptatif (32-optimized, 85-optimizer.st) : --st-opt n, 0 = coupé
      (opt-start! opt)
      (profile-start!)
      ; mesures de l'interpréteur (57-opstats) : --opstats
      (if (= opstats 1) (opst-start!))
      (let ((i 0))
        (while (< i nl)
          (if (= (st-load! (boot-item (+ 1 (* 2 nk) i))) 0) (trap 9))
          (set! i (+ i 1))))
      (opst-report!)
      (cond ((= mode 2) (st-gui!))
            ((= mode 1) (st-repl!))))))
