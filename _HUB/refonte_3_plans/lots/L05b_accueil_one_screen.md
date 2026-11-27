# L05b — Accueil de base : un seul écran, menu latéral, pas de carte d'autorisation

Modèle : **Haiku** · Après L06 · Dépend de : L05 (fusionné) · Bloque : L12a.

Retours de Timo du 10/10/2026, après test sur son iPhone (décisions D6, D7, D9 du
PLAN). Ce lot retouche l'accueil de base livré par L05. Il ne touche **pas** au
Control Center God, sauf pour son menu latéral (point 2).

## Avant tout

1. Mise en place (PLAN §4.6) dans `~/ceo_os-lots` : arbre propre, puis
   `git checkout -b lot/L05b-accueil-one-screen refonte/3-plans`.
2. `flutter pub get`, puis état de départ `flutter analyze` et
   `LANG=en_US.UTF-8 flutter test` (sortie complète dans un fichier). Note les
   nombres exacts (erreurs / warnings / infos, tests).
3. Lis `_HUB/refonte_3_plans/PLAN.md` (§1, §3.2, §4.5, §6, §7), puis ce brief.
   Charge le skill `clean-build-flutter`.

## Ce que voit Timo aujourd'hui (fichiers réels)

- `lib/features/base_home/base_home_screen.dart` : barre du haut
  (`base_home_top_bar.dart` : icône profil → `context.push('/profile')`, pastille
  « Passer Pro », série), puis le hub **dans un défilement**, puis la carte
  Blackout fixée en bas (`lib/features/ceo_mode/widgets/blackout_entry_card.dart`).
- `lib/features/screen_time_manager/screen_time_hub.dart`, de haut en bas :
  carte « Activer Temps d'écran » (si accès non accordé), carte « Bloquer apps et
  sites », résumé natif Aujourd'hui / 7 j (`PrivateScreenTimeSummary`, iOS ;
  tuiles de repli ailleurs), tuiles **Accès** et **Rang**, ligne **Stats** →
  `/insights`, cartes « bientôt » **Offline Together** et **Amis & Classement**.
- `lib/features/screen_time_manager/screen_time_access.dart` : source unique de
  l'accès, utilisée par la carte « Activer » et la tuile Accès.
- Le menu latéral du Control Center God : `_SecondaryMenuSheet` et
  `_openSecondaryMenu()` dans `lib/features/home/home_screen.dart` (≈ l. 540 et
  1682) : Profil & réglages → `/profile`, Configuration des widgets →
  `/widget-configuration`, Upgrade → `/upgrade`, Stats avancées → `/stats`
  (caché sur iOS), interrupteurs de modules, personnalisation.

## À faire

### 1. Plus aucune invitation à autoriser Temps d'écran (D6)

- Retire de l'accueil la carte « Activer Temps d'écran » **et** la tuile Accès.
- L'autorisation Apple est demandée **au moment où l'utilisateur veut bloquer pour
  la première fois** :
  - **Bloquer apps et sites** : vérifie ce qui se passe aujourd'hui quand on touche
    la carte sans accès accordé (iOS). Si l'utilisateur arrive sur un écran
    d'explication ou de réglage au lieu de la demande système, change-le : le
    toucher déclenche directement la demande système (même appel que celui
    qu'utilise aujourd'hui `/screen-time-setup` ou `ScreenTimeSetupController`),
    puis, si l'accès est accordé, ouvre `/screen-time`. Refus : on reste sur
    l'accueil, sans carte ni message permanent.
  - **Blackout** : vérifie que le démarrage d'une session demande déjà
    l'autorisation (`lib/core/providers/ceo_mode_provider.dart`). Si c'est le cas,
    ne change rien ; sinon, signale-le dans le rapport sans le modifier (le
    fichier n'est pas à toi).
- Si `screen_time_access.dart` n'a plus d'utilisateur, supprime-le avec ses tests
  (code devenu mort, clean-build). Garde ce dont l'accueil a encore besoin.

### 2. Stats dans le menu latéral, comme avant (D7)

- L'icône utilisateur de l'accueil de base **ouvre le menu latéral**, avec la même
  apparence et la même animation que celui du Control Center, au lieu d'ouvrir
  `/profile`.
- **Une seule implémentation** : sors `_SecondaryMenuSheet` et son ouverture de
  `home_screen.dart` dans un widget public partagé
  (`lib/features/home/widgets/side_menu.dart`). Il prend la liste de ce qu'il doit
  montrer :
  - **Gratuit et Pro** : Paramètres (`/profile`), Widgets (`/widget-configuration`),
    Stats (`/insights`). Rien d'autre.
  - **God** : ce qu'il montre aujourd'hui, mais l'entrée Stats ouvre `/insights`
    et est visible sur toutes les plateformes (elle n'est plus cachée sur iOS).
- Retire la ligne Stats de l'écran principal.
- `/insights` est créé par un lot ultérieur (L10) : la navigation vers
  `'/insights'` est attendue même si la route n'existe pas encore.

### 3. Un seul écran, sans défilement, Blackout en bas (D9)

- `BaseHomeScreen` ne défile plus : aucun `ListView`, `SingleChildScrollView` ni
  autre `Scrollable` dans l'accueil de base.
- Contenu, de haut en bas : barre du haut ; carte « Bloquer apps et sites » ;
  résumé Aujourd'hui / 7 j (natif sur iOS, tuiles de repli ailleurs) ; tuile Rang ;
  puis, collée en bas, la carte Blackout.
- Retire les deux cartes « bientôt » (Offline Together, Amis & Classement) de
  l'accueil de base : elles ne tiennent pas dans un seul écran. Ne supprime pas
  les écrans ou clés qu'elles utilisent ailleurs.
- Tout doit tenir de l'iPhone SE (375 × 667 pt) à l'iPhone Pro Max (440 × 956 pt)
  et sur iPad (l'app est universelle) : l'espace libre se répartit (`Expanded`,
  `Flexible`, `Spacer`), la carte « Bloquer » peut rétrécir sans que son texte
  déborde, et sur iPad le contenu garde une largeur maximale centrée comme le
  reste de l'app.
- Respecte `UI_DESIGN_RULES.md` : mêmes cartes, mêmes rayons, mêmes espacements.

## Possède

`lib/features/base_home/**`, `lib/features/screen_time_manager/screen_time_hub.dart`,
`lib/features/screen_time_manager/screen_time_hub_source.dart`,
`lib/features/screen_time_manager/screen_time_access.dart`,
`lib/features/screen_time_manager/screen_time_manager_screen.dart`,
`lib/features/home/home_screen.dart` (le menu latéral seulement),
`lib/features/home/widgets/side_menu.dart` (nouveau), `test/base_home_test.dart`,
`test/side_menu_test.dart` (nouveau), bloc de traduction `L05` (les clés qui ne
servent plus sont retirées, les nouvelles y sont ajoutées, en `'en'` ET `'fr'`).

## Ne touche pas

L'onboarding et la checklist first-run (L12a, L12), `ceo_mode_screen.dart` et
`ceo_mode_provider.dart`, le paywall, `legacy/screen_time_screen.dart` (Timo a
choisi de le garder tel quel), les écrans God eux-mêmes.

## Règles

- Aucun texte visible en dur : tout passe par `language.t(...)`, en anglais ET en
  français (tutoiement). Apple a déjà refusé l'app pour de l'anglais montré à un
  utilisateur français.
- Tu ne peux pas parler à Timo : une décision produit qui n'est pas dans ce brief
  ⇒ arrête-toi proprement et pose la question dans ton rapport.

## Gates de fin

- [ ] `test/base_home_test.dart`, mis à jour :
  - aucun `Scrollable` sous `BaseHomeScreen` ;
  - aucun débordement (`tester.takeException()` nul) et carte Blackout visible
    entièrement à l'écran, à 375 × 667, 393 × 852, 440 × 956 et 1024 × 1366 ;
  - ni carte « Activer », ni tuile Accès, ni ligne Stats, ni cartes « bientôt » ;
  - le test « rien en anglais quand la langue est le français » reste vert.
- [ ] `test/side_menu_test.dart` : tier `free` ⇒ exactement Paramètres, Widgets,
  Stats ; tier `god` ⇒ les entrées du Control Center, Stats comprise ; taper
  l'icône utilisateur de l'accueil de base ouvre le menu (pas `/profile`).
- [ ] Un test prouve que toucher « Bloquer apps et sites » sans accès déclenche la
  demande d'autorisation (canal ou contrôleur simulé), et qu'avec l'accès il ouvre
  `/screen-time`.
- [ ] `grep -rn "_SecondaryMenuSheet" lib/` → aucun résultat.
- [ ] `flutter analyze` : 0 erreur, aucun nouveau warning.
- [ ] `LANG=en_US.UTF-8 flutter test` : tout vert (ligne `All tests passed!`).
- [ ] Captures simulateur en français de l'accueil Gratuit à 375 × 667 et
  440 × 956, et du menu latéral ouvert, dans `_HUB/refonte_3_plans/captures/`
  (harnais jetable autorisé, supprimé ensuite ; si impossible, dis-le).
- [ ] Commit sur `lot/L05b-accueil-one-screen`, message en français, pas de push.

## Rapport final

Hash du commit, fichiers touchés, comportement exact du premier blocage sans
accès (iOS), ce que fait le démarrage Blackout sans accès, chemins des captures,
sorties exactes des gates, questions pour Timo.
