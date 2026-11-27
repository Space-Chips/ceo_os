---
name: wakeapp-news
description: >-
  Produit un carrousel WakeApp au format NEWS (p6), copie fidele de @raptv :
  une histoire vraie racontee en 3 a 5 faits chronologiques, photos reelles du
  sujet, accent sur les noms propres et les chiffres, aucun CTA. Charge ce skill
  des qu'il s'agit d'ecrire, rendre, corriger ou critiquer un carrousel news,
  de choisir entre les deux styles de corps, ou de sourcer les photos d'une
  histoire. Contient la doctrine, les specs au pixel et le journal des erreurs.
---

# Format NEWS — p6

Référence : **@raptv**. Carrousel Juan García (170,8K likes · 3 399
enregistrements · 1 837 partages) et carrousel *Endgame* (1 476 likes, 3 slides).

---

## Le mécanisme — à comprendre avant de produire

**On rapporte, on ne conseille pas.** Pas de curiosity gap, pas de promesse, pas
de CTA. La rétention ne vient pas d'une question laissée ouverte mais de la
**progression narrative** : chaque slide ajoute un fait, on swipe pour connaître
la suite de l'histoire.

**Une slide = un fait.** Dans l'ordre chronologique. Jamais de commentaire,
jamais de morale, jamais « ce que ça nous apprend ».

**L'absence de CTA est ce qui rend le format crédible.** Y ajouter une slide de
promotion le ramène au rang de publicité et détruit l'effet.

---

## Les trois règles dures

### 1. Les photos montrent le sujet

De **vraies photographies**, de **la personne ou du lieu dont parle l'histoire**.

Interdit, sans exception :
- illustration, dessin, rendu 3D, image générée
- photo générique ou d'illustration (« un homme avec un téléphone »)
- photo d'un autre sujet que celui de l'histoire

> Chez la référence, les cinq slides de Juan García sont **cinq photos de Juan**.
> C'est ce qui fait croire au récit. Une image décorative dans un format news
> est un mensonge visuel.

**Conséquence de production :** on choisit l'histoire **après** avoir vérifié
qu'il existe des photos libres du sujet, pas l'inverse. Chercher sur Wikimedia
Commons d'abord, écrire ensuite.

### 2. L'accent ne touche que trois choses

Nom propre · chiffre · enjeu. **Jamais un verbe, jamais une liaison.**

> JUAN · ÁNGEL · 120 DAYS · 30 YEARS · FINAL 4 · $1M · BETTER FUTURE
> GOOGLE · TRISTAN HARRIS · 2013 · 2016 · US SENATE · NO POWER

C'est cette discipline qui donne l'air d'un bandeau d'information plutôt que
d'un post de marque.

### 3. Tous les faits sont vérifiables

Dates, chiffres, citations. Si une précision ne peut pas être sourcée, elle
saute — on ne l'arrondit pas, on ne l'invente pas.

---

## Les deux styles de corps

| | **A — capitales** | **B — puces** |
|---|---|---|
| Fichier | `p6_news_body_caps.html` | `p6_news_body_bullets.html` |
| Casse | CAPITALES | casse normale |
| Contenu | une phrase, un fait | deux puces, deux faits chiffrés |
| Corps | 60 px | 54 px |
| Interligne | 1.46 | 1.52 |
| Quand | l'histoire **avance** | l'histoire **chiffre** |

**Le style A raconte, le style B énumère.**

> ### Un carrousel = UN seul style, du début à la fin
>
> **Jamais de mixage.** On choisit le style le plus adapté à l'histoire et on s'y
> tient sur toutes les slides de corps. Alterner A et B dans un même carrousel
> casse l'unité et se voit immédiatement.
>
> **La couverture, elle, ne varie jamais** — même gabarit quel que soit le style
> de corps retenu.

**Comment choisir :** l'histoire progresse dans le temps → **A**.
L'histoire empile des chiffres ou des records → **B**.

---

## Le détail qui trahit un faux

**Le fond noir épouse chaque ligne.** Ce n'est **pas** un bandeau pleine largeur.
Le bord droit est en dents de scie, il suit la longueur de chaque ligne.

```css
p{display:inline;background:#0A0A0A;
  -webkit-box-decoration-break:clone;box-decoration-break:clone;
  padding:12px 18px;line-height:1.46}
```

Un bloc pleine largeur se repère immédiatement comme une imitation ratée.

---

## Specs — 1080 × 1920

Zones sûres : haut 120 · bas 470 · droite 200 sous y≈880.

### Couverture `p6_news_cover.html`

| Élément | Spec |
|---|---|
| Photo | `top:0` · `h:1450` · `object-position:center 35%` |
| **Dégradé** | `.30` à 0% → `0` à 22% → `.55` à 52% → `.93` à 70% → opaque à 82% |
| Médaillon | `top:262 right:54` · **`470×470`** · bord **14 px** accent · `object-position:center 18%` |
| Étiquette | `NEWS` blanc, texte noir, 26 px/800, `ls:2` |
| Titre | 68 px/800 · `lh:1.03` · `ls:-1` · **capitales** |
| Sous-ligne | 30 px italique `#d6d6d6` |
| Filet | `bottom:470` · 3 px blanc |

> **Le dégradé n'est pas décoratif.** C'est lui qui rend le titre lisible. Une
> ombre portée ne suffit pas : le texte se bat avec l'image.

### Corps

| Élément | Spec |
|---|---|
| Photo | `h:1450` plein cadre |
| Filigrane | avatar 62 px + handle 22 px, `top:140 left:56`, opacité .9 |
| Bloc | `left:52 right:190 bottom:~510` |
| Crédit | 15 px, `rgba(255,255,255,.35)` |

---

## Rendu

```bash
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
  --window-size=1080,1920 --default-background-color=00000000 \
  --screenshot=OUT.png IN.html
```

**Toujours regarder le PNG.** Les erreurs de ce format sont invisibles dans le
HTML et évidentes à l'image.

---

## Journal — ce qui a été appris

Section vivante. Toute correction de Timo s'inscrit ici, datée.

**05/10/2026 — trois erreurs sur la première tentative**
1. *Pas de dégradé sur la couverture.* Je m'appuyais sur `text-shadow`. Timo :
   « il y a un dégradé vertical entre image et fond qui fait que le texte se voit
   mieux ». Corrigé.
2. *Bandeau noir pleine largeur sur les corps.* La référence fait épouser le
   noir à chaque ligne. Corrigé avec `box-decoration-break:clone`.
3. *Une image illustrative en slide 3.* J'avais utilisé un rendu 3D générique
   de « social media addiction ». Timo : « les images ne doivent pas être
   génériques, ce doit être de vraies images, pas d'illustration ». Règle n°1
   écrite à partir de là.

**05/10/2026 — le second style de corps**
La référence a deux styles, pas un. Le carrousel *Endgame* utilise des puces en
casse normale là où Juan García utilise des capitales. Il faut savoir faire les
deux et choisir selon que la slide raconte ou chiffre.

**05/10/2026 — deux corrections de plus**

4. *J'avais écrit qu'un carrousel pouvait mélanger les deux styles de corps.*
   Timo : « c'est soit une méthode exactement, soit l'autre exactement. Pas de
   mixage. On prend juste la plus adaptée. » La règle est inversée : **un
   carrousel, un seul style**. Et la couverture ne varie jamais.

5. *Médaillon trop petit.* À 330 px, « enfermer une tête comme ça est étrange ».
   Le cadrage étouffait le visage. Porté à **470 px**, avec
   `object-position:center 18%` pour laisser de l'air au-dessus de la tête.
   Leçon générale : **le médaillon doit respirer**, c'est un portrait, pas une
   vignette.

**05/10/2026 — reste à régler**
- La puce blanche du style B disparaît sur un fond clair. Lui donner un fond ou
  l'intégrer au bloc noir.
- Choisir la photo de couverture **en fonction du médaillon** : à 470 px il
  masque une large zone à droite. Sur l'essai Harris, il recouvre le logo
  Google. Cadrer le sujet principal de la photo à gauche.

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
