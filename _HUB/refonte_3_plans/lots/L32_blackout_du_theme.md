# L32 — Blackout dans le thème, essai Pro, paywall plein écran

Retour de Timo (22/11/2026) sur L31, décision D22 :
> « L'harmonisation j'aime pas. Le problème c'était pas les différences entre anciens blocs. C'est le fait que le nouveau bloc Blackout n'ait aucun rapport avec le reste. Et même il s'adapte pas aux différents thèmes. »

## 1. Retour sur L31

L'harmonisation des anciens blocs est annulée : la carte Bloquer, les tuiles (app et extension Apple) et le rang reviennent à leur état de L30, et `HomeCardStyle` est supprimé.

Deux points de L31 sont gardés :
- **Filtre « cet appareil » du résumé natif** : avant, le Mac partagé gonflait la moyenne.
- **Paywall « Pro d'abord »**, ainsi que deux corrections de détail (pastille « Passer Pro » ajustée à son texte, halo de checklist fin).

## 2. Carte Blackout : une carte de l'accueil, aux couleurs du thème

**But.** Blackout appartient à l'accueil dans chacun des cinq thèmes (Carbon, Ember, Cloud, Violet, Desert). Il reste le héros par sa taille, son éclipse et sa touche.

**Critères.**
- **Matière** : la même que la carte Bloquer (verre `backgroundLight` à 50 %, liseré `glassBorder`), coins de 20 pt comme les autres cartes. Plus de nuit fixe, de grain ni d'ombre noire.
- **Éclipse** :
  - couronne dans l'accent du thème, argentée en Carbon puisque l'accent y est gris ;
  - la lune reprend le fond de la page.
- **Règle** : crans allumés et aiguille dans la même lumière ; libellés dans les couleurs de texte du thème.
- **Touche** : le bouton principal de l'app (`primaryActionFill`), avec la règle de contraste `AppColors.inkOn`. La charge est la touche assombrie vers son texte, pour rester lisible dans tous les thèmes.
- **Autres états** :
  - « en cours » (pastille, barre de progression) et « session épuisée » utilisent la même palette ;
  - la carte se redessine au changement de thème.

**Contraintes.** Gestes inchangés (toucher pour ouvrir, maintenir pour lancer). Les couleurs fixes `blackout*` sont supprimées d'`AppColors`.

## 3. Paywall

- **Essai.** Essai gratuit de 14 jours sur le Pro mensuel, posé dans App Store Connect sur les 175 pays, comme pour God. Le paywall affiche l'essai de l'offre sélectionnée, quelle qu'elle soit ; il ne le réservait plus à God.
- **Plein écran.** L'en-tête est en haut, avec un grand titre seulement à partir de 720 pt de haut. L'offre est répartie sur la hauteur, la plus grande part de l'espace au-dessus du bouton. La page défile seulement si le texte ne tient pas.

## Vérification

- Rendus des 5 thèmes (accueil et états de la carte) et du paywall (plein écran et feuille, SE / 15 / Pro Max).
- Gestes testés.
- Relecture par un agent de design indépendant.
- `flutter analyze`.
- Build iOS release.

## Après la relecture de design (retenu et fait)

- **Charge du bouton.** La touche est assombrie au tiers vers son texte, avec un bord lumineux de 2 pt qui mène la charge.
- **Thèmes clairs.**
  - Crans allumés et aiguille dans la teinte profonde de l'accent, sans halo.
  - Lune à 7 % d'encre.
  - Couronne plus forte et bord plus fin.
- **Lisibilité de la règle.** Libellés verrouillés et cadenas « Pro » relevés (opacité 62 % et 80 %).
- **Session épuisée.** Coche teintée de la lumière du thème, plus d'un gris d'aspect désactivé.
- **Paywall plein écran.** L'espace en plus va surtout sous l'en-tête : plus de trou au-dessus du bouton. Le titre tient sur une ligne et se réduit si besoin.
- **Faux positif.** La coupure sur SE signalée par la relecture venait d'un rendu antérieur à la correction.
