;  Sondes dans le runtime (épique « runtime vivant », piste 5, #121). Un point de sonde est une
; fonction vide appelée à un endroit du runtime (collecte mineure, recherche des méthodes, recyclage
; des contextes) : inlinée, elle ne laisse aucune instruction (coût nul, comptes d'instructions
; inchangés). RuntimeProbe (st/kernel/99-lispprobes.st) compile le code des sondes posées depuis
; l'image dans le dialecte du runtime (filtres comparés à des oid, stables) et change l'entrée du
; point en saut vers lui, puis lui rend son instruction d'origine (épique #299, étape 10g-2).
;  Code d'une sonde : il tourne là où est le point (pendant une collecte, dans une section critique) ;
; il n'alloue rien, n'envoie aucun message, ne garde aucun objet : il écrit des mots (oid, tailles,
; codes) dans le tampon circulaire ci-dessous, lu plus tard depuis l'image (Lisp read:). Un événement
; = probe-width mots [sonde][a][b][c][d] ; probe-count : événements écrits depuis le départ (les
; plus anciens sont écrasés, perdus si l'image ne lit pas assez souvent).

(define probe-cap 4096)
(define probe-width 5)
(define probe-buf (xmalloc (* 8 probe-cap probe-width)))
(define probe-count 0)

(define (probe-record! id a b c d)
  (let ((p (+ probe-buf (* 8 probe-width (& probe-count (- probe-cap 1))))))
    (store p id)
    (store (+ p 8) a)
    (store (+ p 16) b)
    (store (+ p 24) c)
    (store (+ p 32) d)
    (set! probe-count (+ probe-count 1))
    0))

; --- points de sonde (vides : RuntimeProbe les remplace ; leurs paramètres sont ceux que voit le code
; d'une sonde)
; collecte mineure : obj vient d'être copié (copie entière, dans un survivant ou promue dans l'ancien
; tas) depuis old (mn-copy, 15-gc)
(define (probe-gc-move! _obj _old) 0)
; recherche d'une méthode qui n'était pas dans le cache global : classe de départ, sélecteur, méthode
; trouvée (0 : aucune, doesNotUnderstand:) (lookup, 10-object)
(define (probe-lookup-miss! _class _sel _method) 0)
; retour d'un contexte qui n'est pas recyclé : le contexte et sa méta, d'où la raison (échappé, pas à
; pas, pas un Context, ancien, trop grand) (do-return!, 30-interp)
(define (probe-context-refused! _ctx _meta) 0)
; raison du refus, pour le code des sondes : 1 échappé (capturé par une fermeture ou vu par
; Smalltalk), 2 pas à pas, 3 pas un Context, 4 dans l'ancien tas, 5 plus grand que les listes libres
(define (probe-refusal ctx meta)
  (cond ((& meta meta-escaped) 1)
        ((!= step-proc 0) 2)
        ((!= (load ctx) cls-context) 3)
        ((or (< ctx nur-lo) (>= ctx nur-hi)) 4)
        (else 5)))
