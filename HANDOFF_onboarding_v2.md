# Handoff — Onboarding : démos, guide premier lancement, packs de rang

> Colle ce fichier (ou son chemin) en premier message de la nouvelle conversation.
> Tout ce qui suit est vérifié : `flutter analyze lib/ test/` → 10 issues, **toutes
> pré-existantes** ; `flutter test` → **124 passed**.

---

## 0. Contexte en une phrase

Trois chantiers liés dans **CEO OS / WakeApp** (Flutter, `~/ceo_os`, branche
`recovery-final`) : les **démos animées** des mini-apps montrées pendant la
configuration, le **guide de premier lancement** (checklist à la Stripe posée
sur le produit), et les **packs de rang** (ouverture type Opal / Brawl Stars).

Rien n'est commité. Dernier commit : `e0c737fc chore: snapshot travail en cours
avant fork Real Life`.

---

## 1. Comment travailler (imposé par Timo, non négociable)

- **Un palier à la fois**, montré avant d'être répliqué ailleurs.
- `flutter analyze` **et** `flutter test` verts à chaque palier. Les 10 issues
  restantes sont pré-existantes (`profile_screen.dart`, `insights_repository.dart`,
  `premium_paywall.dart`, `signup_screen.dart`, `stats_screen.dart`) — ne pas les
  compter comme des régressions, ne pas les corriger sans qu'on le demande.
- **Clean-build** : déconstruire/reconstruire proprement, pas de patch empilé.
  Skill `clean-build-flutter`.
- **Confirmer avant toute suppression** de fichier ou écrasement massif.
- Sur un fichier non couvert par les tests, **ne jamais laisser un état
  non-compilable entre deux éditions** (ça a déjà cassé un build Xcode).
- Communication directe, pas de complaisance, pas de « ça dépend ».

---

## 2. Où sont les choses

### Démos des mini-apps
- `lib/features/control_center_setup/widgets/module_demos.dart` (~4300 lignes)
  — les 4 démos (To-Do, Habitudes, Planning, Temps d'écran) + `DemoClock`,
  `DemoStage`, `DemoPlayback`, `DemoFrame`, `DemoSpotlight`, `DemoTapRing`,
  `demoPhaseWeights`.
- `lib/features/control_center_setup/widgets/dashboard_intro_screen.dart`
  — accueil + menu latéral (gère 1 à 4 apps choisies).
- `lib/features/control_center_setup/widgets/dashboard_widgets_screen.dart`
  — le dashboard, carte par carte.
- `lib/components/typing_narrator.dart` — `TypingNarrator`,
  `NarratorConversation`, `NarratorOrb`.

### Guide de premier lancement
- `lib/features/first_run/first_run_models.dart` — `FirstRunGroup` (6),
  `FirstRunStep` (13), `FirstRunProbe`, `FirstRunSnapshot`, `FirstRunItem`,
  `FirstRunGroupState`, `enabledModulesFromSlotIds()`.
- `lib/features/first_run/first_run_controller.dart` — les règles, sans widget
  ni provider.
- `lib/features/first_run/first_run_probe.dart` — lit les providers.
- `lib/features/first_run/first_run_page.dart` — hôte, monté dans `_AppShell`.
- `lib/features/first_run/widgets/first_run_overlay.dart` — le panneau.
- `lib/features/first_run/widgets/first_run_beacon.dart` — les balises qui
  clignotent + les notifiers partagés.

### Packs de rang
- `lib/features/first_run/rank_unlock_gate.dart` — **quand** un pack s'ouvre.
- `lib/features/first_run/widgets/rank_unlock_overlay.dart` — **à quoi** il
  ressemble, + `RankLook` (palette et intensité par rang).
- `lib/core/repositories/user_repository.dart` — `getUserRank()` et le fallback
  Bronze.

### Divers
- `lib/core/app_events.dart` — `appDataChanged` / `reportAppDataChange()`.
- `lib/demo_preview.dart` — **entrypoint jetable** pour tout voir sans passer
  par l'inscription : `flutter run -t lib/demo_preview.dart`. Onglets : To-Do,
  Habits, Planning, Écran, Guide, **Pack** (cycle les 7 rangs, un par ouverture).

### Tests
`test/module_demos_test.dart` (17) · `test/setup_dashboard_screens_test.dart` (8)
`test/first_run_controller_test.dart` (21) · `test/first_run_overlay_test.dart` (14)
`test/rank_unlock_overlay_test.dart` (5) · `test/control_center_slot_grid_test.dart` (3)

---

## 3. Les règles déjà tranchées — ne pas les redécouvrir

### Démos
- **Canvas 390 pt + `FittedBox`**. Jamais `Transform.scale` : ça contraint la
  boîte de layout et fausse toutes les métriques copiées de l'écran réel.
- Chaque démo est une **reproduction métrique pour métrique** de l'écran réel,
  pas une stylisation.
- **Le rythme est dérivé, pas choisi.** `demoPhaseWeights(lines:, gestureEnds:)`
  calcule chaque phase comme `max(temps de la phrase, temps du geste) + 320 ms`,
  plancher 1100 ms. `gestureEnds[i]` = le plus grand `to` des fenêtres
  `slice`/`beat` de la phase (**1.0 si un `clock.at(n)` nu y figure**).
  `TypingNarrator.speechDuration()` donne le coût d'une phrase.
  ⚠️ Raccourcir une démo ne doit **jamais** venir d'une accélération des gestes,
  uniquement de la suppression du silence. Un test le vérifie.
- Narrateur : **2 lignes courtes maximum** par démo. Les cercles
  (`DemoSpotlight`) font le travail d'explication.
- **Pas de curseur clignotant** : `TypingNarrator.showCaret` vaut `false` par
  défaut (et sans curseur, aucun timer ne tourne — c'est ce qui empêchait
  `pumpAndSettle` de converger).
- `pumpAndSettle` ne converge pas sur un écran portant un `NarratorOrb` :
  pomper des durées explicites.
- Police Ahem dans les tests widget : glyphes carrés, textes ~2× plus larges
  qu'en vrai. Attrape les pires débordements, produit des faux positifs.

### Guide
- **Le « fait » se lit dans les données, jamais dans le flux.** Une feuille
  fermée ne prouve rien.
- Les étapes « va voir » (`habitGrid`, `taskMatrix`, `screenTimeUsage`,
  `openFocus`, `openRank`, `dashboard`) se cochent en **arrivant**, mais
  seulement si tout ce qui précède dans leur groupe est fait — sinon « voir ta
  semaine » se cocherait sur une semaine vide.
- **Pas de « Passer ».** Supprimé du modèle, du contrôleur et de l'UI.
- Le panneau est **déplaçable** et **repliable sur une ligne**. Il mesure sa
  taille dans les callbacks de geste, **jamais pendant le build** (ça lève).
- Seul le groupe courant est ouvert, **3 étapes maximum** affichées, les groupes
  terminés fusionnés en une ligne.
- Le guide **ne navigue pas et n'ouvre aucune feuille**. Il pointe, l'utilisateur
  clique. C'est ce qui lui évite de dupliquer les gardes premium.
- **Aucune ligne qu'un utilisateur gratuit ne peut cocher.** C'est pour ça que
  « créer un type d'événement » a été retiré.
- ⚠️ **Piège récurrent, déjà rencontré 3 fois** : tout ce que la checklist lit
  et qui n'a **pas de provider** doit appeler `reportAppDataChange()` à
  l'écriture, sinon la ligne ne se coche jamais. Déjà câblé pour : apps
  bloquées, sites bloqués, objectifs, sessions Focus. Habitudes, tâches et
  événements passent par leurs providers.

### Packs de rang
- **Chaque rang a son pack.** `RankUnlockGate` lit le rang réel et ouvre un pack
  dès que le niveau dépasse le dernier fêté. L'animation ne peut pas mentir.
- **C'est l'utilisateur qui ouvre** : maintien du doigt ~1,15 s, retombée si on
  lâche. Rien n'éclate tout seul.
- `RankLook.of(rankName)` donne métal + `intensity` (0 → 1), qui pilote le
  nombre d'éclats, de braises, de lames et d'anneaux.
- `prefers-reduced-motion` respecté partout : l'interaction survit, le mouvement
  part.

---

## 4. État exact au moment du handoff

### Ce qui marche et est testé
- Les 4 démos + les 2 walkthroughs (accueil/menu, dashboard), rythme dérivé.
- La checklist groupée, déplaçable, repliable, sans skip, avec balises fines sur
  le contrôle exact du clic suivant (bouton `+` Habitudes selon l'onglet, indice
  de swipe, bouton d'ajout To-Do, `+` du Planning, « Block Apps And Sites »,
  carte Focus, tuile Rank, cercle profil, cartes du Home, carte Dashboard).
- Le message de clôture de la checklist (« ✓ N étapes terminées », dernière
  ligne du narrateur, bouton **Terminer**).
- Les packs de rang, un par rang, avec entrée, étincelles en orbite, onde de
  choc, lames de lumière, socle, vignettage, nom lettre par lettre.

### Ce qui n'est **pas** vérifié sur device
Rien de tout ça n'a d'test d'intégration. En particulier :
1. **Blocage de sites** — je viens de comprendre le bug mais **la correction
   n'est pas écrite** (voir §5, c'est le premier chantier).
2. Le pack de rang en conditions réelles (fin de session).
3. Le parcours complet de la checklist sur un vrai iPhone.

---

## 5. Chantier en cours, non terminé — À FAIRE EN PREMIER

**Le blocage de sites est cassé sur iOS.** Diagnostic complet, correction
**non écrite**.

Dans `lib/features/legacy/screen_time_screen.dart` :

1. `_addBlockedWebsite()` (~ligne 907) appelle `openFamilyActivityPicker()` sur
   iOS. **La section « sites » de ce picker est vide** (Apple n'y expose que des
   `WebDomainToken` déjà catégorisés). Donc `_firstNonEmpty(selection)` renvoie
   `null` → « Sélection annulée » → rien n'est ajouté. Impasse totale.
2. La carte de saisie `_websiteInputCard()` est explicitement masquée sur iOS
   (`if (_showAddWebsite && !Platform.isIOS)`, ~ligne 2383). Un utilisateur iOS
   ne peut donc **jamais** taper un domaine.
3. Et même quand le picker répondait, le binding était enregistré avec
   `nativePayload` **sans `nativeIdentifier`** — or c'est `nativeIdentifier` qui
   alimente `baseWebsiteDomains` → `syncClassicShieldConfig(websiteDomains:)`.
   Le chemin par domaine n'a donc jamais servi.

**Le natif sait déjà bloquer un domaine tapé.** `ios/Runner/AppDelegate.swift`,
`syncClassicShieldConfig` prend `websites: [String]` et fabrique des
`WebDomain(domain:)` sans aucun token. **Le picker est inutile pour les sites.**

**Ce que Timo veut** : choisir un site **en le cherchant**, rien d'autre.

Correction à écrire :
- Retirer l'appel au picker de `_addBlockedWebsite()` (garder la demande
  d'autorisation Family Controls, nécessaire pour appliquer le shield).
- Enregistrer le binding avec `nativeIdentifier: <domaine>`.
- Retirer le verrou `!Platform.isIOS` sur la carte de saisie et router le `+`
  vers elle sur toutes les plateformes.
- Câbler `_filteredWebsiteSuggestions(query)` (déjà écrit, ~ligne 554) et
  `_websiteSuggestionTile(domain)` (~ligne 595) sous le champ, en direct pendant
  la frappe (`ValueListenableBuilder` sur `_siteCtrl`). La liste
  `_websiteSuggestions` (~ligne 41) est un raccourci, **pas** une liste blanche :
  un domaine libre doit rester acceptable.

Protocole de test (device réel obligatoire — Family Controls n'existe pas au
simulateur) :
1. `+` à côté de « Blocked websites » → le champ s'ouvre **sur iOS**.
2. Taper `you` → suggestions, `youtube.com` en tête.
3. Toucher `youtube.com` → ajouté **sans aucun picker**.
4. La ligne « Bloquer un site » de la checklist se coche.
5. Session Focus → ouvrir `youtube.com` dans Safari → bloqué. *(Seul maillon non
   prouvable côté Dart : si 1–4 passent et 5 échoue, le problème est dans
   `AppDelegate.applyEffectiveShield`.)*
6. Taper un domaine hors suggestions (`lemonde.fr`) et valider au clavier.

---

## 6. Points ouverts à trancher

1. **Contradiction Focus / Blackout.** `FirstRunStep.openFocus` et
   `focusSession` existent, mais le mode Focus est supprimé dans la refonte
   Temps d'écran (`_HUB/BOOTSTRAP_screen_time_overhaul.md`). Ils sont volontairement
   adjacents dans l'enum avec un commentaire ⚠️ : quand Focus tombe, c'est un
   renommage en Blackout + une cible de balise à déplacer, pas une refonte.
2. **Le SQL n'a pas été touché.** Je viens de retirer la condition « 7 jours
   d'ancienneté » du fallback Bronze **côté client**
   (`user_repository.dart:_resolveBronzeFallback`). Si la fonction Postgres
   `refresh_user_gamification` réécrit `user_ranks` avec sa propre règle, les
   deux se contrediront. **À vérifier avant de considérer les rangs comme
   terminés.** Règle à encoder côté serveur : *une session Blackout terminée ⇒
   Bronze*.
3. **Le pack peut se superposer à l'écran de fin de session Focus** — il
   s'affiche sur le signal brut. Si ça gêne au test, attendre la sortie de
   `/focus` avant de le montrer.
4. **Hors ligne**, `getUserRank()` peut échouer : le pack n'est pas perdu (le
   drapeau ne s'écrit qu'à l'ouverture réelle) mais il arrive plus tard.
5. `clock.beat(5, …)` dans `dashboard_widgets_screen.dart` alors que la démo n'a
   que 4 phases → ce beat vaut toujours 0, ce qu'il devait animer ne s'anime
   jamais. Non corrigé faute de savoir ce qu'il visait.
6. `habit_stats_page.dart` est orphelin depuis la suppression de
   `habit_completion_page.dart`.

---

## 7. Vérifier avant de livrer

```bash
cd ~/ceo_os
flutter analyze lib/ test/     # attendu : 10 issues, toutes pré-existantes
flutter test                   # attendu : 124 passed
flutter run -t lib/demo_preview.dart   # pour juger à l'œil
```

Device : seul « Iphone Aymeric » répondait au dernier essai. « iPhone de Timo »
est vu mais injoignable — le déverrouiller, même réseau, ou câble.
