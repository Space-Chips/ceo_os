---
name: wakeapp-mosaic
description: >-
  Produit un carrousel WakeApp au format MOSAIQUE (F2, p8), copie fidele de
  @the.atomic.reset : trois mosaiques 2x2 bord a bord traversees par une phrase
  coupee posee sur la couture, puis deux photos pleines pages (une en couleur,
  regard camera ; une en N&B avec un CTA en colonne d'emoji pointant vers l'UI).
  Charge ce skill des qu'il s'agit d'ecrire, rendre, corriger ou critiquer un
  carrousel F2, ou de choisir les images d'une mosaique. Contient le releve au
  pixel, la doctrine et le journal des erreurs.
---

# Format MOSAÏQUE — F2 / p8

Référence : **@the.atomic.reset** (« Reset Club », 206K abonnés) — post épinglé
du 11/05 : **10,8M vues · 1,3M likes · 64,5K commentaires · 251,2K
enregistrements · 38,8K partages · 5 slides.** Ce seul post pèse plus de la
moitié des 2,3M likes du compte.

Démontage complet, case par case : `_HUB/marketing/F2_teardown_atomic_reset.md`

---

## Le cadre

**3:4 → 1080 × 1440.** Natifs relevés : 1170×1560, 1080×1440, 1170×1676.
1170 = largeur d'écran iPhone Pro. **Ces planches sont montées au téléphone.**
L'irrégularité fait partie du grain ; un jeu parfaitement calibré sonne faux.

---

## La structure — 3 mosaïques + 2 pleines pages

| Slide | Gabarit | Dominante | Rôle |
|---|---|---|---|
| 1 | `p8_mosaic_grid` | illustration, **rouge** | le problème |
| 2 | `p8_mosaic_grid` | photo réelle, N&B | la preuve |
| 3 | `p8_mosaic_grid` | médias mixtes | la méthode |
| 4 | `p8_single_colour` | **couleur**, regard caméra | la réassurance |
| 5 | `p8_single_final` | N&B, un visage | l'autorité + CTA |

**La progression va de l'abstrait au personnel.** Le problème en dessin
(impersonnel, satirique) · la preuve en photo (lui) · la méthode en captures
d'écran (concret, exécutable) · la réassurance en couleur, regard caméra
(quelqu'un te parle) · l'autorité en N&B et la flèche vers l'UI.

> **Ne jamais faire 5 mosaïques.** Le carrousel repose sur ce décrochage : on
> sort de la grille au moment où le ton devient humain.

---

## La grille

**La grille n'est pas toujours 2×2.** Relevée en **2×2** (quadrants 540×720) sur
la plupart des posts, mais en **3×3** (360×480, 9 cases) sur le post à 909,2K
vues. Bord à bord dans les deux cas. Aucune gouttière, aucun filet, aucune
marge. Ce qu'on prend pour un trait de séparation n'est que le contraste entre
une case sombre et une case claire.

**Un quadrant peut contenir deux images empilées** (slide 3, bas-droite).
La grille est une ossature, pas une contrainte.

---

## Le texte

| | |
|---|---|
| Fonte | **Avenir Next Bold** (police système iOS). Mesuré : avance moyenne **0,507 em** dans la source contre **0,508 em** en Avenir Next Bold à chasse naturelle — 0,2 % d'écart. |
| Tracking | **0**. Surtout pas de valeur négative : la mesure dit chasse naturelle. |
| Casse | **phrase normale**, jamais de capitales |
| Corps | **71 · 75 · 79 · 79 px** mesurés — tapé à la main. Viser **76 px** et **ne pas chercher la régularité au pixel** : elle n'existe pas dans la source. |
| Couleur | blanc pur, **ombre portée douce** — sans elle le texte meurt sur les cases claires |
| Fond | **aucun** : pas de bandeau, pas de boîte |
| Position | centre optique **y = 720**, la couture exacte — **et y = 720 aussi sur la slide 4**, qui n'a pourtant pas de couture. Seule la **slide 5 remonte à y ≈ 580 (40 %)**. |

> **La signature du format** : le texte n'appartient à aucune image, il les
> traverse. Le poser à l'intérieur d'une case détruit l'effet.

**Une seule phrase cassée en cinq, jamais terminée.** Relevé :
`You want a fyp?` → `Like this and…` → `Like this…` →
`Don't worry I got you…` → `Just do this…`
Question, instruction, instruction, réassurance, instruction. Quatre sur cinq
finissent en points de suspension.

---

## La couleur — **ce n'est pas un format noir et blanc**

- slide 1 : **rouge saturé** dominant, orange
- slide 2 : N&B pur
- slide 3 : noir, **vert** des bascules iOS, **orange** chaud
- slide 4 : **couleur** froide désaturée
- slide 5 : N&B

> **Aucun filtre uniforme n'est appliqué.** Chaque image garde sa colorimétrie.
> L'unité vient de ce que **tout est sombre**, pas d'un traitement. Passer la
> planche en `grayscale(1)` tue les accents rouge et vert qui font respirer la
> grille. On n'assombrit **qu'au cas par cas**, image par image.

---

## Le corps du post — **il n'y en a pas**

La légende est composée de **cinq hashtags et rien d'autre** :
`#Discipline #mentality #gym #focus #stayhard`

Pas une phrase, pas d'accroche, pas de lien. **Aucune signature sur les slides
des posts mosaïque** — ni logo, ni handle, ni filigrane.

> Écart net avec F1 (`@____unplug`) où toute l'émotion part dans la légende.
> Ici **tout tient dans les images**, et le hors-champ est vide.
> Règle Timo (signature sur l'informationnel) : F2 est de l'émotion → **pas de
> signature**.

---

## Le CTA

Sur la dernière slide uniquement : **une colonne de 5 emoji 👉** au bord droit,
à hauteur des boutons like / enregistrer de TikTok. Rien d'écrit.

> **251K enregistrements sans jamais écrire « enregistre ».** L'appel à l'action
> est une flèche vers l'interface : illisible comme publicité, impossible à
> ignorer.

---

## Composer une planche — l'esprit, pas le remplissage

**Une planche n'est pas une galerie.** Quatre belles images côte à côte ne font
rien. Les cases doivent dire ensemble une chose que le texte ne dit pas — le
texte, lui, ne contient qu'un trou syntaxique.

### 1. Chaque case doit répondre à LA question de la slide — avant tout le reste

C'est la règle qui prime. Le hook pose une question ; **les quatre cases y
répondent, toutes les quatre**. Une case qui a la bonne ambiance mais ne répond
pas est une case perdue — et elle coûte un quart de l'attention.

> **Erreur du 07/10.** Hook « Still comfortable? » et j'avais mis une batterie
> qui meurt. Elle était sombre, elle allait avec le reste, et elle ne dit rien
> du confort. Timo : *« il faut bien que les images soient cohérentes — ici la
> batterie qui s'éteint n'est pas un signe de confort. »* J'avais composé par
> ambiance.

Test : énoncer la question de la slide, puis dire à voix haute ce que chaque
case répond. Si une case demande une pirouette, elle sort.

**Quand cette règle entre en conflit avec la variété des registres, la
cohérence gagne.** Quatre photos qui répondent valent mieux que trois qui
répondent et une capture qui décore.

### 2. La connotation doit servir la POLARITÉ de la question

Une image ne dit pas seulement *quoi*, elle dit *si c'est bien ou mal*. Sous un
hook qui reproche, une image désirable travaille contre le texte.

> **Erreur du 07/10.** Hook « Still comfortable? » et j'avais mis un bain aux
> bougies, un jacuzzi de nuit et un burger photographié comme une publicité.
> Les trois répondaient à la question — et les trois donnaient *envie*. Le
> lecteur répondait « oui, et c'est très bien ». Timo : *« tu dois comprendre
> quelles photos ont une bonne connotation et lesquelles non — celle du jacuzzi
> oui. Tu dois en trouver qui sont misérables. »*

**Le confort qui reproche n'est pas le confort qui fait envie.** Pas le luxe :
l'avachissement. Un téléphone allumé dans le noir, une pizza grasse, un écran
seul dans une pièce vide, un ordinateur dans un lit. Jamais une image qui
pourrait illustrer un magazine de bien-être.

**Test** : si l'image pouvait servir de publicité pour ce qu'elle montre, elle
ne peut pas servir de reproche.

### 3. Alterner les registres de preuve

La source ne met jamais quatre photos du même genre. Elle mélange, dans une même
planche : une **photo réelle** · une **capture d'écran** · un **mot posé sur une
image** · un **avant/après**. C'est cette alternance qui fait croire. Quatre
photos du même type, même bonnes, se lisent comme une banque d'images.

### 4. La capture d'écran est la pièce la plus forte

**Et elle se cadre.** Recadrée au centre, une capture perd son chiffre — et le
chiffre EST la preuve. `22h 6m` est sorti coupé en haut au premier rendu.
Le réglage `pos` d'une case existe pour ça : `{"src": "…", "pos": "0% 50%"}`.
**Regarder d'abord le format de l'image.** `screentile` fait 439×455, presque
carré, posé dans une case en 3:4 : le recadrage mange les CÔTÉS, pas le haut.
J'ai corrigé verticalement deux fois avant de m'en apercevoir.

**Et une capture doit être une vraie capture.** J'avais pris une image
PUBLICITAIRE Netflix — bandeau rouge, cadre de tablette, accroche marketing en
français. Elle se voit immédiatement : une publicité dans une planche détruit
la crédibilité de toutes les autres cases.

Elle est **irréfutable**. `22h 6m` sur un vrai écran Temps d'écran ne se discute
pas ; une photo de quelqu'un sur son téléphone, si. Le post de référence à
10,8M contient une capture d'alarmes — pas par hasard.

> **Au moins une capture par planche quand le sujet s'y prête.** C'est la seule
> case qui apporte une preuve que les autres ne peuvent pas apporter.

### 5. Alterner les valeurs, pas seulement les sujets

Quatre cases sombres : la couture disparaît, le texte blanc se noie, la planche
devient une tache. **Il faut au moins une case claire ou un aplat** — et la
source les place en diagonale, jamais côte à côte.

### 6. Composer POUR la couture

Le texte traverse à y=720. Donc :
- les deux cases du **haut** doivent être calmes **en bas** ;
- les deux cases du **bas** doivent être calmes **en haut**.

Un visage centré bas dans une case haute, et le hook lui passe sur la bouche.
C'est la faute qu'on ne voit qu'au rendu.

### 7. Un visage par planche, au maximum

Deux visages se concurrencent, le regard ne sait plus où aller. Le visage est la
case la plus forte : on n'en met qu'une, et on la place en diagonale du vide.

### 8. Chaque case doit pouvoir se dire en trois mots

« la salle à 5h », « 22h d'écran », « l'escalier », « lui ». Si une case demande
une phrase pour être comprise, elle ne déclenche rien — elle décore. Et une case
qui décore est une case perdue, parce qu'elle occupe un quart de l'attention.

---

## Règle dure sur les images

Les cases ne sont pas une illustration : ce sont des **déclencheurs
d'identité**. Chacune doit dire *« ça c'est moi »* ou *« ça c'est qui je veux
être »*.

**Médias admis, mélangeables dans une même planche :**
illustration éditoriale · rendu 3D · capture d'écran d'alarmes iPhone · bandeau
d'icônes · un mot posé sur une image (`REDEMPTION`) · un avant/après · un aplat
noir avec un seul signe (`● REC`).

**Interdit :** toute image générée · **toute photographie d'archive**.

---

## Rendu

```bash
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
  --window-size=1080,1440 --default-background-color=00000000 \
  --screenshot=OUT.png IN.html
```

---

## Journal — ce qui a été appris

**05/10/2026 — erreur n°1 : photos d'archive dans une mosaïque**

Premier essai monté avec le stock : portrait de 1900, l'*Endurance* dans les
glaces, une forge, un podium de marathon. Géométrie juste, planche morte.

**Pourquoi.** Ce format ne montre pas des images intéressantes, il montre des
images **auxquelles le lecteur veut ressembler**. L'archive produit de la
distance historique — l'inverse exact de la projection d'identité. Elle marche
sur le NEWS, où elle prouve ; elle échoue ici, où elle doit faire désirer.

> J'avais **déjà écrit cette contre-indication** dans le gabarit p5 avant de
> refaire l'erreur. **Relire les contre-indications du format avant de choisir
> les images, pas après le rendu.**

**05/10/2026 — erreur n°2 : un démontage de surface**

Premier passage : j'avais relevé le ratio, la grille et la position du texte, et
je me suis arrêté là. Timo : « on voit rien d'autre […] des types d'images en
particulier, un ton, une police, les images colorées ou pas, en quoi consiste le
body. Il faut tout traiter, méthodiquement. »

Ce que le second passage a trouvé et que le premier avait manqué :

1. **Slide 4 n'est pas une mosaïque** — c'est une photo pleine page en couleur.
   Le partage est 3 + 2, pas 4 + 1. Je ne l'avais jamais ouverte.
2. **Le format n'est pas en noir et blanc.** Rouge saturé slide 1, vert iOS et
   orange slide 3, couleur slide 4. J'avais écrit « N&B, désaturé » et appliqué
   un `grayscale(1)` global — un traitement que la source ne fait pas.
3. **La fonte est Proxima Nova Bold**, la police « Classic » de l'éditeur
   TikTok, en casse normale. Non identifiée au premier passage.
4. **Il n'y a pas de légende** — cinq hashtags, rien d'autre. Jamais vérifié.
5. **La progression dramatique** abstrait → personnel, qui est la vraie raison
   pour laquelle le carrousel tient. Jamais formulée.
6. Le texte est à **y=720 sur la slide 4 aussi**, sans couture : c'est ce qui
   raccorde la pleine page aux mosaïques.

> **Règle de méthode.** Un démontage n'est pas fini tant que je n'ai pas traité,
> pour chaque slide : la structure, chaque case une par une, la colorimétrie, la
> typographie au nom près, le texte, la légende, le son, et le rôle de la slide
> dans la progression. **Ouvrir toutes les slides, sans exception.**

**06/10/2026 — erreur n°3 : une police affirmée sans mesure, et jamais installée**

J'avais écrit « Proxima Nova Bold, la police Classic de l'éditeur TikTok ».
Deux fautes en une :

1. **C'était une déduction au jugé**, présentée comme un relevé. Je n'avais
   comparé aucune lettre à aucun candidat.
2. **Proxima Nova n'est pas installée sur la machine.** Test de chasse :
   `Proxima Nova` mesure 505,7 px, soit exactement le fallback monospace — donc
   absente. Mes rendus tournaient en **Avenir Next** par repli, pendant que le
   commentaire du gabarit annonçait autre chose.

Timo : « la police est la même que sur la référence. Ça me paraît bizarre. »
Il avait raison de ne pas me croire.

**Ce que la mesure dit vraiment.** Comparaison de `Don't worry I got you…`
recadré sur la source contre six candidats installés, à hauteur de capitale
égale :

| | avance moyenne |
|---|---|
| **source** | **0,5068 em** |
| Avenir Next Bold, chasse naturelle | **0,5078 em** |

0,2 % d'écart. Avenir Next est un candidat solide — et c'est **une police
système iOS**, cohérent avec des planches montées au téléphone. Helvetica Neue
reste à 1 % et n'est pas exclue ; Futura (+11 %) et Gill Sans (+3 %) le sont.

**Je ne peux pas prouver quelle police exacte Reset Club a utilisée.** Ce que je
peux affirmer, parce que mesuré : sans-serif géométrico-humaniste, graisse 700,
`g` à étage unique, `y` à descendante droite, **chasse naturelle**, rapport
largeur/hauteur-de-capitale ≈ 15,5.

> **Leçon.** Le `-1px` de tracking que j'avais mis était une invention : la
> mesure donne une chasse naturelle. Et une police nommée dans un gabarit doit
> être **vérifiée installée** avant d'être écrite — sinon le fichier documente
> une chose et en rend une autre.

---

## L'aplat noir à énoncé unique — le device de marque du compte

Une case de la grille est **un aplat noir portant un seul énoncé**, sans photo.
Relevé sur quatre posts différents, sous quatre formes :

| Forme | Post |
|---|---|
| `● REC` en orange | 10,8M et 909,2K |
| `99%` en blanc | 909,2K |
| cerveau **vert allumé** / cœur **rouge éteint** | 21,2K « Winter arc is calling. » |
| `Motivation` **gris éteint** / `Discipline` **vert allumé** | 14,9K « Mentality » |

> **La forme à bascules iOS est la signature.** Elle énonce une hiérarchie de
> valeurs en deux lignes, sans phrase. C'est le seul endroit du format où le
> compte affirme quelque chose — et il l'affirme **avec une interface, pas avec
> des mots**. Gabarit : `p8_plate_toggle.html`.

Ce n'est pas un accident de composition : c'est répété de post en post. Une
planche sans aplat noir perd la marque.

---

## Le second format du compte — les listes signées

Le compte fait tourner **deux formats**, pas un :

| | Mosaïque (F2) | Liste |
|---|---|---|
| Structure | grille 2×2 ou 3×3 | **une seule photo pleine page** |
| Texte | phrase coupée, **centrée sur la couture** | **titre aligné à gauche, terminé par deux-points** |
| Logo | **aucun** | **logo RESET CLUB en haut à gauche** |
| Exemples | « You want a fyp? » · « Mentality » | « 8 habits that will change your life fast: » · « 8 rules for your 20s: » |
| Performance | **10,8M · 909K · 171K** | **5 730 · 18,1K** |

> **Deux ordres de grandeur d'écart.** Sur ce compte, l'informationnel signé fait
> mille fois moins que l'émotionnel non signé. Ça valide la règle Timo —
> signature sur l'informationnel uniquement — **et** ça dit où est le volume.

---

## Le hook n'est pas toujours une phrase coupée

Relevé sur la grille du compte : `Mentality` (**un seul mot**) ·
`No talent. Just discipline.` (**deux phrases closes**) ·
`Winter arc is calling.` (**une phrase close**) ·
`Discipline doesn't care if you feel good.` (phrase close).

La phrase coupée en points de suspension est le mécanisme du **carrousel long**
(5 slides). Sur un post court, le hook peut être **un énoncé clos** : un mot, une
sentence. Ce qui ne varie jamais : **blanc, gras, centré sur la couture.**
