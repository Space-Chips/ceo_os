---
name: wakeapp-analyst
description: >-
  Le cerveau de l'operation contenu WakeApp. Lit performance.csv, attribue les
  resultats aux variables reellement testees par les formats valides
  (equation / news / mosaic / archive), et sort LA REPARTITION DES FORMATS de la
  prochaine vague : combien de posts de chaque format, par compte, et pourquoi.
  Charge ce skill des que de nouvelles metriques arrivent, pour la vague
  d'analyse hebdomadaire, ou pour decider quoi produire ensuite.
---

# WakeApp Analyst — mesurer, attribuer, répartir

Transforme des posts publiés en **une décision de production**. Étoile polaire =
**installs** ; tout le reste la prédit.

> Ce skill décide une chose que rien d'autre ne décide : **combien de posts de
> chaque format on produit la semaine prochaine.** Tout le reste est au service
> de ça.

---

## Le tableau

**`_HUB/marketing/performance.csv`** — une ligne par post. Table neuve au
06/10/2026 ; l'ancien `registry.csv` (668 lignes, taxonomie obsolète) n'est pas
repris et ne doit pas l'être.

**Rempli à la publication** — par `automation/batch.py`, jamais à la main :
`post_id` · `date_posted` · `account` · `channel_id` · `platform` · `format` ·
`signed` · `slides` · `hook` · `hypothesis`

**Variables par format** — c'est là que se fait l'attribution :

| format | variables inscrites |
|---|---|
| `equation` | `axis` · `object` · `verdict` |
| `news` | `body_style` (caps/bullets) |
| `mosaic` | `grid` (2x2/3x3) · `plate` (none/rec/toggle) |
| `archive` | — |

**Rempli à +72 h** — par `fetch_tiktok_metrics.py` / `fetch_ig_metrics.py` :
`views` · `likes` · `saves` · `shares` · `comments` · `completion` ·
`profile_visits` · `link_clicks` · `follows`

---

## Le score

```
SCORE = 0.35·save_rate + 0.30·share_rate + 0.20·ctr + 0.15·completion
```

**Les vues n'entrent pas dans le score.** On optimise la valeur perçue (saves),
la propagation (shares) et la conversion (ctr). Les vues sont du contexte.

**Chaque taux est normalisé par la moyenne de SON compte** avant pondération.
Sans ça on compare le volume des comptes, pas la qualité des formats — et le
compte le plus gros gagne toujours.

---

## La répartition — ce que le skill produit

Calculée par `automation/analyze.py` :

| règle | valeur | pourquoi |
|---|---|---|
| **Plancher d'exploration** | **2 posts / format / vague** | un format ne meurt jamais d'un petit échantillon |
| **Seuil de jugement** | **n ≥ 5** | en dessous, un format reste au plancher et ne peut pas gagner de slots |
| **Rétrogradation** | n ≥ 10 **et** score < 50 % du leader → **1 slot** | on arrête de payer pour un perdant confirmé |
| **Le reste** | **au prorata du score** | l'exploitation suit la mesure, pas l'avis |

```bash
python3 automation/analyze.py --slots 20
```

> **On ne mise jamais sur une moyenne de deux posts.** C'est la raison du seuil
> n ≥ 5 : sans lui, un coup de chance sur un post rafle la vague suivante.

---

## La matrice — tous les formats sur toutes les niches

**Ce n'est pas un format par compte.** L'allocation dit *combien de posts par
format* ; la file les répartit ensuite **sur les 4 comptes à ±1 près**.

- chaque paire (format, compte) a **au moins 1 post par vague** ;
- aucune paire ne reste à **0 sur deux vagues de suite** ;
- un format n'est jugé **par niche** qu'à partir de n ≥ 5 **sur cette niche**.

> Si on spécialise tôt, on ne saura jamais si un format marchait mal, ou s'il
> marchait mal *sur cette niche-là*. La spécialisation est une conclusion, pas
> un point de départ — et on ne l'a pas mesurée.

---

## Ce qu'on attribue, et le piège

Le script groupe par `format`, puis par `axis`, `object`, `verdict`,
`body_style`, `grid`, `plate`, `signed`, `account`.

**Le piège : ne changer qu'une ou deux variables par vague**, et tenir le reste
au meilleur connu. Trois variables qui bougent ensemble = aucune attribution
possible, et la vague est perdue pour l'apprentissage même si elle performe.

### Les trois lois déjà mesurées — à ne pas re-tester

Elles sortent du démontage des sources, pas de nos posts. Elles sont des
**défauts**, pas des hypothèses :

1. **L'axe pèse plus que l'esthétique.** Sur `@astroscope`, quatre posts avec le
   même corps : trois à ~1 000, un à 7 078. Seule différence, la slide 1.
2. **La signature suit la nature du format.** Sur `@the.atomic.reset`,
   l'émotionnel non signé fait 10,8M et 909K ; l'informationnel signé fait
   5 730 et 18,1K. `batch.py` l'impose : `equation`/`mosaic` non signés,
   `news`/`archive` signés. Ne pas en faire une variable.
3. **Pas de légende.** Les deux comptes de référence publient des hashtags
   seuls. Tout tient dans les slides.

---

## La vague hebdomadaire — l'ordre des opérations

1. `fetch_tiktok_metrics.py` → remplit les métriques à +72 h, passe `status` à
   `measured`
2. `analyze.py --slots N` → rapport + répartition
3. Lire les 3 meilleurs posts : **qu'est-ce qui a changé ?**
4. Écrire la vague suivante selon la répartition, **en ne bougeant qu'une ou
   deux variables**
5. `batch.py … --confirm` pour chaque post — jamais de publication hors de ce
   chemin, sinon la ligne manque et le post est perdu pour l'attribution

---

## Ce que ce skill ne fait pas

- Il ne publie pas → `wakeapp-autopost`
- Il ne dessine pas → `wakeapp-equation`, `wakeapp-news`, `wakeapp-mosaic`,
  `wakeapp-archive`
- Il ne juge pas un format sur moins de 5 posts, même si le résultat est
  spectaculaire. **Surtout si le résultat est spectaculaire.**
