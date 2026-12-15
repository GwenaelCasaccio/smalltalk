# Piste 5 : sondes dans le runtime, écrites depuis l'image (#121)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| DTrace (Cantrill, Shapiro, Leventhal, USENIX ATC 2004) | Instrumentation seulement dynamique, « zero probe effect » quand elle est coupée, des dizaines de milliers de points. | — |
| Pin (PLDI 2005), DynamoRIO (thèse MIT 2004) | Instrumentation binaire par un cache de code (0 à 30 % de surcoût). | — |
| eBPF, kprobes | Coûts mesurés : kprobe vide ≈ 137 ns, tracepoint ≈ 15 ns (banc de Cloudflare). | Pas de source académique primaire trouvée. |
| Reflectivity et MetaLinks (*Programming* 2020) | Sondes à l'intérieur des méthodes, posées par recompilation. | Dans le code de base, pas dans la VM. |
| TruffleMATE (DLS 2016) | Profilage adapté par le protocole de métaobjets de la VM. | — |
| SystemTap, JVM TI | — | Non vérifiés. |

## Ce qui reste nouveau

Peu de choses. Une sonde posée par recompilation et sans coût une fois retirée est connue (DTrace, MetaLinks).

Il reste une sonde dont l'effet est **exactement mesurable** dans une exécution déterministe. Retirée, elle laisse le même code et les mêmes comptes d'instructions. Posée, ses instructions sont comptées, donc visibles, et pourraient être cachées de l'horloge virtuelle par l'op `CLOCK_HIDE` pour ne pas changer le rythme. C'est de l'ingénierie utile, pas une question de recherche forte.

## Verdict : outil, pas recherche

À faire en premier, comme outil de mesure et de débogage des pistes 1 et 2 : observer le GC ou la recherche des méthodes pendant un rejeu, compter ce qu'un invariant suppose. Critères du ticket :
- coût nul sans sonde, vérifié par des comptes d'instructions identiques ;
- sondes dans le GC sans corruption du tas (`heap-verify`) ;
- suites vertes.

## Sources

- Cantrill, Shapiro, Leventhal, *Dynamic Instrumentation of Production Systems* (DTrace), USENIX ATC 2004. https://www.usenix.org/legacy/event/usenix04/tech/general/full_papers/cantrill/cantrill_html/
- Luk et al., *Pin: Building Customized Program Analysis Tools with Dynamic Instrumentation*, PLDI 2005, doi:10.1145/1065010.1065034
- Bruening, *Efficient, Transparent, and Comprehensive Runtime Code Manipulation* (DynamoRIO), thèse MIT 2004. https://dspace.mit.edu/handle/1721.1/30160
- Banc des coûts des sondes eBPF (Cloudflare). https://github.com/cloudflare/ebpf_exporter/blob/v2.4.1/benchmark
- Reflectivity et TruffleMATE : voir les pistes [3](piste-3-politiques.md) et [2](piste-2-specialisation.md).
- Non vérifiés : SystemTap, Kprobes (documentation du noyau non consultée), JVM TI.
