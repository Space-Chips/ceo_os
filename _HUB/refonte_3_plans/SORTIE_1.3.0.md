# WakeApp 1.3.0 — ce qui reste jusqu'à la sortie

Le code de la refonte est entièrement fusionné sur `refonte/3-plans`
(`~/ceo_os-refonte`). Côté serveur, tout est en prod : plans, webhook v19, rang
Blackout. Il reste des actions qui ne se font que dans les consoles, sur ton
iPhone ou sur le site. Ordre conseillé :

## 1. Boutiques (App Store Connect + RevenueCat) — sans ça, Pro n'a pas de prix

Suis `docs/TIERS_STORE_RUNBOOK.md`, sections 1 à 7 :
- groupe unique, God niveau 1 / Pro niveau 2 ;
- God : 12,99 €/mois et 3,99 €/semaine, essai 14 jours ;
- Pro : 5,99 €/mois et 1,99 €/semaine (`com.wakeapp.tier.pro.monthly` / `.weekly`), sans essai ;
- annuel retiré de la vente, pas supprimé ;
- RevenueCat : entitlement `pro` (4 produits), `premium` = God ; offering `tiers` avec
  `god_monthly`, `god_weekly`, `pro_monthly`, `pro_weekly` ; `default` garde God seul.

La capture de revue des abonnements se prend sur le paywall une fois les produits
chargés (étape 3.6 du runbook).

## 2. Build

Depuis `~/ceo_os-refonte`, jamais depuis `~/ceo_os` :

```bash
cd ~/ceo_os-refonte && flutter clean && flutter pub get
```

```bash
cd ~/ceo_os-refonte/ios && LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install
```

Puis Xcode (`ios/Runner.xcworkspace`) → Product → Archive. Version actuelle :
`1.3.0+25` dans `pubspec.yaml` ; si un build 1.3.0 (25) a déjà été envoyé, passe à
`+26`. Ne repasse jamais l'app en iPhone seul (device family `"1,2"`).

## 3. Recette sur iPhone (TestFlight, sandbox)

Grille complète : `lots/L14_recette.md`. Les points qui comptent le plus :
- nouveau compte : onboarding court, pas de demande d'autorisation avant le premier
  « Bloquer » ;
- Gratuit : 1 Blackout par jour, 30 min max, cadenas au-delà ;
- Blackout de 15 min, app fermée : le blocage tombe tout seul à l'heure ;
- achat Pro puis passage God : prix corrects, choix des modules, Temps d'écran fixe ;
- expiration de God : retour à l'accueil de base, rien de perdu ;
- achat God avec essai : un rappel est programmé avant la fin de l'essai ;
- tout en français, sans texte anglais.

Tes 4 comptes fondateurs sont God par override : pour tester Gratuit et Pro, crée
un compte neuf.

## 4. Fiche et textes

- App Store Connect : description, sous-titre, texte promotionnel, « Nouveautés »,
  noms des abonnements → `_HUB/store/listing_copy.md` ; notes de revue → partie 1
  de `docs/store_review_notes_and_disclosures.md` (remplacer `REPLACE_ME`).
- **Compte de démo pour Apple** : crée-le, donne-moi son e-mail, je le passe en
  God côté serveur (`tier_override`) pour que le relecteur voie tout.
- Site : CGU et confidentialité → `docs/legal_pages_patches.md`.
- Ne colle aucun des anciens fichiers de `_HUB/store/` (ils parlent encore de
  Focus, de Premium ou de l'annuel).

## 5. Décisions prises (16/10)

Tutoiement dans les textes légaux de l'app ; pas de « control center » dans la fiche
(sous-titre « Block apps. Build focus. » / « Moins d'écran, plus de focus ») ;
copyright « 2026 The CEO Company ».

## 6. Après la sortie

- L15 : nettoyage de la base (triggers de quota morts, anciennes clés de config,
  droits de `refresh_user_gamification`), une fois la version stable.
- Android, avant toute publication : réparer le build (`flutter_timezone`),
  déplacer ses permissions au premier blocage, alarme de fin de Blackout.
- Tests automatiques : non maintenus depuis le 10/10 (décision D11) ; plusieurs
  attentes sont devenues fausses.
