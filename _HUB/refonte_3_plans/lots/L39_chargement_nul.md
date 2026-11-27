# L39 — Temps de chargement nuls

Retour de Timo (22/11/2026) :
> « C'est pas une app en ligne. Tout est in app. Donc les temps de chargement doivent être nuls. Ne reviens pas tant que c'est pas le cas. »

## Constat (avant)

Banc `test_visual/zero_harness.dart` : vraie session restaurée depuis l'appareil, vrais providers et dépôts, réseau qui ne répond jamais. Les 18 pages montrent encore leur squelette à 500 ms (`zero_before*.txt` dans le scratchpad) :
godhome, basehome, tasks, habits, calendar, notes, event_types, dashboard, insights, rank, leaderboard, win_streak, profile, screen_time_manager, screen_time, ceo_mode, widget_config, upgrade.

Cause commune : chaque dépôt lit le réseau d'abord. Sa copie locale (OfflineCache, prefs) n'est lue que dans le `catch`, quand le réseau échoue : jamais pour le premier affichage. Et plusieurs données n'ont aucune copie : série (win streak), évènements, instantané du tableau de bord, historique Blackout, contrat et scores de la semaine, classement, sessions récentes. Les chaînes sont souvent séquentielles (accueil God : menu → données → série, 7 à 11 allers-retours).

## Règle (une seule mécanique)

1. **La première image vient de l'appareil.** Une page se construit sur la copie locale, lue de façon synchrone (`OfflineCache.peek*`, chargé en mémoire avant le premier écran par `OfflineCache.warmUp()` dans `main`). Le réseau ne fait que la mettre à jour ensuite, sans jamais revenir au squelette.
2. **Chaque lecture a deux moitiés.** `peekX()` : synchrone, depuis la copie ; null seulement si l'appareil ne l'a jamais eue. La lecture réseau : écrit sa réponse dans la copie.
3. **Toute donnée affichée a une copie.** Les données sans copie en reçoivent une, écrite à chaque lecture réseau réussie et à chaque écriture locale.
4. **Un compte créé sur l'appareil démarre avec une copie vide** (`OfflineCache.seedNewAccount`) : il n'a rien, ses pages le disent tout de suite.
5. **Les os ne restent que là où l'appareil n'a rien** : une installation neuve qui se connecte à un compte existant, le temps du premier téléchargement. Nulle part ailleurs.
6. **Les providers partagés** (tâches, évènements, habitudes) portent la copie du compte connecté dès leur premier accès ; un changement de compte prend la copie du nouveau.
7. **Une page ne lance pas ses lectures réseau à la chaîne avant d'afficher** : elle affiche la copie, puis rafraîchit.

## Vérification

- Banc « réseau muet » avec copie d'un nouveau compte : les 18 pages sans aucun os à la première image.
- Même banc avec des données d'exemple dans la copie : le contenu s'affiche à la première image.
- Même banc sans aucune copie (installation neuve, compte existant) : les os restent (pas d'état vide mensonger).
- `flutter analyze`, build iOS release.

## Résultat

Banc « réseau muet » (`test_visual/zero_harness.dart`, `zero_pages_test.dart`, hors git ; une page par processus, `ZERO_MODE=new|data|fresh ZERO_ONLY=<page>`) :
- **Nouveau compte** : les 18 pages sans aucun os ni rond dès la première image, aucune erreur.
- **Copie avec contenu** : accueils, tâches, habitudes, planning, notes, types, tableau de bord, série : le contenu est là dès la première image (série 5, tâches, coche du jour, évènement du jour…).
- **Appareil qui ne garde rien** (installation neuve, compte existant) : les os restent jusqu'au premier téléchargement, sans faux état vide.

Ce qui a été fait, par donnée : tâches et évènements (copie complète, plus d'écrasement par une lecture partielle), habitudes et validations (par jour et par semaine, jours sans copie = rien de fait sur cet appareil), notes, objectifs, types, contrat et scores de la semaine, réglages, instantané du tableau de bord et score, série, sessions récentes et terminées, profil, rang, classement, amis, noms affichés, historique Blackout et minutes Focus, blocages iPhone et jetons (lus en synchrone), dernier état du hub, état de Blackout (restauré avant la première image), choix des widgets (miroir), offres du paywall (libellés gardés pour l'appareil ; l'achat relit l'offre), forfait d'un compte créé sur l'appareil (gratuit tant que le serveur ne dit pas autre chose).

## Relecture du code (deux passages)

Corrigé après le premier :
- Notes : la copie suit chaque écriture ; rien n'est enregistré avant la première lecture du serveur ; ce qui est tapé avant attend cette lecture, puis est enregistré, ou abandonné si le serveur a un texte plus récent.
- Tableau de bord : « Confirmer » (hier) attend le serveur ; les coches survivent au rafraîchissement.
- Habitudes : un toucher écrit l'état voulu au lieu d'inverser celui du serveur (une copie ancienne ne peut plus décocher une habitude faite ailleurs).
- Compte neuf : seulement s'il a été créé depuis cet appareil (formulaire d'inscription, ou première connexion Apple/Google).
- Copies écrites pour le compte qui a lancé la lecture (un changement de compte pendant une lecture n'écrit plus dans la copie de l'autre).
- Seuil des objectifs protégé comme les champs texte ; tâche supprimée retirée de la copie.

Validé tel quel : offres du paywall gardées pour l'appareil (sur iPhone l'essai suit l'identifiant Apple ; le rappel ne part que pour un vrai essai).

Laissé, antérieur : hors ligne, « Confirmer » agit sur la copie de l'appareil, comme avant (les écritures partent en file d'attente).
