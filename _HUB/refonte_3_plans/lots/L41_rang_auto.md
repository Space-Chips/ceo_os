# L41 — Le paquet de rang s'ouvre tout seul

Retour de Timo (23/11/2026) :
> « Pour l'animation d'évolution des rangs, quand l'utilisateur ouvre rang ça déclenche direct (quand je fais tester à des potes ils réalisent pas qu'il faut rester appuyé). »

Avant : le paquet scellé (`RankUnlockOverlay`) ne s'ouvrait que sous un appui maintenu (« MAINTIENS POUR OUVRIR ») ; relâché trop tôt, la charge retombait. Les personnes qui le voyaient pour la première fois ne le devinaient pas.

Maintenant : le paquet monte à l'écran, se charge tout seul (la fêlure lumineuse, la rampe haptique), puis éclate et révèle le rang. Un toucher l'ouvre tout de suite. L'indication « Maintiens pour ouvrir » est retirée ; la barre de charge reste. Mouvement réduit : le paquet s'ouvre aussitôt, révélation en fondu.

Vérifié au banc (`test_visual/l41_pack_test.dart`, hors git), sans aucun toucher : à 0,4 s le paquet arrive, à 1,6 s il se charge, à 5,2 s « Rang débloqué — BRONZE » et le bouton. `flutter analyze` : aucune erreur.
