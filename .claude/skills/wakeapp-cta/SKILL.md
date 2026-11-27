---
name: wakeapp-cta
description: >-
  Ecrit la page d'appel vers WakeApp a la fin d'un carrousel. La CTA n'est pas
  une slide qu'on ajoute : c'est une place qu'on occupe, differente selon le
  format, et elle n'existe pas sur tous. Contient les 7 invariants, le placement
  par format, la banque d'angles qui tourne, et la regle de non-repetition.
  Charge ce skill des qu'il s'agit d'ecrire, corriger ou critiquer une fin de
  carrousel, ou de decider si un format en porte une.
---

# La page d'appel vers WakeApp

---

## Ce que les sources font vraiment — à lire avant d'écrire

| source | appel | résultat |
|---|---|---|
| `@____unplug` | **aucun** | 19,8K enregistrements |
| `@the.atomic.reset` | **une colonne d'emoji 👉 vers les boutons de l'UI**, rien d'écrit | 251K enregistrements, 10,8M vues |
| `@astroscope` | `Check out your compatibility (link in bio)` **encastré comme 4e catégorie**, + `BY ASTROSCOPE APP` sur chaque slide | 2 337 enregistrements, app en bio, 2M abonnés |
| `@raptv` | **aucun** | — |

**Aucune des quatre sources n'a de slide promotionnelle.** La seule qui pousse
une app le fait en deux couches : **la signature discrète sur chaque slide**, et
**une ligne encastrée là où le lecteur attendait déjà une réponse**.

> **La CTA n'est pas une slide qu'on ajoute, c'est une place qu'on occupe.**
> Une slide produit collée à la fin ramène le carrousel au rang de publicité —
> et c'est précisément ce que le skill `wakeapp-news` interdit depuis le début.

---

## Les 7 invariants — toujours vrais, quel que soit le format

1. **Une seule promesse.** Jamais une liste de fonctions. Ce qui change pour
   lui, pas ce que l'app fait.
2. **Elle ferme la boucle que le carrousel a ouverte.** Elle ne change pas de
   sujet. Un carrousel sur le sommeil ne finit pas sur « reprends ton temps ».
3. **La typo et la palette du format**, jamais un look « marque » à part.
   Une slide qui ne ressemble pas aux autres *est* une publicité.
4. **Une seule action, un seul endroit : `link in bio`.** Jamais d'URL écrite,
   jamais de QR, jamais empilée avec « follow » et « comment ».
5. **Montrer l'app, avec de vraies captures.** ← corrigé le 06/10, voir journal.
   Pas de maquette 3D, pas d'illustration : la capture presque brute, c'est
   elle qui fait preuve.
6. **Le nom une seule fois.** `WakeApp` apparaît une fois, pas trois.
7. **Jamais sur le format news.** C'est mesuré et inscrit dans `wakeapp-news` :
   l'absence de CTA est ce qui rend le format crédible.

---

## Le placement — il change selon le format, et ce n'est pas optionnel

### Le modèle app-first — `@scratch.ai`

Une correction importante : les comptes de contenu purs (`@astroscope`,
`@the.atomic.reset`) ne montrent jamais leur produit. **Un compte dont le
produit EST une app, si.**

`@scratch.ai` (caddie de golf IA) termine ses carrousels sur deux slides :
une qui **montre l'app en situation** (captures réelles de l'interface), une
qui **ferme sur une promesse de résultat + icône + badge App Store**.

> « Pro golfers have caddies. With Scratch AI, so do you. »
> Elle dit **ce que tu deviens**, jamais ce que l'app fait.

C'est le modèle retenu pour WakeApp : on vend une app, pas une audience.
Gabarits : `p11_cta_modules.html` (la preuve) + `p11_cta_close.html` (la
fermeture).

**Ce que chaque slide porte :**

| | contenu | pourquoi |
|---|---|---|
| `p11_cta_modules` | deux captures côte à côte + `One app. Only what you use.` + `To-do. Habits. Screen Time. Notes. All in one place. You switch on what you use and hide the rest.` | la **modularité** est l'argument n°1 : on ne subit pas une usine à gaz |
| `p11_cta_close` | Blackout + Ranks, promesse de résultat, nom, icône, badge | la **preuve que ça tient** : un verrou sans sortie, et un score qui monte |

Les captures sont posées **presque brutes**, légèrement inclinées, cadre fin.
Une maquette 3D léchée se lit comme une publicité ; une capture se lit comme
une preuve.

---

---

## La règle qui prime sur tout : la CTA tient le registre du format

**Une CTA ne se dessine pas une fois pour toutes.** Elle hérite des marques
esthétiques du format qu'elle termine — fond, police, grille, niveau de
contraste. Une page sombre à halo orange collée après un carrousel Courier gris
clair se voit arriver avant d'être lue : le lecteur reconnaît la publicité au
changement de registre, pas au contenu.

> **C'est la rupture de registre qui trahit une CTA, pas le fait de vendre.**

| format | gabarit | ce qu'il faut tenir |
|---|---|---|
| `equation` | `p11_cta_equation.html` | fond saturé du compte, Inter 800 capitales, grille p10 **au pixel** (y 334 / 380-1030 / 1147). L'app prend **exactement la place de l'objet**. Le lecteur a vu cette composition quatre fois avant d'arriver là. |
| `archive` | `p11_cta_archive.html` | `#EDEDED`, Courier 24 px, grammaire en trois blocs. Une capture, petite, **intacte**, **angles arrondis 30 px, aucun filet, fondu du bord bas**. **Aucun badge App Store** : son noir plein ferait un trou dans la page. |
| `mosaic` | `p11_cta_modules` + `p11_cta_close` | registre sombre, captures presque brutes, halo orange, badge plein |
| `news` | — | aucune |

### Adoucir une capture : le bord, jamais la densité

Les captures de WakeApp sont quasi noires. Posées sur un fond clair, elles
accrochent. Mon réflexe a été de **baisser le contraste** —
`grayscale(1) contrast(.62) brightness(1.62)`. Résultat : une image **délavée et
sale**, qui avait l'air d'une mauvaise photocopie.

Timo : « la capture faut pas opaciser, juste la bordure rendre smooth. »

> **C'était la mauvaise variable.** Ce qui intègre une capture dans un registre
> doux, c'est **la douceur de l'arête**, pas la perte de densité. On garde
> l'image exactement telle qu'elle est — une capture délavée ment sur le produit
> — et on retire l'angle : **coins arrondis 30 px, aucun filet, ombre très
> basse, et fondu du bord bas** pour qu'elle se dissolve au lieu d'être coupée
> net.

Règle générale : quand une image jure dans une page, regarder d'abord **son
bord**, pas ses couleurs.

---

### `equation` → la dernière slide **résout l'équation**

Le carrousel a ouvert `YOUR SCREEN TIME =`. La dernière slide la referme, dans
**le même gabarit p10** : même police, même palette, même objet détouré. Seul le
contenu change.

```
    YOUR SCREEN TIME =      →      THE FIX =
    [sablier]                      [clé]
    YOUR·LIFESPAN                  LINK·IN·BIO
```

Pas de nouveau gabarit : c'est une p10 de plus. C'est ce qui la rend invisible
comme publicité.

### `archive` → **une ligne de plus dans la grammaire**

Courier, même corps (24 px), même gris, en dernier bloc. **Aucune emphase** —
ni gras, ni couleur, ni cadre. Le format ne supporte pas d'accent : le moindre
relief se lit comme une annonce.

```
        the app that does this

              wakeapp
            link in bio
```

### `mosaic` → **pas de slide d'appel. Jamais.**

Le CTA du format est déjà là : **la colonne d'emoji 👉 vers les boutons de
l'UI**, sur la dernière photo pleine page. C'est elle qui a produit 251K
enregistrements sans écrire un mot. Ajouter une slide produit casse exactement
ce qui marche. **Le lien vit dans la bio, point.**

### `news` → **rien**

---

## Ce qui tourne — pour que ce ne soit jamais la même

**Règle de non-répétition : jamais deux fois de suite le même angle sur un même
compte.** C'est inscrit dans `performance.csv` (colonne `cta`), donc vérifiable
et attribuable.

### Les angles (le fond de la promesse)

| code | promesse | pour |
|---|---|---|
| `time` | le temps que ça te rend | dopamine, consistency |
| `attention` | la capacité de te concentrer qui revient | focus |
| `sleep` | la nuit que tu récupères | dopamine |
| `number` | ton chiffre réel, mesuré | tous |
| `friction` | ça devient difficile d'ouvrir l'app | dopamine, grit |
| `streak` | le jour où tu n'as pas lâché | consistency, grit |

### Les formes de phrase

`question` (« combien tu en récupères ? ») · `impératif` (« mets une limite
avant ce soir ») · `constat` (« ça se règle en quatre minutes »)

> **6 angles × 3 formes = 18 combinaisons.** Avec la règle de non-répétition,
> aucun compte ne revoit la même avant longtemps — et on mesure laquelle
> convertit au lieu de la deviner.

---

## Ce qu'on n'écrit jamais

- « Télécharge maintenant », « Clique ici », « Lien dans la bio ⬇️⬇️⬇️ »
- Une promesse chiffrée qu'on ne peut pas tenir (« -3 h par jour garanti »)
- Le mot « gratuit » — il déplace l'attention vers le prix
- Deux actions dans la même slide
- Un ton différent du reste du carrousel : si les slides tutoient sèchement, la
  CTA tutoie sèchement

---

## La mesure

`cta` est une **colonne de `performance.csv`**, au format `angle/forme`
(ex. `sleep/question`). Donc `analyze.py` l'attribue comme les autres variables,
et on saura laquelle convertit — sur `link_clicks`, pas sur les vues.

**Ne pas faire varier la CTA en même temps que le hook.** Deux variables qui
bougent ensemble = aucune attribution. La CTA se teste sur une vague où le reste
est tenu au meilleur connu.

---

## Journal

**06/10/2026 — à l'ouverture du chantier**

Le réflexe était de dessiner « une belle slide CTA ». Le relevé dit l'inverse :
**aucune des quatre sources n'a de slide promotionnelle**, et celle qui pousse
une app l'encastre dans une place que le lecteur regardait déjà. La bonne
question n'était pas « à quoi ressemble notre CTA » mais **« quelle place
existe-t-il déjà dans chaque format »**.

Conséquence : pas de gabarit `p11`. La CTA réutilise le gabarit du format
qu'elle termine. Un gabarit dédié aurait produit exactement l'objet à éviter.

**06/10/2026 — erreur n°2 : « ne jamais montrer l'app »**

J'avais tiré cette règle de `@astroscope` et `@the.atomic.reset`, qui ne
montrent effectivement jamais leur produit. Timo a sorti `@scratch.ai` : même
genre de compte, produit = une app, et sa page de redirection **montre tout** —
la fiche App Store, l'interface, l'icône, le badge.

**Ce que j'avais raté** : ces deux familles de comptes ne vendent pas la même
chose. Un compte de contenu vend une audience et cache son produit ; un compte
app-first vend l'app et doit la montrer. Généraliser depuis les deux sources
que j'avais relevées était une extrapolation, pas une mesure.

> Règle de méthode : avant d'écrire « jamais », vérifier que le panel de
> sources couvre bien le cas qu'on traite. Deux comptes qui se ressemblent ne
> font pas une loi.
