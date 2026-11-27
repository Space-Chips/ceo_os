# L42 — Retouches de design (avatar, mini-app, paywall, tuiles)

Retour de Timo (23/11/2026), sur la liste d'idées des agents d'esthétique :
> « Fais l'avatar du narrateur, l'encart aucune mini-app, tout ce que tu as proposé pour paywall, et le nom des tuiles décalé. »

## Ce qui change

1. **Avatar du narrateur** : l'orbe générique (`NarratorOrb`) devient la marque WakeApp (`NarratorMark`, `assets/brand/wakeapp_mark.png`, 192 px), coins arrondis, filet clair, respiration légère (immobile en mouvement réduit). Préchargée au lancement ; tant qu'elle n'est pas décodée, un carré sombre tient sa place (jamais de trou).
2. **Accueil God sans mini-app** : la boîte « aucune mini-app » devient une rangée « Ajouter une mini-app — Choisis jusqu'à 4 apps » qui ouvre le choix des mini-apps.
3. **Paywall** :
   - Hiérarchie inversée : deux cartes de plan (Pro « Recommandé », God dessous avec « + Notes, Habitudes, Planning, Widgets ») ; la période (Mensuel / Hebdomadaire, avec l'économie) devient un petit sélecteur sous les cartes.
   - Plein écran : le ciel vide en haut est occupé par l'horizon agrandi, sans cadre de carte.
   - Le « badge de rang 3D » de la liste désignait la rangée Rang de l'accueil : remplacé par une rosette plate aux couleurs du rang, valeur en couleur de texte (contraste).
4. **Noms des tuiles** : alignés sur l'icône (retrait de 16 pt), réduits plutôt que coupés quand ils sont longs.

Ajouté au paywall sans avoir été demandé (à garder ou retirer selon Timo) :
- le sous-titre sous « Reprends ton temps. » est retiré (la liste juste dessous dit la même chose) ;
- une offre sans essai dit, à la place de la frise d'essai, son prix aujourd'hui, sa fréquence et la date du prochain prélèvement, avec « Sans engagement » sous le bouton ;
- un abonné voit « Ton plan » sur sa carte et « Ton plan actuel » à la place de l'achat, avec « Gérer l'abonnement ».

## Vérification

- Rendus SE / 15 / Pro Max, sombre et clair : intro et objectif du guide, accueil God 0 à 4 mini-apps, accueil gratuit et Pro, paywall feuille et plein écran dans tous ses états (essai, sans essai, hebdo, chargement, prix absent, abonné). Bancs hors git (`test_visual/`).
- Relecture indépendante des rendus du paywall. Corrigé :
  - le sélecteur de période se lisait mal (segment choisi presque invisible, économie en gris) : segment plus clair, économie en ambre ;
  - le prix du plan non choisi était le chiffre le plus brillant : passé en gris ;
  - une offre sans essai répétait son prix trois fois sur une frise grise : une ligne « 1,99 € aujourd'hui, puis chaque semaine » et la date du prochain prélèvement, à la même hauteur (rien ne bouge en changeant de période).
- Laissé, antérieur au lot : « gratuit » dit plusieurs fois dans l'essai, marge haute de l'en-tête, fond du thème clair, liens du pied de page à 38 pt, message « prix absent », bouton en chargement.
- `flutter analyze` : aucune erreur (2 infos antérieures dans l'inscription).
