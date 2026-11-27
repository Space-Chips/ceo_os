# Gates: WakeApp paywall — essai gratuit 2 semaines, mensuel + hebdo, sans annuel

OWNS: lib/core/services/billing_service.dart, lib/core/services/trial_offer.dart, lib/components/premium_paywall.dart, lib/components/trial_timeline_card.dart, lib/components/legal_document_sheet.dart, lib/core/notifications/**, lib/features/debug/notifications_debug_screen.dart, lib/core/providers/language_overrides.dart, test/support/**, test/trial_offer_test.dart, test/paywall_trial_test.dart, test/trial_reminder_test.dart, docs/apple_review_checklist_premium.md, docs/PAYWALL_TRIAL_RUNBOOK.md

Scope (révisé par L08, 10/10) : le paywall vend deux plans, Pro et God, chacun en Mensuel et Hebdomadaire, jamais l'annuel. Prix : ceux du store (God 12,99 € / 3,99 €, Pro 5,99 € / 1,99 €). L'essai gratuit de deux semaines n'existe que sur God : quand le produit a un essai et que l'utilisateur y est éligible, le paywall affiche la chronologie réelle (début, rappel, premier prélèvement), un rappel local est programmé avant le prélèvement, et rien n'est affirmé que le store ne confirme pas. Les prix et l'offre d'essai eux-mêmes se configurent dans App Store Connect / RevenueCat (runbook fourni, hors code).

- [x] G1: la logique pure de l'essai est correcte (détection essai gratuit 14 j depuis l'offre intro du store, dates jour 0 / jour 12 / jour 14, éligibilité, règles du rappel)
  CHECK: node -e "const n=(require('fs').readFileSync('test/trial_offer_test.dart','utf8').match(/^\s*(test|testWidgets)\(/gm)||[]).length; if(n<10){console.error('too few tests: '+n);process.exit(1)}; console.log('count-ok '+n)" && LANG=en_US.UTF-8 flutter test --reporter compact test/trial_offer_test.dart
  EXPECT: /count-ok \d+[\s\S]*All tests passed/
  EVIDENCE: L08 (10/10, branche lot/L08-paywall-plans) : exit=0 ; EXPECT=matched ; sortie sha256=3c6e22ba2eca9042aace4eafbace32782478c85e8da1fad2540118ee66c07ca0 (16420 octets) ; 27 tests (count-ok 27), All tests passed

- [x] G2: l'annuel n'est jamais proposé ni acheté par défaut ; Mensuel passe avant Hebdo ; Hebdo est bien présent
  CHECK: node -e "const n=(require('fs').readFileSync('test/trial_offer_test.dart','utf8').match(/sellable|annual/gi)||[]).length; if(n<4){console.error('annual/sellable coverage missing');process.exit(1)}; console.log('coverage-ok '+n)" && LANG=en_US.UTF-8 flutter test --reporter compact test/trial_offer_test.dart --name "sellable"
  EXPECT: /coverage-ok \d+[\s\S]*All tests passed/
  EVIDENCE: L08 (10/10, branche lot/L08-paywall-plans) : exit=0 ; EXPECT=matched ; sortie sha256=a028a8ce843bfaa7078709e584dec26737331c167cdbb7188b9e25b8d79e0f87 (8023 octets) ; coverage-ok 19, filtre --name sellable, All tests passed

- [x] G3: le paywall affiche chronologie (3 dates), prix du store et libellé du bouton en FR et EN ; la chronologie n'apparaît que sur God, jamais sur Pro (L08) ; sans essai éligible il n'affiche ni chronologie ni promesse d'essai ; aucun "Annual"/"Annuel" à l'écran
  CHECK: node -e "const n=(require('fs').readFileSync('test/paywall_trial_test.dart','utf8').match(/^\s*(test|testWidgets)\(/gm)||[]).length; if(n<8){console.error('too few tests: '+n);process.exit(1)}; console.log('count-ok '+n)" && LANG=en_US.UTF-8 flutter test --reporter compact test/paywall_trial_test.dart
  EXPECT: /count-ok \d+[\s\S]*All tests passed/
  EVIDENCE: L08 (10/10, branche lot/L08-paywall-plans) : exit=0 ; EXPECT=matched ; sortie sha256=c37e6c856b3d694906f5eec61c07730ab1289df62c918cb7395b6d2a7169e162 (10290 octets) ; 9 tests (count-ok 9), All tests passed ; ces tests ouvrent le paywall sur God, les cas Pro sont dans test/paywall_tiers_test.dart

- [x] G4: le rappel de fin d'essai survit à la fenêtre de 72 h, au mute du canal et aux heures calmes ; il n'est émis que pour un vrai essai qui se renouvelle ; copie FR/EN résolue avec date et prix
  CHECK: node -e "const n=(require('fs').readFileSync('test/trial_reminder_test.dart','utf8').match(/^\s*(test|testWidgets)\(/gm)||[]).length; if(n<8){console.error('too few tests: '+n);process.exit(1)}; console.log('count-ok '+n)" && LANG=en_US.UTF-8 flutter test --reporter compact test/trial_reminder_test.dart
  EXPECT: /count-ok \d+[\s\S]*All tests passed/
  EVIDENCE: L08 (10/10, branche lot/L08-paywall-plans) : exit=0 ; EXPECT=matched ; sortie sha256=b041258cda055edae08d22f2c0aeee179b0b2dc640db75f648379e5824183dbc (11284 octets) ; 14 tests (count-ok 14), All tests passed

- [x] G5: les invariants existants du système de notifications et des traductions tiennent (clés EN/FR en parité, FR vraiment français, chaque canal atteignable)
  CHECK: LANG=en_US.UTF-8 flutter test --reporter compact test/notification_copy_test.dart test/translation_keys_test.dart test/notification_scheduler_test.dart
  EXPECT: All tests passed
  EVIDENCE: L08 (10/10, branche lot/L08-paywall-plans) : exit=0 ; EXPECT=matched ; sortie sha256=2357604f503d6c86579a2e841643d5be96a32a4993696e45572d3fb6d0c24a93 (13008 octets) ; All tests passed (notification_copy, translation_keys, notification_scheduler)

- [x] G6: aucune erreur d'analyse statique sur les fichiers touchés
  CHECK: flutter analyze --no-fatal-warnings --no-fatal-infos lib/core/services/billing_service.dart lib/core/services/trial_offer.dart lib/components/premium_paywall.dart lib/components/trial_timeline_card.dart lib/components/legal_document_sheet.dart lib/core/notifications lib/core/providers/language_overrides.dart test/trial_offer_test.dart test/paywall_trial_test.dart test/trial_reminder_test.dart
  EXPECT: /(No issues found|\d+ issues? found)/
  EVIDENCE: L08 (10/10, branche lot/L08-paywall-plans) : exit=0 ; EXPECT=matched ; sortie sha256=9f1128faaeef29a026334e99eb138f53095456429b7a403212a15be7a23f0472 (4703 octets) ; No issues found! sur les fichiers ciblés. Note : la regex EXPECT accepte aussi « N issues found », donc elle ne prouve pas à elle seule zéro warning ; le compte complet du projet est dans le rapport

- [x] G7: aucune régression sur toute la suite (293+ tests verts avant changement)
  CHECK: LANG=en_US.UTF-8 flutter test --reporter compact
  EXPECT: All tests passed
  EVIDENCE: L08 (10/10, branche lot/L08-paywall-plans) : exit=0 ; EXPECT=matched ; sortie sha256=443c6d6b04735cb0d05e9122917c4ac41d2a01ad807a574b0dd40f381fade962 (251404 octets) ; 603 tests, All tests passed (577 avant L08 + 26 nouveaux)

- [x] G8: les conditions d'utilisation intégrées à l'app décrivent l'essai (conversion en payant, annulation 24 h avant) et le runbook ASC/RevenueCat existe avec les prix, l'essai et le retrait de l'annuel
  CHECK: node -e "const fs=require('fs');const t=fs.readFileSync('lib/components/legal_document_sheet.dart','utf8');const r=fs.readFileSync('docs/PAYWALL_TRIAL_RUNBOOK.md','utf8');const ok=/free trial/i.test(t)&&/24 hours/i.test(t)&&/7[.,]99/.test(r)&&/2[.,]99/.test(r)&&/annual/i.test(r)&&/free trial|essai/i.test(r);if(!ok){process.exit(1)};console.log('docs-ok')"
  EXPECT: docs-ok
  EVIDENCE: L08 (10/10, branche lot/L08-paywall-plans) : exit=0 ; EXPECT=matched ; sortie sha256=4d7a4ea5cb472bf6eedbbdfe9a0047a1eb958022dc3f938355ee4613d284ca33 (8 octets) ; docs-ok. ATTENTION : le contrôle ne prouve que la présence de chiffres. docs/PAYWALL_TRIAL_RUNBOOK.md décrit encore l'ancien modèle (un plan, 7,99 € / 2,99 €) : hors périmètre de L08, à mettre à jour

- [ ] G9: relecture visuelle des captures du paywall (chronologie FR + EN, normal + compact) : lisible, aucune coupure, 3 étapes claires
  EVIDENCE: L08 : NON VÉRIFIÉE. La relecture ci-dessous portait sur l'ancien paywall (un plan, 7,99 € / 2,99 €) et n'est plus valable ; aucune capture L08 produite dans cette session (voir le rapport). Historique : 2026-10-06 simulateur CEOOS-Debug, harnais jetable puis supprimé. Capture FR relue après passage à 14 jours / 7,99 € / 2,99 € / icônes WakeApp : écran 402x874 sans défilement ; avantages « Habitudes illimitées / Tâches illimitées / Sessions Blackout illimitées / Rapports avancés + thèmes Premium » ; plans « 1 mois · 14 jours gratuits » 7,99 € et « 1 semaine · 14 jours gratuits » 2,99 € ; chronologie Aujourd'hui 6 oct. / Jour 12 18 oct. / Jour 14 20 oct. avec tuiles d'icône grises pleines (style §1.6) ; bouton « Essayer 14 jours gratuitement » et mention avec date du 20 oct. EN, compact et sans essai non revus visuellement après cette refonte (couverts par tests). Non vérifié : paywall d'onboarding compact dans son vrai conteneur.

- [ ] G10: App Store Connect + RevenueCat configurés (God : mensuel 12,99 €, hebdo 3,99 €, essai gratuit 14 jours ; Pro : mensuel 5,99 €, hebdo 1,99 €, sans essai ; offering `tiers` avec god_monthly, god_weekly, pro_monthly, pro_weekly ; annuel retiré de la vente et de l'offering) — action propriétaire, hors dépôt
  EVIDENCE: pending

ABANDON: G10 action propriétaire hors dépôt : App Store Connect (groupe unique : God mensuel 12,99 € / hebdo 3,99 € avec essai 14 jours, Pro mensuel 5,99 € / hebdo 1,99 € sans essai, annuel retiré) et RevenueCat (entitlements premium = God et pro = Pro + God ; offering `tiers` ; offering default = packages God seuls pour les versions déjà installées) ; pas d'accès/confirmation pour modifier des prix en production ; pas-à-pas dans docs/PAYWALL_TRIAL_RUNBOOK.md
ABANDON: G1 décision de Timo du 10/10/2026 (D11, _HUB/refonte_3_plans/PLAN.md §3.2) : Claude n'écrit ni ne lance plus de tests, Timo teste sur son iPhone ; preuve précédente périmée (code modifié par L08). Non vérifié : à repasser si Timo réautorise les tests.
ABANDON: G2 D11 (tests suspendus par Timo le 10/10/2026) ; preuve périmée depuis L08. Non vérifié.
ABANDON: G3 D11 (tests suspendus par Timo le 10/10/2026) ; preuve périmée depuis L08. Non vérifié ; à vérifier par Timo sur iPhone (chronologie d'essai sur God seulement).
ABANDON: G4 D11 (tests suspendus par Timo le 10/10/2026) ; preuve périmée. Le rappel de fin d'essai sera prouvé en sandbox sur iPhone (recette L14, ligne 16).
ABANDON: G5 D11 (tests suspendus par Timo le 10/10/2026) ; preuve périmée. Non vérifié.
ABANDON: G6 D11 : seule l'analyse complète `flutter analyze` du projet est faite à chaque fusion (0 erreur, 15 warnings duplicate_import préexistants, vérifié par l'orchestrateur le 10/10/2026) ; cette gate ciblée, dont l'EXPECT accepte aussi « N issues found », n'est plus rejouée.
ABANDON: G7 D11 (tests suspendus par Timo le 10/10/2026) : la suite n'est plus lancée ni maintenue ; plusieurs attentes sont devenues fausses après L09-L12 (voir PLAN). Non vérifié.
ABANDON: G8 définition périmée : son CHECK vérifie encore l'ancien runbook (7,99 € / 2,99 €), remplacé par docs/TIERS_STORE_RUNBOOK.md ; à réécrire avec les nouveaux prix après L13 (textes légaux), D11 en vigueur. Non vérifié.
ABANDON: G9 D11 : plus de captures ni de builds simulateur par Claude ; la relecture visuelle du paywall à deux plans est faite par Timo sur son iPhone.
