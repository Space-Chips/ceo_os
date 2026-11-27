# L09 — Thèmes avancés (Pro)

Modèle : **Haiku** · Vague 2 · Dépend de : L02.

## Avant tout

1. `flutter pub get`, état de départ `flutter analyze` + `LANG=en_US.UTF-8 flutter test`.
2. Lis `_HUB/refonte_3_plans/PLAN.md` (§1, §2.9, §3.1 T8, §4.2, §6).
3. Charge le skill `clean-build-flutter`.

## Objectif

Les thèmes listés dans `app_configs.pro_themes` sont réservés à Pro et God. Les
autres sont gratuits. Un utilisateur qui perd l'accès revient au thème par défaut.

## État actuel (vérifié le 09/10/2026)

- 5 presets dans `lib/core/theme/theme_catalog.dart:138-260` : `carbon_system`
  (défaut), `ember_protocol`, `cloud_studio`, `royal_violet`, `modern_desert`.
  Aujourd'hui `royal_violet` et `modern_desert` sont payants.
- Verrou : `canUseTheme` (devenu `PaidFeature.advancedThemes` + liste
  `AccessConfig.proThemes` après L02 — vérifie où L02 l'a mis).
- Choix du thème : profil (`lib/features/profile/profile_screen.dart:134-209`),
  onboarding (`lib/features/control_center_setup/widgets/theme_picker_screen.dart:37-49`,
  un tap sur un thème verrouillé est ignoré en silence).
- Persistance : `app_settings.theme_preset` + cache local `theme_preset_cache_v1`
  (`lib/core/providers/theme_provider.dart`).

## À faire

1. Une seule fonction pure qui dit si un thème est accessible :
   `bool isThemeAvailable(String presetId, AccessTier tier, AccessConfig config)`.
   Utilisée par le profil, l'onboarding et le provider.
2. **Profil** : badge « Pro » + cadenas sur les thèmes avancés ; tap ⇒
   `showPaywall(context, feature: PaidFeature.advancedThemes)`.
3. **Onboarding** : badge « Pro » visible au lieu du tap ignoré en silence ; le tap
   reste sans effet (le paywall vient plus tard dans le parcours).
4. **Rétrogradation** : au démarrage et quand le plan change, si le thème actif
   n'est plus accessible ⇒ retour à `carbon_system` (local + `app_settings`).
5. **Contrainte en base** : donne à Timo cette requête et attends sa réponse :
   ```sql
   select pg_get_constraintdef(oid) from pg_constraint
   where conname = 'app_settings_theme_preset_check';
   ```
   Si elle n'autorise pas les 5 ids actuels, écris
   `supabase/migrations/20261011_theme_preset_check.sql` qui la remplace, montre-le
   à Timo, **n'applique rien sans son oui**.

## Possède

`lib/core/theme/theme_access.dart` (nouveau), `lib/core/providers/theme_provider.dart`,
la section thème de `lib/features/profile/profile_screen.dart`,
`lib/features/control_center_setup/widgets/theme_picker_screen.dart`,
`supabase/migrations/20261011_theme_preset_check.sql` (si nécessaire),
`test/theme_access_test.dart` (nouveau), bloc de traduction `L09`.

## Gates de fin

- [ ] `test/theme_access_test.dart` : free + thème avancé ⇒ indisponible ; pro et god ⇒ disponible ; thème gratuit ⇒ disponible pour tous ; rétrogradation ⇒ `carbon_system`.
- [ ] Réponse de Timo sur la contrainte consignée dans le rapport.
- [ ] `flutter analyze` : 0 erreur, aucun nouveau warning sur les fichiers touchés.
- [ ] `LANG=en_US.UTF-8 flutter test` : tout vert.
- [ ] Commit sur ta branche, message en français.

## Rapport final

Fichiers touchés, état de la contrainte en base, sorties des gates.
