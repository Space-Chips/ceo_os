---
name: wakeapp-archive
description: >-
  Produit un carrousel WakeApp au format ARCHIVE / NOTE DACTYLOGRAPHIEE (F1, p7),
  copie fidele de @____unplug : une prescription nue en Courier sur gris clair,
  sans image, sans couleur, sans justification. Charge ce skill des qu'il s'agit
  d'ecrire, rendre, corriger ou critiquer un carrousel F1. Contient le releve au
  pixel de la source, la doctrine et le journal des erreurs.
---

# Format ARCHIVE — F1 / p7

Référence : **@____unplug** (TikTok) — post *« try this dopamine detox day »*,
17/04/2025 : 424K vues · 26,7K likes · 19,8K enregistrements · 6 slides.
Musique *Ødfream — Thelema (Slowed & Bass Boosted)*.

Relevé au pixel le 05/10/2026 sur la source, images natives **2160 × 2700**.

---

## Les cinq faits mesurés (et non supposés)

### 1. Le format est en 4:5 — **1080 × 1350**, pas 1080 × 1920

C'est un format Instagram porté tel quel sur TikTok, qui le laisse en letterbox.
Conséquence : le lecteur TikTok couvre le bas. **Rien d'utile sous y = 1050.**

### 2. Un seul fond sur toutes les slides — `#EDEDED`

Les 6 slides de la source sont sur le même gris clair. **Il n'y a pas
d'alternance clair/sombre.** Aucune image, aucune couleur d'accent, aucun filet,
aucune flèche, aucun numéro de page. Le vide est le seul effet visuel.

### 3. La fonte est **Courier New**, pas une mono d'interface

Mesure : 60,5 px d'avance par glyphe pour un corps de 100 → **0,605 em**, soit
l'avance exacte de Courier New (0,6). Vérifié une seconde fois sur le corps :
14,4 px pour un corps de 24. C'est le serif à empattements carrés qui donne le
grain « machine à écrire ». Une SF Mono ou une ui-monospace détruit le format.

### 4. Le rapport affiche / corps est de **4 pour 1**

| | Corps | Interligne |
|---|---|---|
| Couverture | **100 px** | 1.25 |
| Corps | **24 px** | 1.25 |
| Micro-colonnes & signature | **16 px italique** | — |

> **C'est le point qui fait vivre ou mourir le format.** L'affiche frappe, la
> suite chuchote. Les deux écrans ne sont le même objet que parce qu'ils
> partagent fond, encre, fonte et grille — et se distinguent *uniquement* par
> l'échelle. Rapprocher les deux corps (erreur du 05/10 : 46 px / 38 px) casse
> l'effet et donne deux écrans sans rapport.

### 5. La grille verticale est commune aux deux écrans

- Bloc de texte couverture : centré à **y = 595** (80 px au-dessus du centre)
- Bloc de texte corps : centré à **y = 675** (centre exact du cadre)
- **Ligne basse commune à y = 918** : micro-colonnes sur l'affiche, signature
  sur les corps. C'est elle qui raccorde visuellement les écrans.

---

## Le mécanisme — à comprendre avant de produire

**La prescription sans justification.** Aucun « pourquoi », aucune science,
aucune persuasion dans l'artefact. On enregistre une checklist parce qu'on
compte l'exécuter ; on n'enregistre pas une opinion. C'est la seule raison pour
laquelle ce format atteint 74 % d'enregistrements sur likes.

**La division du travail : les slides PRESCRIVENT, la légende ÉMEUT.** Toute
l'émotion part dans la légende du post. Mélanger les deux fait perdre les deux.

**Le vide est cognitif, pas esthétique.** ~15 mots par slide = effort de lecture
nul = swipe rapide = taux de complétion élevé = distribution. Remplir casse le
moteur.

---

## La grammaire du corps — relevée sur les 5 slides de corps

Deux ou trois blocs centrés, séparés par une ligne vide (**55 px**), tous au
même corps. Le nombre de lignes par bloc est **libre** :

```
slide 2 : 1 ligne / 2 lignes / 3 lignes
slide 3 : 2 lignes / 4 lignes
slide 5 : 2 lignes / 4 lignes / 2 lignes
slide 6 : 1 ligne / 4 lignes / 1 ligne
```

Ce n'est donc **pas** un gabarit figé en trois blocs. C'est : un **chapeau**,
une **liste de mots nus**, et parfois une **ligne de clôture**.

- Les items du bloc du milieu sont des **mots**, pas des phrases : un verbe, un
  objet. `stretch` · `drink water` · `get outside` · `write` · `clean` · `cook`
- Tout à l'impératif. Jamais « tu devrais », jamais « essaie de ».
- **Aucune ligne au-delà de ~38 caractères** (1080 − 2×60 de marge / 14,4 px).
- Sur la couverture : **13 caractères maximum par ligne** (60 px/glyphe).

---

## Les trois micro-colonnes

Sur la **couverture uniquement**. Courier italique 16 px, `space-between`,
padding 100 px, ligne de base y = 918. Elles donnent le programme en trois temps
**sans rien promettre**. À la limite du lisible : c'est de la texture, pas de
l'information. Les supprimer rend l'affiche nue et étrangère au reste.

---

## Écart assumé par rapport à la source

La source ne signe pas. Règle Timo : **signature sur l'informationnel**. Elle
est donc portée — mais dans la même italique 16 px que les micro-colonnes, à la
même ligne de base, sur les corps uniquement, jamais sur l'affiche. Elle
appartient au système typographique au lieu d'être collée dessus.

---

## Rendu

```bash
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
  --window-size=1080,1350 --default-background-color=00000000 \
  --screenshot=OUT.png IN.html
```

**Toujours regarder le PNG**, et toujours **affiche et corps côte à côte** : la
faute de ce format est un désaccord entre les deux écrans, invisible dans le
HTML et évidente sur une planche.

---

## Journal — ce qui a été appris

**05/10/2026 — première tentative, quatre erreurs structurelles**

Timo : « tu réalises bien que l'écran hook doit correspondre à la suite. Là ça
va pas du tout. […] l'écran hook ne ressemblait pas à ça. »

Diagnostic après retour sur la source :

1. *Mauvais ratio.* J'avais produit du 1080 × 1920. La source est en **4:5**.
2. *Mauvaise fonte.* `ui-monospace` au lieu de **Courier New**. Le format perd
   son grain de machine à écrire et devient une interface.
3. *Mauvais contraste d'échelle.* Affiche à 46 px, corps à 38 px — presque
   identiques. La source est à **100 / 24**. C'est précisément ce quasi-égalité
   qui faisait que les deux écrans ne se lisaient pas comme le même objet.
4. *Alternance clair/sombre inventée.* J'avais écrit que les fonds alternaient.
   Vérification faite sur les 6 slides : **un seul fond gris clair**.

Deux omissions en plus : les **trois micro-colonnes** de la couverture (je les
avais notées puis supprimées à la construction) et la **grille verticale
commune** qui raccorde les écrans.

> **Leçon de méthode.** Mes notes de teardown disaient « titre seul, minuscules,
> 5-6 mots » — vrai mais insuffisant. Aucune note ne remplace le retour sur la
> source avant de construire. Quand un format est à reprendre, **rouvrir le post
> et mesurer**, pas relire ses notes.

---

## Interdit : la figure de négation-correction

`It's not X. It's Y.` · `Not because X — because Y` · `X isn't the problem. Y is.`

**Corrigée deux fois par Timo** (05/10 sur des hooks, 06/10 sur une slide de
corps). C'est devenu la signature d'un texte généré : elle sonne habile sans
rien coûter, et le lecteur la reconnaît avant de lire le fond. Elle affaiblit
l'affirmation — la moitié de la phrase passe sur ce qui est faux.

> **Écrire l'affirmation seule.** Pour gratifier, **asserter l'appartenance**
> plutôt que nier l'alternative : « you are past the point where people stop »,
> « you're in the 1% who got past day nine ».

Avant rendu, chercher `not … because`, `isn't … it's`, `it's not … it's` dans
le texte. C'est un défaut, pas un style.
