# L34 — Un squelette par page, plus de rond de chargement

Retour de Timo (22/11/2026) :
> « Pour le chargement il faut faire skeleton personnalisé pour chaque page plutôt que le rond classique. Discipliné. »

Avec le même retour : pas d'essai sur les offres hebdomadaires. L'essai du God hebdo a été retiré dans App Store Connect (175 pays, vérifié) ; le Pro hebdo n'en avait pas.

## Règles (une seule mécanique pour toute l'app)

Socle : `lib/components/skeleton.dart` (`Skeleton`, `SkeletonSwap`, `Bone`, `BoneLines`).

1. **La page elle-même, sans ses données.** Ce qui est connu avant les données est dessiné pour de vrai, avec les widgets de la page : fond, en-tête, titres de section, cadres des cartes, libellés fixes. Seul ce que les données remplissent devient un os.
2. **Un os a la taille de ce qu'il remplace.** Un os de texte prend la hauteur de ligne du vrai style (`Bone.text(style)`). Les largeurs sont inégales, comme du vrai texte. Le nombre de rangées est celui d'une page typique.
3. **Un seul balayage par page**, aux couleurs du thème (texte du thème à faible opacité). La lumière qui passe est toujours le ton le plus clair. Elle s'arrête quand le système demande de réduire les animations.
4. **Fondu de 220 ms** du squelette vers le contenu (`SkeletonSwap`), immédiat sous mouvement réduit.
5. **Premier chargement seulement.** Un rechargement garde le contenu affiché, sans revenir au squelette.
6. **Un vide n'est jamais montré avant la première lecture** : « aucune tâche » ou « crée ta première habitude » n'apparaissent qu'une fois la lecture faite.
7. **Les ronds restent dans les contrôles occupés** (bouton qui achète, ligne qui enregistre, lien « Restaurer ») : là l'attente appartient au contrôle, pas à la page.

Construction : le squelette vit dans le fichier de sa page et en réutilise les widgets. Quand une carte a des parties fixes et des parties issues des données, la même carte sert aux deux, avec des os quand la donnée manque (exemple : `_WeekScoreCard` dans `habits_screen.dart`).

## Périmètre

Toutes les pages atteignables depuis l'app qui affichaient un rond ou un écran vide pendant leur premier chargement.

Les écrans qu'aucun bouton n'ouvre gardent leur rond, pour ne pas habiller du code mort : `/rewards`, `/biannual-report`, `/app-modules`, `/stats` et `/family-time` (atteignables seulement par lien externe, et `/stats` et `/family-time` sont coupés sur iOS), `ScreenTimeSetupScreen`, `HabitStatsPage`, `NotificationSettingsScreen`. Leur suppression est proposée à Timo à part.

## Vérification

- Chaque page rendue en chargement et chargée, côte à côte (SE / 15 / Pro Max, Carbon, Cloud, Ember).
- Relecture par un agent de design indépendant.
- `flutter analyze`.
- Build iOS release.

## Après les relectures (retenu et fait)

**Relecture du code**
- Deux squelettes pouvaient rester affichés pour toujours :
  - grille d'apps du Control Center quand le menu reste non résolu ;
  - notes hors ligne : tri d'une liste constante vide.
- Retours au squelette à chaque rechargement : score du Control Center, bouton « Réessayer » du paywall.
- Zéros affichés avant la lecture : pourcentage de la semaine des habitudes, historique des tâches.
- Les lectures des tâches et des habitudes valent pour un compte : après un changement de compte, retour au squelette.
- Profil : « Enregistrer » reste éteint si le profil n'a pas été lu.

**Relecture design**
- Plus de saut à l'arrivée des données :
  - la hauteur d'un os de texte est mesurée sur le vrai style et suit la taille de texte du téléphone ;
  - les badges d'importance ont leur vraie hauteur ;
  - les mois de l'agenda gardent leur place ;
  - la barre « Ta position » du classement est dans le squelette.
- Libellés fixes dessinés pour de vrai : « Mensuel / Hebdomadaire », « Tes amis », « Seuil / Actuel », « Autres tâches », corbeilles.
- Boutons dessinés pour de vrai : la touche dorée du paywall et « Démarrer la session ». Seuls leurs mots inconnus restent des os.
- Os plus présents en thème clair. Un bug du socle appliquait deux fois l'opacité pendant le balayage.
- En passant : en-tête des types d'événements sans chevauchement, date en français dans l'ajout d'événement, bouton « Enregistrer la sélection » en entier.

**Laissé tel quel**
- Titre « Tableau de … » tronqué sur l'accueil God : antérieur au lot.
- Tuiles d'événement noires en thème clair dans le tableau de bord : couleur codée en dur, antérieure au lot.
- Cases vides de la carte d'activité invisibles en Cloud : antérieur au lot.
