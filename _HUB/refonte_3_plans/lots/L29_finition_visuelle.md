# L29 — Finition visuelle : objectif, carte Blackout, paywall

Fait par l'orchestrateur (Opus), le 20/11/2026. Retour de Timo du même jour, décision **D19** :

> « Sur le principe c'est bon, esthétiquement tu as été feignant, c'est cata. [...] Ne
> reviens pas me voir tant que c'est amateur et AI comme ça. »

Méthode : chaque écran est rendu en PNG (banc `test_visual/`, hors git, police SF Pro
du Mac) sur iPhone SE (375 × 667), iPhone 15 (393 × 852) et Pro Max (430 × 932), dans
les thèmes carbon et ember. On corrige jusqu'à ce que le rendu soit propre, puis une
revue de design indépendante passe dessus.

## 1. Onboarding : l'objectif

L'utilisateur règle lui-même combien il veut regagner : − / + par quarts d'heure (on
peut maintenir appuyé pour défiler), plafonné à la durée qu'il a déclarée. Sous le
chiffre : une barre de la durée déclarée, avec la part regagnée allumée, le temps
d'écran restant et l'équivalent en jours par an.

## 2. Création de compte

Le champ « Nom » reprend le prénom donné au début de l'onboarding.

## 3. La carte Blackout de l'accueil

**But** : lancer une session en deux gestes depuis l'ouverture de l'app (vérifier la
durée, maintenir), en sachant exactement à quoi on s'engage.

**Critères**
- La durée est l'élément le plus grand de la carte, avec l'heure de fin (« Fin à
  19:24 ») : c'est à cela que l'utilisateur dit oui.
- La règle qui fixe la durée et le bouton qui lance sont en bas, sous le pouce ;
  l'espace libre va au chiffre, au centre.
- La limite du plan est dans la règle : au-delà de 30 min (gratuit), les crans sont
  éteints derrière un cadenas « Pro ». Les toucher ouvre le paywall, et les forcer en
  glissant donne un retour haptique.
- Le lancement : un appui maintenu d'une seconde, le bouton se remplit. Relâcher avant
  la fin annule toujours, même un toucher très bref. Un toucher trop court secoue le
  bouton et affiche « Garde appuyé une seconde ».
- Matière : une éclipse (Blackout, la lumière qui s'éteint) dans le coin, avec un
  disque, une couronne et le point de lumière tourné vers le chiffre. Même nuit dans
  tous les thèmes, grain fin, bord éclairé. Aucun texte n'est réduit pour tenir.

**Contraintes** : de 160 à 450 points de haut selon l'appareil, sur un seul écran sans
défilement. Quatre densités choisies selon la hauteur :
- mini (aperçu de l'onboarding, petits Android) ;
- compacte (SE) ;
- normale (iPhone 15) ;
- haute (Pro Max).

États couverts : prêt, Pro (toutes durées), session en cours (compte à rebours,
progression, « Ouvrir la session »), session du jour épuisée (« La prochaine dès
minuit », « Débloquer l'illimité »).

Pour laisser la place au héros, les tuiles du haut de l'accueil sont plus serrées :
- la carte « Bloquer apps et sites » est en version compacte ;
- le rang tient sur une ligne.

Une ombre qui transparaissait sous les pastilles de la barre du haut est retirée au
repos.

## 4. Le paywall

**But** : transformer le moment où l'on touche une limite (ou la fin de l'onboarding)
en abonnement, honnêtement : on voit ce qu'on obtient, ce que ça coûte, quand on paie,
et on commence en un geste.

**Critères**, d'après les paywalls qui convertissent le mieux (Opal, Calm, Headspace,
la frise d'essai de Blinkist) :
- une seule image qui porte la marque : le lever du soleil sur l'horizon, la lumière
  qui revient (WakeApp, l'éveil ; la réponse à l'éclipse de Blackout) ;
- une seule couleur d'accent, l'ambre de cette lumière, pour ce qui est choisi et pour
  le bouton ; tout le reste dans les gris de la nuit (fini les pastilles arc-en-ciel) ;
- ce que donne le plan sous forme de liste cochée, avec une seule coche partout ;
- les prix côte à côte, le mensuel marqué de ce qu'il économise face à l'hebdomadaire
  (« Économise 24 % »), calculé sur les prix du store, arrondi vers le bas ;
- l'essai sur une frise de trois jours allumée (aujourd'hui, le rappel, le premier
  prélèvement avec son vrai prix), puis « Rien à payer aujourd'hui » sous le bouton ;
- le bouton est l'élément le plus lumineux de la page, avec un texte foncé sur l'ambre.

**Contraintes** :
- tient sur SE en feuille, sans défilement (densité serrée sous 660 points) ;
- mentions de renouvellement, « Restaurer les achats », conditions et confidentialité
  (App Store 3.1.1, 3.1.2) ;
- les prix ne viennent que du store ;
- l'essai n'apparaît que s'il est éligible, et jamais sur Pro ;
- la page est sombre dans tous les thèmes ;
- contraste AA.

La même surface sert à la feuille, au plein écran de fin d'onboarding (offre centrée)
et à l'onglet de mise à niveau.
