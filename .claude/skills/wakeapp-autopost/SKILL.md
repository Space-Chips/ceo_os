---
name: wakeapp-autopost
description: >-
  Publie un post WakeApp sur les comptes TikTok via l'API Postiz auto-hebergee,
  et inscrit automatiquement sa ligne dans performance.csv. Remplace l'ancien
  pipeline navigateur (wakeapp-publish), obsolete depuis la validation de la
  Content Posting API. Charge ce skill pour publier, planifier une vague,
  verifier l'etat des canaux, ou diagnostiquer un echec de publication.
---

# WakeApp Autopost — publication par API

Remplace `wakeapp-publish` (pilotage de Chrome par presse-papiers). **Obsolète**
depuis que la Content Posting API TikTok est validée : on poste par API, plus
par navigateur.

---

## L'infrastructure

| | |
|---|---|
| Postiz | auto-hébergé, **VPS OVH** `ubuntu@51.83.77.198`, `/opt/postiz` |
| API | `https://postiz.the-wakeapp.com/api/public/v1` |
| Clé | en tête de `automation/postiz_post.py` |
| Canaux | **4, TikTok uniquement** — Nathan Frost · Julian Reed · Thomas Beck · Marcus Stone |
| Sauvegarde | `pg_dump` quotidien 03h30 sur le VPS |

> **Aucun canal Instagram n'est connecté.** Les 4 canaux actifs sont TikTok.
> Pour publier sur IG il faut d'abord reconnecter les canaux dans Postiz.

Vérifier que tout répond :

```bash
curl -s -H "Authorization: $POSTIZ_KEY" \
  https://postiz.the-wakeapp.com/api/public/v1/integrations | head -c 400
```

> Ne jamais relancer d'instance Postiz locale sur le Mac — conflit de tunnel
> Cloudflare, et c'était la cause racine des pannes `past-due` d'avant juillet.

---

## Le seul chemin autorisé

```bash
python3 automation/batch.py \
  --channel "Julian Reed" --format equation --account dopamine \
  --slides ../assets/batches/2026-10-07_eq_01 \
  --caption ../assets/batches/2026-10-07_eq_01/caption.txt \
  --axis "top app" --object sablier --verdict lifespan \
  --hypothesis "l'axe variable bat l'axe general" \
  --when 2026-10-07T18:00:00Z --confirm
```

**`batch.py` fait deux choses indissociables** : il publie *et* il inscrit la
ligne dans `performance.csv`.

> **Ne jamais appeler `postiz_post.py` directement.** Il publie sans inscrire.
> Un post publié hors de `batch.py` est un post qu'on ne pourra pas attribuer —
> donc du budget dépensé pour rien. C'est la seule règle dure de ce skill.

**Sans `--confirm`, rien ne part.** C'est le défaut : publier est irréversible,
et l'essai à blanc affiche exactement ce qui serait envoyé.

---

## La signature est imposée, pas choisie

`batch.py` écrit `signed` à partir du format, d'après la mesure :

| format | signé |
|---|---|
| `equation` · `mosaic` | **non** (émotionnel) |
| `news` · `archive` | **oui** (informationnel) |

Sur `@the.atomic.reset` : émotionnel non signé **10,8M** et **909K** ;
informationnel signé **5 730** et **18,1K**. Ce n'est pas une variable à tester.

---

## Préparer les slides

Dossier par post, fichiers `slide1.png … slideN.png`, plus `caption.txt`
dont **la première ligne est le hook** (reprise dans le tableau).

Dimensions par format — elles ne sont pas interchangeables :

| format | cadre |
|---|---|
| `equation` · `mosaic` · `news (fiche)` | **1080×1440** |
| `archive` | **1080×1350** |
| `news (p6)` | **1080×1920** |

Rendu depuis les gabarits :

```bash
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
  --window-size=1080,1440 --virtual-time-budget=9000 \
  --screenshot=slide1.png p10_equation.html
```

`--virtual-time-budget` est obligatoire quand le gabarit charge une police
Google Fonts (p10, p9), sinon la capture part avant le chargement.

**Toujours regarder les PNG avant de publier.** Les fautes de ces formats sont
invisibles dans le HTML et évidentes à l'image.

---

## Le contrôle de propreté — barrière obligatoire avant publication

**Aucun post ne part sans que les PNG aient été regardés un par un.** Ce n'est
pas une relecture de confort : c'est ce qui sépare un compte qui a l'air pro
d'un compte qui a l'air généré.

Les onze points, dans cet ordre :

| # | contrôle | la faute typique |
|---|---|---|
| 1 | **Rien ne déborde du cadre** | dernière ligne coupée en bas, mot tronqué à droite |
| 2 | **Rien ne se superpose** | texte sur texte, titre sur une zone chargée de l'image |
| 3 | **Zones sûres TikTok** : rien d'utile sous **y 1230** ni à droite de **x 880** sous y≈880 | la légende et la colonne de boutons mangent le coin |
| 4 | **Contraste suffisant partout** | texte blanc qui traverse une zone claire de la photo |
| 5 | **Les polices ont chargé** | sans `--virtual-time-budget`, la capture part avant Google Fonts et le rendu tombe en police de repli — visible et moche |
| 6 | **Aucun reste de gabarit** | `PLACEHOLDER_`, un texte d'exemple du gabarit canonique oublié |
| 7 | **Pas de ligne veuve** | un mot seul sur la dernière ligne d'un titre |
| 8 | **Images nettes** | agrandissement flou, filigrane de banque d'images |
| 9 | **L'accent est celui du compte** | une planche dopamine en teal parce que la palette n'a pas été passée |
| 10 | **La signature suit le format** | signée alors que c'est de l'émotionnel, ou l'inverse |
| 11 | **Le nombre de slides est le bon** | une slide manquante passe inaperçue dans un dossier |

> Les points 5, 6 et 9 sont des fautes de **chaîne**, pas de goût : elles
> arrivent quand `build.py` a tourné sans qu'on regarde. Ce sont les plus
> faciles à laisser passer et les plus honteuses en ligne.

Sur une vague entière, regarder les PNG **côte à côte** : un défaut de série
(même marge fausse sur 7 posts) ne se voit pas slide par slide.

---

## La légende

**Hashtags seuls.** Les deux comptes de référence (`@the.atomic.reset`,
`@astroscope`) ne publient aucune phrase. Tout tient dans les slides.
La première ligne de `caption.txt` sert de `hook` dans le tableau.

Exception relevée : `@____unplug` met l'émotion dans la légende — cohérent, ses
slides sont des prescriptions nues. Si on publie du format `archive`, la légende
peut porter le texte.

---

## Cadence

**1 post par compte et par jour maximum.** Règle de discrétion conservée depuis
la migration : au-delà, on s'expose à une limitation sans rien gagner.
La publication est disponible en continu (le VPS tourne 24/7).

---

## Diagnostic

| symptôme | cause | parade |
|---|---|---|
| `401` sur `/integrations` | clé changée | relire la table `Organization` sur le VPS |
| canal `disabled` | token TikTok expiré | reconnecter le canal dans Postiz — **Postiz ne rafraîchit les tokens que sur le chemin de publication** |
| post `past-due` | ancien symptôme Mac | ne doit plus arriver : le VPS tourne en permanence. Si ça revient, vérifier les conteneurs avant toute autre hypothèse |
| upload refusé | PNG hors dimensions | vérifier le cadre du format |

Accès base sur le VPS :

```bash
docker exec postiz-postgres psql -U postiz-user -d postiz-db-local
```
