# L05 — Accueil de base + bascule de forme

Modèle : **Sonnet** · Vague 2 · Dépend de : L02 · Bloque : L11, L12.

## Avant tout

1. `flutter pub get`, état de départ `flutter analyze` + `LANG=en_US.UTF-8 flutter test`.
2. Lis `_HUB/refonte_3_plans/PLAN.md` en entier (§1, §2.6, §2.7, §4.3 surtout).
3. Lis `UI_DESIGN_RULES.md` à la racine. Charge le skill `clean-build-flutter`.

## Objectif

En Gratuit et en Pro, l'app **est** la mini-app Temps d'écran, avec Blackout en
bas. En God, l'accueil reste le Control Center actuel. La forme change à chaud
quand le plan change (achat, expiration, restauration), sans redémarrer l'app.

## État actuel (vérifié le 09/10/2026)

- `/home` → `lib/features/home/home_screen.dart` (Control Center : barre du haut,
  carte Dashboard, grille de 4 slots, carte Blackout `_CeoModeCard`, tiroir).
- `lib/features/screen_time_manager/screen_time_manager_screen.dart` : en-tête
  sticky « ‹ Screen Time » + bouton Home (`go('/home')`), carte « Bloquer apps et
  sites » → `/screen-time`, stats aujourd'hui / moyenne 7 j
  (`PrivateScreenTimeSummary`), tuiles Accès et Rang, cartes « bientôt » Offline
  Together et Friends & Leaderboard. **Pas d'accès à Blackout.**
- Sur iOS, si l'accès Temps d'écran n'est pas accordé, `home_screen._openScreenTimeEntry`
  (≈ l. 364-377) envoie vers `/screen-time-setup`.

## À construire

1. **Extraire le contenu** de `screen_time_manager_screen.dart` dans un widget
   réutilisable (`ScreenTimeHub`), utilisé à deux endroits :
   - `BaseHomeScreen` (nouveau, `lib/features/base_home/`) : sans flèche retour ni
     bouton Home — c'est l'accueil ;
   - la route `/screen-time-manager` (slot God) : avec l'en-tête retour actuel.
2. **Blackout en bas de `BaseHomeScreen`** : extraire la carte Blackout du Control
   Center (`_CeoModeCard`) dans `lib/features/ceo_mode/widgets/blackout_entry_card.dart`
   et l'utiliser aux deux endroits. Une seule implémentation.
3. **Barre du haut de `BaseHomeScreen`** : profil / réglages (même destination
   qu'aujourd'hui), streak → `/win-streak`, et une pastille de plan :
   Gratuit → « Passer Pro » ouvre `showPaywall(context)` présélection Pro ;
   Pro → « Pro » ouvre `showPaywall(context, feature: PaidFeature.notes)`
   (présélection God). Pas de bouton Notes (God).
4. **Entrée Stats** : une tuile « Stats » dans le hub qui ouvre `/insights`
   (la route est créée par L10 ; si elle n'est pas encore fusionnée dans ton
   worktree, la tuile navigue quand même vers `'/insights'`).
   **Défaut existant à corriger (constat L04)** : les tuiles « Aujourd'hui » et
   « Moyenne 7 j » (`screen_time_manager_screen.dart` ≈ l. 393 et 402) ouvrent
   `/screen-time?section=logs`. Cette section n'existe que dans l'ancienne
   présentation de `legacy/screen_time_screen.dart`, jamais affichée : la cible
   est l'éditeur de blocage, pas un journal. Ces deux tuiles ouvrent désormais
   `/insights`. Ne touche pas à `legacy/screen_time_screen.dart` (Timo a choisi de
   garder son ancienne présentation).
5. **Accès Temps d'écran non accordé (iOS)** : le hub s'affiche quand même, avec en
   tête une carte « Activer Temps d'écran » qui mène à `/screen-time-setup`. Pas de
   redirection forcée.
6. **Bascule** : le builder de `/home` lit `EntitlementController` :
   `!isResolved` ⇒ écran de chargement neutre (pas de flash de la mauvaise forme) ;
   `tier == god` ⇒ Control Center ; sinon `BaseHomeScreen`. Un changement de plan
   reconstruit l'accueil.
7. **Control Center (God)** : la pastille « WakeApp Pro / Premium » affiche « God ».
   Retire au passage le code mort signalé : `_ModuleControlRow` (≈ l. 1098) et
   l'écriture de `home::<uid>::enabled_shortcuts_v2` qui n'a aucun effet.

Les cartes « bientôt » restent telles quelles.

## Possède

`lib/features/base_home/**` (nouveau), `lib/features/home/home_screen.dart`,
`lib/features/screen_time_manager/screen_time_manager_screen.dart`,
`lib/features/ceo_mode/widgets/blackout_entry_card.dart` (nouveau),
`lib/core/router/app_router.dart` (**uniquement** le builder de `/home`),
`test/base_home_test.dart` (nouveau), bloc de traduction `L05`.

## Ne touche pas

`ceo_mode_screen.dart` et `ceo_mode_provider.dart` (L06), le paywall (L08), les
gardes de route God (L11), l'onboarding et la checklist first-run (L12),
`legacy/screen_time_screen.dart`.

## Gates de fin

- [ ] Tests widget dans `test/base_home_test.dart`, avec un `EntitlementController` factice :
  - tier `free` ⇒ `BaseHomeScreen` affiché, carte Blackout présente, aucun texte « Notes / To-Do / Habits » ;
  - tier `pro` ⇒ idem, pastille « Pro » ;
  - tier `god` ⇒ Control Center ;
  - passage `free → god` puis `god → free` ⇒ l'accueil change sans nouvelle navigation ;
  - `isResolved == false` ⇒ ni l'un ni l'autre.
- [ ] `grep -rn "_ModuleControlRow\|enabled_shortcuts_v2" lib/` → aucun résultat.
- [ ] `grep -rn "supabase\|Supabase" lib/features/base_home/` → aucun résultat (pas d'accès données dans les widgets).
- [ ] `flutter analyze` : 0 erreur, aucun nouveau warning sur les fichiers touchés.
- [ ] `LANG=en_US.UTF-8 flutter test` : tout vert.
- [ ] Capture simulateur iPhone de `BaseHomeScreen` (gratuit) jointe au rapport.
- [ ] Commit sur ta branche, message en français.

## Rapport final

Fichiers touchés, arborescence du nouveau widget, capture, sorties des gates.
