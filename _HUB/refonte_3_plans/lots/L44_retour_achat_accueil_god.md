# L44 — Retour au menu après un achat, accueil God harmonieux

Retour de Timo (23/11/2026), capture de l'accueil God à 3 apps sur iPhone 17 :
> « Quand on finit un achat, on doit pas retomber sur le paywall, mais sur le menu. Et pour le menu God, c'est pas ce que t'as montré. Là y a juste dashboard qui a shrink. Faut que ce soit un peu plus harmonieux. »
> « Aussi quand une carte clignote, c'est une ligne ajoutée autour qui clignote. Il faut que ce soit directement le contour de base qui clignote. »

## 1. Après un achat : le menu

Avant : un achat réussi laissait le paywall ouvert, passé en « Ton plan actuel ».

Maintenant : le paywall se ferme et le menu (`/home`) remplace la page d'où il avait été ouvert (une page verrouillée, la page Abonnement, l'offre de fin d'onboarding). Le forfait est déjà publié quand le store répond (`startPurchaseGrace` dans `purchasePremium`) : le menu s'ouvre sur le plan acheté. L'état « vient d'acheter » du paywall, devenu inutile, est retiré.

Pas touché : « Restaurer les achats » garde son message de confirmation et laisse le paywall ouvert.

## 2. Accueil God : tout cède ensemble

Avant : quand le tableau de bord complet et des apps carrées ne laissaient pas à Blackout sa face compacte, le tableau de bord passait seul en bande de 86 pt, et les apps gardaient presque toute leur hauteur (155 pt sur iPhone 15/17) : une bande fine au-dessus de grandes tuiles, la tuile Temps d'écran seule en dalle vide. En plus, le calcul lisait les marges de l'écran sous la `SafeArea`, où elles valent zéro : il croyait avoir environ 90 pt de plus que le téléphone.

Règle : le tableau de bord et les rangées de deux apps cèdent la même part de leur hauteur naturelle (carte complète 192 pt, tuile carrée), chacun sans descendre sous son plancher (bande 86 pt, tuile 100 pt). Blackout garde sa face compacte (236 pt). Une app seule sur sa rangée (une seule app, ou la troisième de trois) est une bande de 100 pt qui ne prend pas de part : à la hauteur d'une rangée, c'était une dalle aux deux tiers vide.

Le tableau de bord en bande : titre toujours en 22 pt, chiffres en colonnes (le nombre sur son libellé) dès 120 pt de haut, sur une ligne en dessous ; l'anneau suit la hauteur (hauteur − 40, entre 62 et 100 pt). Très grand texte : la carte grandit et les apps font la place.

Sur iPhone 15/17 : 4 apps, tableau de bord 143 pt et rangées 127 pt ; 3 apps, 158 pt et 140 pt, plus la bande de 100 pt. SE : inchangé (bande 86, tuiles 100). Pro Max : 161 / 158 à 4 apps.

## 3. Clignotement du guide : le contour de la carte

Avant : un anneau dessiné 5 pt à l'extérieur de la carte (`GuideHalo`), une ligne en plus autour.

Maintenant : c'est le contour de la carte qui s'allume, un trait posé sur son bord avec son propre rayon, plus large que sa bordure, la lueur derrière. Rayons corrigés pour coller aux contrôles : tuile Rang 20 (au lieu de 18), « + » des tâches 14 (au lieu de 22), « + » du planning 14 (au lieu de 18), « + » des habitudes 20 (au lieu de 18). Les deux indications en texte seul (glisser pour les tâches, pour les habitudes) n'ont pas de contour : elles gardent l'anneau autour.

Pas touché : les démos de l'onboarding, qui gardent leur halo autour des contrôles qu'elles montrent.

## Vérification

- Rendus SE / 15 / Pro Max, 0 à 4 apps, sombre et clair (`test_visual/l40_godhome_test.dart`, hors git) : tout tient, aucun débordement.
- Clignotement au pic sur le tableau de bord, une tuile et Blackout, sombre et clair (`test_visual/l44_beacon_test.dart`).
- Banc « réseau muet » de L39 : accueils God et Pro, tâches, habitudes, planning sans aucun os à la première image.
- Relecture design indépendante. Corrigé : la tuile seule en dalle (devenue bande), les chiffres sur une ligne qui touchaient l'anneau (colonnes), le titre qui changeait de taille selon le téléphone (22 pt fixe). Laissé, antérieur : la pastille « Créer un objectif » du guide posée sur le tableau de bord, le tableau de bord complet (2 apps) un peu haut dans sa carte, les marges intérieures des tuiles, le disque gris sous les icônes des tuiles en thème clair.
- `flutter analyze` : rien de nouveau. Build iOS release.
