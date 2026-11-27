# L13 — Textes, légal, fiche store, notes App Review

Modèle : **Haiku** · Vague 3 · Dépend de : L08.

## Avant tout

Lis `_HUB/refonte_3_plans/PLAN.md` (§1, §3.2 D1, §4.4) et
`docs/TIERS_STORE_RUNBOOK.md` (L03). Lis les textes actuels avant de les réécrire.

## Objectif

Que tout ce que lit un utilisateur ou un relecteur Apple décrive les 3 plans
exactement comme l'app les applique.

## À produire

1. **CGU intégrées** (`lib/components/legal_document_sheet.dart`) : les deux plans
   payants, mensuel et hebdomadaire, essai de 14 jours sur God uniquement (passage
   en payant à la fin, annulation au moins 24 h avant), changement de plan dans le
   même abonnement. Garde tout ce qui y est déjà juste.
2. **Fiche App Store FR et EN** (`_HUB/store/`) : description qui présente l'app
   comme Temps d'écran + Blackout, puis Pro, puis God ; liens CGU
   (`https://the-wakeapp.com/terms/`) et confidentialité (`/privacy/`) ; texte
   « Nouveautés » de la version.
3. **Notes pour la revue Apple** (`docs/store_review_notes_and_disclosures.md`) :
   ce que fait chaque plan, où se trouve le paywall, comment tester Pro et God en
   sandbox, rappel que les données Temps d'écran restent sur l'appareil.
4. **Pages du site** (`docs/legal_pages_patches.md`) : le texte à reporter dans les
   pages CGU et confidentialité du site (repo séparé, tu ne le modifies pas).

5. **Textes en dur hors traduction (constats L05)** :
   `lib/components/offline_banner.dart` affiche « Hors-ligne » en français à tout le
   monde ; `lib/components/soon_tag.dart` affiche « SOON » en anglais à tout le monde.
   Ajoute un paramètre de libellé à `SoonTag` (traduit par l'appelant), puis
   remplace la copie que L05 a dessinée dans `screen_time_hub.dart` par `SoonTag`.
   Fais une passe `grep` sur `lib/features` et `lib/components` à la recherche de
   textes visibles en dur restants, et liste ce que tu trouves hors de ton périmètre.

## Règles

- Chiffres exactement ceux du PLAN : Pro 5,99 €/mois et 1,99 €/semaine, God
  12,99 €/mois et 3,99 €/semaine. Aucune promesse que l'app ne tient pas.
- Respecte les tournures interdites de la mémoire de Timo : pas de
  « ce n'est pas X, c'est Y ».

## Possède

`lib/components/legal_document_sheet.dart`, `_HUB/store/**`,
`docs/store_review_notes_and_disclosures.md`, `docs/legal_pages_patches.md`,
`lib/components/offline_banner.dart`, `lib/components/soon_tag.dart`, l'usage du badge
dans `lib/features/screen_time_manager/screen_time_hub.dart`,
bloc de traduction `L13`.

## Gates de fin

- [ ] `grep -c "5,99\|12,99\|1,99\|3,99" lib/components/legal_document_sheet.dart docs/store_review_notes_and_disclosures.md` : chaque fichier ≥ 1.
- [ ] `LANG=en_US.UTF-8 flutter test test/translation_keys_test.dart test/paywall_trial_test.dart` vert.
- [ ] `flutter analyze lib/components/legal_document_sheet.dart` : 0 erreur.
- [ ] Commit sur ta branche, message en français.

## Rapport final

Fichiers touchés, texte à reporter à la main (site, App Store Connect).
