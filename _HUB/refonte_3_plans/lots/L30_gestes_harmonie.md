# L30 — Gestes de Blackout, harmonie de l'accueil, apps choisies une seule fois

Retour de Timo après test iPhone (21/11/2026), D20.

## 1. Carte Blackout : deux gestes

**But.** Ouvrir Blackout d'un toucher, comme avant ; lancer une session d'un appui
maintenu sur le bouton, sans passer par l'écran.

**Critères.**
- Un toucher n'importe où sur la carte (titre, chiffre, fond, bouton) ouvre l'écran Blackout.
- Un appui d'une seconde sur « Maintiens pour lancer » lance la session ; la toute
  première fois, le briefing de deux phrases passe avant, puis la session part sans
  second geste.
- Un appui relâché avant la fin (au-delà de 250 ms) : rien ne s'ouvre, rien ne part,
  le bouton dit « Garde appuyé une seconde ».
- La règle garde son geste : glisser règle la durée, toucher un cran le choisit ou ouvre
  l'offre ; elle n'ouvre jamais l'écran.

**Contraintes.** Le bouton prend le toucher à la carte (reconnaisseur de tap, pas de
pointeurs bruts) ; la durée de l'appui se lit sur la charge, pas sur l'horloge.
Accessibilité : toucher = ouvrir, appui long = lancer.

## 2. Accueil : harmonie

**But.** L'accueil se lit comme une seule composition : Temps d'écran en haut (bloquer,
mesurer, progresser), Blackout en bas.

**Critères.** La carte « Bloquer apps et sites » a la hauteur du résumé natif (104), son
rayon (20), sa matière et sa marge (16) ; titre sur deux lignes à 22 pt ; état sur une
ligne ; pictogramme de 56. Le rang passe au rayon 20. Blackout reste au moins « compact »
sur SE.

## 3. Config : les apps choisies une seule fois

**But.** L'utilisateur choisit ses apps une seule fois. Sur iPhone, Apple n'autorise que
son propre sélecteur et interdit de pré-cocher : la grille de WakeApp devant lui faisait
choisir deux fois les mêmes apps.

**Critères.**
- iPhone : plus d'étape « pièges » ; l'étape d'accès dit « Choisis les apps qui te volent
  ce temps. Apple te demandera d'abord ton accord. », bouton « Choisir mes apps » →
  accord d'Apple → sélecteur d'Apple (titre « Tes pièges », consigne en tête, en
  français, dans le clair ou le sombre de l'app) → « N apps bloquées 15 min par jour ».
  L'aperçu compte les apps choisies (« 2 apps · 15 min par jour »).
- Android : inchangé, la grille est le choix (rien à recocher).
- Le bouton principal reste à la même place d'une étape à l'autre (pied de l'étape).

**Contraintes.** D16 conservé (accès dans la config, 15 min par jour à la création du
compte). Sélecteur d'Apple : seuls son titre, ses deux boutons, sa consigne et son
apparence sont réglables.

## 4. Bouton principal de l'app

**But.** Le bouton principal se lit au premier regard comme celui à presser, dans tous
les thèmes.

**Critères.** Touche pleine éclairée par le haut, comme les boutons du paywall et de
Blackout ; dans un thème gris (Carbon) le remplissage est la couleur du texte, plus
jamais l'argent qui avait l'air désactivé ; ailleurs l'accent. Rayon 18. Désactivé =
remplissage à 10 %. En chargement, il garde sa couleur.

## 5. Paywall sans prix

Quand le store ne renvoie aucun prix pour l'offre affichée, une ligne le dit à la place
des prix, et le bouton reste éteint.

## Vérification

Rendus SE / 15 / Pro Max (carbon, ember) de l'accueil, de la carte, de la config iPhone et
Android et du paywall ; gestes testés (toucher, appui 0,6 s, appui 1,3 s, règle) ; relecture
par un agent de design indépendant ; `flutter analyze` sans nouveau problème ; build iOS
release.

## Après la relecture de design

Retenu et corrigé : l'objectif de l'aperçu suit le contrôle pendant qu'il bouge ; au
dévoilement, le bouton de l'aperçu est atténué et 22 pt séparent l'aperçu du vrai bouton ;
« Apple te demandera d'abord ton accord » passe en légende au-dessus du bouton ; le
paywall sans prix propose « Réessayer » ; médaille de rang alignée sur la marge de 16 ;
tuiles de repli à 104 pt.

Non retenu dans ce lot, proposé à Timo : avatar du narrateur (étincelle dans un rond
argenté), noms anglais des thèmes et contraste des thèmes Pro, emplacements en pointillés
de l'aperçu, carrés à initiale de la grille Android.
