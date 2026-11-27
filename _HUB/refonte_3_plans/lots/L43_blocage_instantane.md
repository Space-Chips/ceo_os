# L43 — Blocage instantané

Retour de Timo (23/11/2026) :
> « Pour le blocage des sites il y a vachement de délai (on réappuie plusieurs fois). »

## Constat (avant)

Sur iPhone, la liste des blocages n'est que sur l'appareil : le délai ne venait pas du réseau, mais du bouclier iOS.

- Un ajout (site ou app) lançait trois synchronisations complètes : la relecture de l'écran, celle de l'accueil resté dessous (prévenu que les données avaient changé), puis une troisième « par sécurité ».
- Chaque synchronisation faisait quatre appels à iOS, et chacun recalculait et réécrivait tout le bouclier (Blackout, pauses, blocages : une dizaine d'écritures système) : environ 12 réécritures complètes par toucher, sur le fil principal de l'iPhone, celui qui transmet aussi les touchers.
- La feuille de réglage ne s'ouvrait qu'après tout ça, puis « Définir la limite » refaisait le même circuit. Pendant ce temps, boutons juste grisés, sans indicateur. Dans la feuille, le bouton restait actif : le deuxième toucher la fermait aussitôt, parce que l'enregistrement en cours faisait sauter le second.

## Ce qui change

1. **Une synchronisation à la fois, pour toute l'app.** L'écran de blocage, l'accueil et la config de départ passent par le même coordinateur : une demande faite pendant une synchronisation attend, et celles qui s'empilent n'en font qu'une, avec les listes les plus récentes.
2. **Un seul appel à iOS, un seul calcul du bouclier.** Les quatre appels deviennent `syncClassicState`, qui enregistre tout puis calcule le bouclier une fois. Une synchronisation identique à la précédente (même configuration, même jour) ne fait rien ; c'est oublié quand l'app revient au premier plan, au cas où le système aurait vidé le bouclier entre-temps (Temps d'écran coupé puis remis). Android garde ses quatre appels, inchangés.
3. **L'écran répond tout de suite.** Un changement est enregistré, la liste est relue sur l'appareil et affichée, et le bouclier suit derrière, sans rien retenir. Le champ du site se ferme derrière la feuille. Les changements s'enchaînent au lieu de s'annuler, et sont enregistrés même si la page vient de se fermer.
4. **La feuille se ferme au premier toucher**, puis enregistre. Un deuxième toucher ne fait rien.

Pas fait : sortir le calcul du bouclier du fil principal. Il ne reste qu'un calcul par changement, et le déplacer exposerait aux conflits avec Blackout, qui écrit le même bouclier depuis le fil principal ; à revoir seulement si un délai se sent encore sur l'iPhone.

## Vérification

- Banc de bout en bout (`test_visual/l43_add_site_test.dart`, hors git) : accueil dessous, écran de blocage, chaque appel au bouclier ralenti à 150 ms comme un iPhone lent. Avant : 1,2 s entre « Ajouter » et la feuille, 1,6 s pour la fermer. Après : 10 ms, et 0,42 s (l'animation de sortie seule).
- Banc de la file (`test_visual/l43_sync_queue_test.dart`) : trois demandes rapprochées depuis trois coordinateurs donnent deux synchronisations, la seconde avec les listes de la troisième. La feuille tapée deux fois : un enregistrement, une fermeture (l'ancienne feuille en faisait deux).
- Le banc tourne sur Mac : il voit le chemin Android (quatre appels), pas l'appel unique ni le saut des synchronisations identiques propres à l'iPhone, à vérifier sur l'appareil.
- Banc « réseau muet » de L39 (une page par processus) : écran de blocage, Temps d'écran et accueil Pro toujours sans aucun os à la première image.
- `flutter analyze` : rien de nouveau. Build iOS release OK.

## Relecture indépendante

Rien de grave. Corrigé :
- iOS dit si un compte à rebours (pause ou limite quotidienne) a été refusé ; dans ce cas la configuration n'est pas notée comme appliquée, et la synchronisation suivante réessaie au lieu d'être sautée ;
- un nom d'app que le système résout après coup repart dans le bouclier, pour que la notification de limite le dise (sinon « Cette app » jusqu'à la synchronisation suivante) ;
- l'accueil demande sa synchronisation dès qu'il a lu les blocages, sans attendre le rang (un aller-retour serveur) : ses listes ne peuvent plus passer après un changement fait entre-temps (antérieur au lot) ;
- deux relectures de l'écran qui se chevauchent : seule la plus récente s'affiche et part au bouclier (antérieur au lot).

Laissé : une synchronisation qui ne répondrait jamais bloquerait la file. Inatteignable aujourd'hui : chaque appel natif répond sur tous ses chemins, sur iOS comme sur Android.
