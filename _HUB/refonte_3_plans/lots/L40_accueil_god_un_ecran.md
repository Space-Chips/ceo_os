# L40 — Accueil God sur un seul écran

Retour de Timo (23/11/2026), capture de l'accueil God à 4 apps :
> « Aussi pour God. Tout doit rester one-screen. Tu dois réduire la hauteur de Blackout et dashboard quand il y a 3 ou 4 apps. »

## Règle

L'accueil God tient sur un écran, comme l'accueil de base : plus rien ne défile. Blackout garde toujours au moins sa face compacte, règle comprise (236 pt). Quand le tableau de bord complet et des apps carrées lui laissent moins, le tableau de bord passe en version compacte et les rangées d'apps cèdent de la hauteur, jamais sous 100 pt (ce qu'il faut à l'icône, au « + » et au nom). Le choix se fait sur la hauteur disponible, pas sur le nombre d'apps.

- **Tableau de bord compact** (86 pt) : titre, puis les trois chiffres sur une ligne (16 pt / 11 pt), à côté d'un anneau de 62 pt ; l'avertissement « habitudes d'hier » n'apparaît que s'il y a lieu, sans faire bouger la carte.
- **Rythme** : 77 pt sous la barre du haut (comme l'accueil de base), 12 pt entre les blocs et entre deux rangées, 12 pt sous Blackout.
- **Une seule app** : une bande de 100 pt, le reste va à Blackout.
- **Très grand texte** : si Blackout ne peut pas être dessiné entier (moins de 150 pt), la page défile jusqu'à une carte entière.

## Carte Blackout (partagée avec l'accueil de base)

Dans la face compacte, la durée et la règle forment un seul groupe centré entre le titre et la touche : une carte plus haute que sa face compacte répartit la place au-dessus et en dessous, au lieu de laisser une bande vide sous le titre. Au bas de la plage compacte (quelques points de moins), le groupe se réduit légèrement au lieu de déborder : c'était le « 30 » coupé. L'accueil de base, rendu, n'a pas bougé.

Anneau du score : dessiné dans la couleur du texte (16 % / 7 %), visible en thème clair.

## Vérification

- Rendus SE / 15 / Pro Max, Carbon et Cloud, centres de 4, 3, 2, 1 et 0 app (`test_visual/l40_godhome_test.dart`, hors git) : tout tient, aucun débordement ; SE à 4 apps : Blackout avec sa règle.
- Pire cas des chiffres : SE, français, 12 tâches / 8 habitudes / 14 évènements.
- Relecture design indépendante en trois passages.
- `flutter analyze`, build iOS release.

Laissé (antérieur, non pointé) : le disque gris sous l'icône des tuiles en thème clair, la marge du nom des tuiles (31 pt contre 36).
