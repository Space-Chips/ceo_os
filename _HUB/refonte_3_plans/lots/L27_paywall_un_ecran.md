# L27 — Un paywall qui tient sur un écran, et qui donne envie

Modèle : **Haiku** · Après L25 · Retour de Timo du 20/11/2026 (décision **D17**).

> « Bien trop long et monochrome. On sait pas où donner de l'œil et tout n'est pas
> visible sur un écran, il faut scroller. Regarder comment font les apps à succès
> (Opal par ex) et refaire. »

## Règle D11

Aucun test, aucune capture, aucun build. `flutter analyze` : 0 erreur, aucun nouveau
warning. **Ne contourne jamais le hook git** (guillemets typographiques interdits).

## Ce qui ne change pas

La logique d'achat est juste et reste telle quelle : choix Pro / God, options lues
dans le store (`BillingPackageOption`, prix `priceLabel` du store, jamais en dur),
essai seulement sur God et seulement si le store le propose, états « plan actuel » /
« gérer l'abonnement », restauration, demande de notification après un essai.
Exigences Apple (3.1.2) : prix et période visibles, conditions de l'essai et du
renouvellement automatique près du bouton, liens Conditions et Confidentialité,
« Restaurer les achats ». Tout cela reste, en plus compact.

## Ce qui change (le modèle : Opal, Headspace, Duolingo Super)

Une seule page, **sans défilement sur un iPhone SE (667 pt) comme sur un iPhone 15**,
et un seul endroit où regarder à chaque étage :

1. **En-tête** : bouton fermer discret en haut à droite ; un titre-promesse en gros
   (FR « Reprends ton temps. » / EN "Take your time back."), une ligne en dessous qui
   dit le plan choisi (« God : tout WakeApp, sans limite. » / « Pro : Blackout
   illimité et stats avancées. »).
2. **Choix du plan** : un sélecteur segmenté compact Pro | God (God présélectionné
   comme aujourd'hui), God porte un badge coloré « 14 jours offerts » quand l'essai est
   proposé.
3. **Ce que tu gagnes** : **4 lignes au plus**, chacune avec une icône **colorée**
   (couleurs distinctes, pas de gris). God : « Tout Pro » puis les modules en une
   rangée de petites pastilles (Notes, To-Do, Habitudes, Planning, Tableau de bord,
   Widgets) au lieu de 8 lignes.
4. **Prix** : les options du plan (mensuelle, hebdomadaire…) côte à côte en cartes
   compactes ; la sélectionnée est cerclée de la couleur d'accent ; prix du store.
5. **Essai** : la frise en **une ligne horizontale** de trois points (« Aujourd'hui :
   gratuit · J12 : rappel · J14 : {prix} ») au lieu de la carte haute actuelle
   (`trial_timeline_card.dart` : refais-la en version compacte, supprime l'ancienne si
   plus rien ne l'utilise).
6. **Bouton** : pleine largeur, **dégradé de couleur d'accent** franc (pas de gris),
   texte « Commencer mes 14 jours gratuits » / « Passer à Pro » selon le cas.
7. **Sous le bouton** : la mention de renouvellement en 2 lignes au plus, puis une
   seule rangée « Restaurer · Conditions · Confidentialité ».

Couleurs : une couleur d'accent chaude et vive pour le bouton, le plan sélectionné et
le badge d'essai, des couleurs franches et distinctes pour les icônes. Définis-les
dans le thème (`AppColors`) plutôt qu'en dur dans le widget, lisibles en clair comme
en sombre (contraste 4,5:1 pour le texte). Aucun chiffre inventé (pas de « 50 000
utilisateurs », pas de note) : seulement ce qui est vrai.

Hauteur : calcule le budget (en-tête, sélecteur, 4 lignes, cartes de prix, frise,
bouton, mentions) et prouve dans le rapport qu'il tient dans 667 pt moins les marges
système. Un défilement n'est permis qu'en secours, pour les très grandes tailles de
texte d'accessibilité.

## Avant tout

Travaille dans `/Users/timo/ceo_os-lots-b` (branche `lot/L27-paywall-un-ecran` déjà
créée depuis `refonte/3-plans`, ne la recrée pas) ; `flutter pub get`. Lis ce brief, le
PLAN (D1 prix et essai, D17), puis en entier `lib/components/premium_paywall.dart`,
`lib/components/trial_timeline_card.dart`, `lib/core/services/billing_service.dart`
(options), `lib/core/services/trial_offer.dart`, `lib/core/theme/app_colors.dart`, et
les clés `paywall_*` de `language_overrides.dart`. Charge le skill
`clean-build-flutter`.

## Possède

`lib/components/premium_paywall.dart`, `lib/components/trial_timeline_card.dart`,
`lib/core/theme/app_colors.dart` (ajout des couleurs du paywall), un bloc `// >>> L27`
dans `language_overrides.dart` (en ET fr) et le retrait des clés `paywall_*` devenues
mortes. **Ne touche pas** à l'onboarding ni à l'accueil (lots L26, L28 en parallèle).

## Fin

`flutter analyze` propre ; commits en français sur `lot/L27-paywall-un-ecran`, terminés
par `Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>` ; pas de push ; arbre
propre. Rapport : commits, structure finale de la page étage par étage avec les textes
FR/EN, le budget de hauteur chiffré pour 667 pt, les couleurs ajoutées, ce qui a été
supprimé, sortie d'analyze.
