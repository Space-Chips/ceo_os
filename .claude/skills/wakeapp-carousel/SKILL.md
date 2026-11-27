---
name: wakeapp-carousel
description: Generate on-brand WakeApp faceless-content carousel slides (hook + science body + CTA) as SVG via the visualize/show_widget tool. Consistent flat-vector character system, per-niche visual identity, experiment tagging. Use when producing marketing carousels/slideshows for the WakeApp organic content operation (Instagram carousels, TikTok/Shorts slideshows).
---

# WakeApp Carousel Generator

Produce **faceless-content carousels** for WakeApp's organic growth (model: Scratch AI playbook — value on the niche's domain, killer hook, last slide = CTA). Everything is rendered as **SVG via `mcp__visualize__show_widget`** — no Canva, no external image tool, 100% consistent, free.

## Model (non-negotiable)
- **The hook is THE lever.** Everything else (body science, visuals, CTA) is secondary — a mediocre hook kills a perfect slide 2-9 no one ever sees. Spend disproportionate effort here. Being **clivant** (polarizing, takes a side, picks a fight with a common belief) outperforms being safe/consensual — see "Hook formula & variants" below.
- **Domain value, not app tutorials.** Content teaches something real about focus / screen-addiction / discipline / reclaiming time. The app appears only on the CTA slide.
- Structure: **1 hook slide → 5–8 body slides (1 step each) → 1 CTA slide.**
- **"Super informational"** → drives saves + shares (the growth engine).
- **Science format**: cite REAL, verifiable studies/experiments/scientists on the slide. Never invent a study or a number. If unsure, verify (web search) before using.
- **Never** use the word "AI"/"IA" anywhere in content.
- CTA (⭐ DEPUIS LE 24/07 — L'APP EST LIVE) = **App Store** : afficher `the-wakeapp.com/app` (redirection 301 vers l'App Store). Formulation loss-framed : "Stop losing your mornings → Get WakeApp" / "Your focus won't fix itself → the-wakeapp.com/app". En caption : "Get WakeApp → the-wakeapp.com/app (link in bio)". Le mot "waitlist" est INTERDIT désormais.

## Content formats (pick per post — a tested variable)
- **science-steps** — numbered mechanisms/steps.
- **big-number** — a giant stat is the hero.
- **chart/curve** — visualize the science.
- **myth-bust** — "you think X → actually Y".
- **list** — "N ways / N truths".
- **story-driven** — a **real story/example** illustrates ONE principle, backed by science. Structure: hook (the story's tension) → the principle → the science → the payoff/lesson. Real people, experiments, cases — never invented. This is the **core format of `@the.grit.lab1`** (performance, confidence, daring to act) and a strong option for any niche.

## Canvas
- **TikTok Photo Mode carousel: 1080×1920 (9:16) — LE SEUL FORMAT** (décision Timo 28/08/2026 : TikTok uniquement, Instagram arrêté définitivement).
- ~~Instagram carousel 1080×1350 (4:5)~~ — **abandonné le 28/08/2026.** Versions 4:5 archivées dans `assets/previews/legacy_4x5/`.

### 🚨 ZONES SÛRES TIKTOK — la contrainte n°1 du 9:16
La hauteur en plus n'est PAS de l'espace utilisable : l'UI de TikTok recouvre le cadre.
**Zone sûre réelle = 1080×1330** (y de 120 à 1450) — soit quasiment le canvas 4:5 d'avant.

| Zone | Réservé à | Règle |
|---|---|---|
| Haut 0→120px | nav « Pour toi / Abonnements » | rien de critique |
| Bas 1450→1920px (470px) | légende, pseudo, musique | rien de critique — laisser vide |
| Droite x>880px, sous y≈880 | barre d'actions (like/comment/partage/disque) | texte : `right:200px` |

Conséquences appliquées aux 4 templates :
- **Pas de handle ni de « SWIPE » en bas de slide** : TikTok affiche déjà le pseudo, et la bande est couverte.
- **Colonne de texte plus étroite** (`right:200px`) → titres à 92-96px au lieu de 104-106px.
- **p2_paper : la photo devient un bandeau HAUT** (elle ne peut plus cohabiter latéralement avec le titre sans collision).
- **Listes : retrait suspendu obligatoire** (`padding-left:46px;text-indent:-46px`) — sinon une ligne qui passe à la ligne revient sous la puce et casse le rythme.

## 🔥 DOCTRINE COPY — LA PERFORMANCE (directive Timo 28/08/2026 — PRIME SUR TOUT LE RESTE)

### Règle de densité : « c'est utile, ou ça ne l'est pas »
Biais identifié de l'IA : **elle ajoute des sous-titres, des précisions, des explications. Ça disperse l'attention.**
Slide hook = **kicker (2-3 mots max) + TITRE + UNE ligne.** Point.

| ❌ À SUPPRIMER systématiquement | Pourquoi |
|---|---|
| Nom/fonction de la figure sous la photo | la photo le dit déjà |
| Ligne de « claim » qui reformule le titre | redondance = dilution |
| Sous-titre explicatif | le corps du carrousel explique, pas le hook |
| Lien **et** « ↑ link in bio » | un seul CTA |
| Phrase de pied de slide | vole de l'attention au titre |

### Le hook doit PROVOQUER, pas informer
Test de validation : *« est-ce que MOI j'aurais envie d'aller plus loin ? »* Si c'est tiède, c'est mort.
Un hook factuel ou anecdotique est **mort** — c'est du trivia. Viser **l'émotionnel et l'instinctif**, couplé à la psychologie.

### Les 4 biais à utiliser (imposés)
1. **FLATTER VRAIMENT** — pour qu'ils poursuivent. Le lecteur n'est pas le problème ; il a déjà ce qu'il faut ; il est déjà rare.
   → *« You don't have a focus problem. »* · *« You already have the discipline. »*
2. **RÉSULTAT CONDITIONNEL** — « fais X → Y arrive ». Daté, concret, jamais vague.
   → *« Change one thing tonight — tomorrow morning proves it. »*
3. **AUTORITÉ** — figure/institution réelle, citation réelle, **au service de l'émotion** (pas de l'anecdote).
4. **IDENTIFICATION** — « tu / you », effet miroir. Le lecteur doit se reconnaître en une seconde.

### Recycler est INTERDIT
Un contenu qui ne respecte pas les règles courantes se **reconstruit de zéro**, jamais ne se réhabille.

---

## ⭐ STYLE ÉDITORIAL (directive Timo 23/07 — RÉFÉRENCE : @startup.snack. REMPLACE l'ancien système visuel)
Le problème diagnostiqué : nos slides "font AI" (flat vectoriel + décorations de template). La nouvelle référence est le style éditorial de startup.snack. Règles :

**1. VRAIES PHOTOS (l'arme n°1).** Rendre en HTML/CSS (pas SVG pur) via Chrome headless pour composer photo + texte.
- Posts "figure connue" : portrait réel du personnage — source **Wikimedia Commons UNIQUEMENT** (API : commons.wikimedia.org/w/api.php, chercher le nom, prendre une image CC/PD, noter l'attribution). Crédit discret obligatoire en 9px gris sur la slide (ex. "photo: Wikimedia/JD Lasica CC-BY"). JAMAIS de photo de presse sans licence.
- Posts métaphore : images d'archives **domaine public** (Wikimedia, Library of Congress) : homme qui tombe, boxeurs 1920s, alpiniste, foule vintage… une image qui intrigue, pas une illustration littérale.
- Traitement : noir & blanc ou désaturé + grain léger + dégradé vers le fond pour asseoir le texte (photo en haut ~55-65%, texte en bas). Cache local : `_HUB/marketing/assets/photos/`.
**2. DÉPOUILLEMENT.** SUPPRIMÉS : chip "SCIENCE-BACKED", cercles de glow, courbes décoratives, dots de progression, "SWIPE →" (sauf hook, discret), compteur sur les bodies. Une slide = kicker + titre + 1-2 lignes + handle. C'est tout. Le compteur n/N reste UNIQUEMENT sur le hook (petit badge sombre coin haut droit).
**3. TYPO.** Titre massif (88-120px) en **sentence case avec point final**, interligne 1.02-1.08, graisse 800, PAS de letter-spacing élargi. 1-2 mots/phrases clés en accent (l'orange #E8590C sur papier, l'accent niche sur noir). Kicker au-dessus : petites caps espacées, accent, 26-30px ("THE ZERO TO ONE TEST" / "FABLE 5 · FREE NOW" style).
**4. LA LIGNE CURIOSITY-GAP (signature).** Sous le titre du hook : une ligne bold blanche (la claim : "He says if you can't answer all 7, don't start.") PUIS une ligne italique grise en aversion-à-la-perte qui pointe vers une slide précise : "Most people fail #5 — and never find out why." Toujours les deux.
**5. FONDS.** Deux mondes seulement : **noir pur (#0A0A0A)** ou **papier clair (#EDEBE6 + très léger bruit)**. La couleur de niche ne sert plus de fond mais d'ACCENT (mots-clés, pill, kicker) → l'identité par compte reste lisible sans l'effet template.
**6. POST TEXTE BRUT (1 sur 3-4).** Le format "Cancel weekend plans. You need to:" : liste de points ultra-concrets, texte blanc sur noir pur, zéro déco, à peine le handle en haut. Volontairement peu designé = humain. Marche aussi en slide unique (pas carrousel).
**7. CTA.** Pill accent arrondi "SAVE THIS" sur le hook (petit) et en slide finale ("Save this. Then get WakeApp — the-wakeapp.com"). Fini les footers standardisés.
**8. BODIES.** Numéro géant (120px, accent) + titre court + 2-3 lignes max, même fond que le hook, aucune décoration. Citation source : une seule ligne discrète 24px gris, pas de tiret cérémonieux.
**9. LA PHOTO = LE HOOK UNIQUEMENT (précision Timo 23/07).** Tout l'effort éditorial (photo, composition riche) porte sur la slide 1. Les slides 2-N restent dans la cohérence (même fond, même typo, même accent) mais SIMPLES : texte + numéro, pas de photo obligatoire. C'est exactement le modèle startup.snack — le hook vend, les bodies délivrent.
**10bis. TEMPLATES CANONIQUES — NE PAS RÉINVENTER (validés par Timo le 23/07 : "exactement ce que je veux").** Les QUATRE templates de référence sont des fichiers réels : `_HUB/marketing/assets/previews/p1_photo.html` (editorial-photo), `p2_paper.html` (editorial-paper), `p3_raw.html` (raw-text), `p4_cta.html` (slide finale CTA) — avec leurs PNG à côté comme étalon visuel.
**HEADER OBLIGATOIRE (directive Timo 24/07, modèle startup.snack)** : chaque slide porte en haut à gauche l'avatar du compte (112px, cercle) + @handle + coche — avatars dans `_HUB/marketing/assets/real avatars/` : julian_reed.jpg (dopamine), nathan_frost.jpg (focus), thomas_beck.jpg (consistency), marcus_stone.png (grit). "Ça rappelle et fait humain."
**SLIDE FINALE = p4_cta.html** : CTA loss-framed + pill "GET WAKEAPP" + `the-wakeapp.com/app` + "↑ link in bio" (les deux, toujours). Pour chaque nouveau post : COPIER le template correspondant, changer uniquement contenu/photo/accent/handle, rendre en PNG. Ne jamais recomposer un layout de zéro : c'est la garantie que la qualité du 23/07 se répète à l'identique chaque jour. Améliorations de template = uniquement sur demande de Timo ou verdict data de l'analyste (alors mettre à jour le fichier canonique lui-même).
**10quater. PERSONAS (fixées par Timo le 23/07).** Chaque compte a un auteur nommé, à utiliser partout où un nom apparaît (header du format raw-text, signatures, bios) — jamais de faux titre (pas de Dr./PhD) :
⚠️ **HANDLES MIS À JOUR LE 28/08/2026** — nouveaux comptes TikTok. Les personas sont inchangées, seuls les @handles changent. **Utiliser EXCLUSIVEMENT la colonne TikTok** ; les anciens handles Instagram n'existent plus dans le dispositif.

| Persona | Niche | @handle TikTok (À UTILISER) | ~~ancien handle IG~~ |
|---|---|---|---|
| **Marcus Stone** | grit / performance | **@the.grit.lab1** | ~~@the.grit.lab1~~ |
| **Nathan Frost** | focus | **@the.focus.lab8** | ~~@the.focus.lab8~~ |
| **Julian Reed** | dopamine | **@the.dopamin.lab** | ~~@the.dopamin.lab~~ |
| **Thomas Beck** | consistency | **@consistency_explained** | (inchangé) |

Format d'en-tête raw-text : "Thomas Beck · @consistency_explained ✔". Champ Nom des profils : "Julian Reed | Dopamine & Focus" etc.
**10ter. ROTATION DES 3 FORMATS PAR COMPTE (règle Timo).** Chaque compte doit utiliser LES TROIS formats en rotation — à 1 post/jour/compte : jour J photo, J+1 paper, J+2 raw-text (ordre décalé entre comptes pour qu'un même jour montre les 3 formats à travers les 4 comptes). Noter le format dans `visual_style` à chaque post.
**10. VISAGES HUMAINS = CRÉDIBILITÉ (directive Timo 23/07).** Dès que pertinent, préférer des photos avec des HUMAINS (visages, silhouettes, mains) aux objets/abstractions — ça "fait vrai". Et recommandation compte : les photos de profil des 4 comptes gagneraient à devenir humaines (photo de Timo ou portrait crédible) plutôt que des logos — comme @startup.snack (349k) dont l'avatar est le créateur. Changement à faire par Timo dans chaque app.

## [LEGACY — ne plus utiliser sauf demande explicite] Per-niche visual identity (4 accounts)
| Account (niche) | Handle | Background | Accent | Text |
|---|---|---|---|---|
| Dopamine (anti-scroll) | `@the.dopamin.lab` | `#0B0C0F` | `#FF6A00` orange | `#F5F3EE` |
| Focus (deep work) | `@the.focus.lab8` | `#F4F1EA` | `#0E7C6B` teal | `#141414` |
| Consistency (discipline) | `@consistency_explained` | `#14342B` | `#E7B84B` gold | `#F3EFE3` |
| Grit (performance/stories) | `@the.grit.lab1` | `#0E0B16` | `#8B6CFF` violet | `#F3F1FA` |

Typography: `'Helvetica Neue', Arial, sans-serif`. Headlines `font-weight="800"`, `letter-spacing="-2"`. Captions 700. Body 600.

## Recurring system elements (every slide)
- Top-left: `@handle` (muted). Top-right: counter `n / total`.
- Hook only: `SCIENCE-BACKED` chip (accent outline, rounded).
- Bottom-left: `SWIPE →` (accent). Bottom-right: progress dots (current = accent bar).

## Flat-vector character system
One recurring silhouette figure + accent "screen glow", reused across posts for consistency. Base construction (drop into any slide, recolor glow = niche accent):

```
<!-- DOOMSCROLLER (anti-scroll) -->
<g id="char-scroll">
  <circle cx="540" cy="1120" r="200" fill="{ACCENT}" opacity="0.16"/>
  <path d="M400 1350 C 400 1130 430 1010 540 995 C 650 1010 680 1130 680 1350 Z" fill="#20232B"/>
  <path d="M452 1120 C 470 1060 610 1060 628 1120 L 610 1210 L 470 1210 Z" fill="#282C35"/>
  <circle cx="540" cy="940" r="72" fill="#282C35"/>
  <rect x="516" y="985" width="48" height="40" fill="#20232B"/>
  <circle cx="540" cy="1150" r="90" fill="{ACCENT}" opacity="0.28"/>
  <rect x="505" y="1105" width="70" height="112" rx="12" fill="{ACCENT}"/>
  <rect x="516" y="1120" width="48" height="82" rx="5" fill="#FFD9B0" opacity="0.9"/>
  <path d="M486 985 A 72 72 0 0 0 594 985 Z" fill="{ACCENT}" opacity="0.22"/>
</g>
```

Pose variants (same head/torso, change the prop + posture — build as needed, keep the silhouette + accent-glow language):
- **focused** — upright, laptop glow (calm), for `@wakeapp.focus`.
- **climber** — figure ascending steps / arms up, for `@wakeapp.discipline`.
- **drained** — slumped, clock/hourglass motif, for `@wakeapp.reclaim`.
On light backgrounds, use a dark figure (`#20232B`) with the accent glow; keep it minimal/silhouette — DON'T over-detail (crude beats busy).

## Slide templates (SVG skeletons)

### HOOK
Big headline = `[number] + [forbidden/curiosity angle] + [niche benefit]`. Accent on the number and 1–2 keywords. Chip + character motif + swipe + dots. (See the rendered examples in `_HUB/marketing/`.)

### BODY (one science step per slide)
```
<rect width="1080" height="1350" fill="{BG}"/>
<!-- step badge -->
<circle cx="130" cy="200" r="60" fill="{ACCENT}"/>
<text x="130" y="222" text-anchor="middle" font-size="60" font-weight="800" fill="{BG}">{n}</text>
<!-- step title -->
<text x="70" y="360" font-size="80" font-weight="800" fill="{TEXT}">{STEP TITLE}</text>
<!-- body copy (2–3 lines, ~40 chars/line) -->
<text ... font-size="46" font-weight="600" fill="{TEXT}">{body line 1}</text> ...
<!-- citation -->
<text x="70" y="1180" font-size="34" font-weight="700" fill="{ACCENT}">— {Real source, e.g. Dr. Anna Lembke, Stanford}</text>
```

### CTA (transitional = waitlist)
- Line: `You've got the science. Now build the system.`
- WakeApp wordmark + short value line (`Block distractions. Take back your focus.`).
- **`Join the waitlist → the-wakeapp.com`** (swap to App Store badge at launch).
- Optional SVG phone mockup (rounded-rect device + accent screen) like Scratch's CTA.

## LES 3 VALEURS SÛRES (directive Timo 22/07/2026 — à sur-pondérer dans chaque batch)
1. **Figure connue** — encadrer le contenu par une personnalité : "5 rules Elon Musk actually follows", "How Steve Jobs killed distraction", "The habit Kobe never skipped". ⚠️ RÉEL uniquement : citations/habitudes documentées et sourçables (interviews, biographies, discours) — les fausses citations virales sont interdites ; en cas de doute, vérifier (web) ou changer de personnage. Personnages qui portent dans nos niches : Musk, Jobs, Naval, Kobe, Goggins, Huberman, Cal Newport, Duckworth, Da Vinci, Marc Aurèle.
2. **Le chiffre en ouverture** — nombre + promesse : "6 habits that…", "60% of people…", "23 minutes lost every…". Le chiffre va dans les 3 premiers mots du hook et en énorme sur la slide.
3. **Controverse assumée — ne pas y aller de main morte** : attaquer frontalement une pratique/croyance populaire ("Morning routines are useless", "Meditation won't fix your focus", "Your to-do list is why you procrastinate", "Studying more hours is making you dumber"). Le hook doit fâcher une partie des lecteurs — c'est le but. Garde-fou inchangé : la slide 2-3 doit résoudre la provocation avec de la science réelle (clivant ≠ faux), et jamais d'attaque contre des personnes/groupes — on attaque des pratiques et des croyances.
Combinaisons = encore plus fort : figure + chiffre ("The 5 rules Elon Musk uses to protect 4 hours of deep work"), controverse + chiffre ("90% of morning routines are procrastination").
Data 2026 : hook de 5-8 mots, promesse spécifique, curiosity gap ; l'algo sur-pondère saves + partages DM → viser le "save this" à chaque body.
4. **Aversion à la perte (directive Timo 22/07) — framing par défaut** : formuler en PERTE plutôt qu'en gain, à intensité réelle. "You're losing 23 minutes every time you check" > "Save 23 minutes". "Every scroll is stealing your focus" > "Improve your focus". "What your phone cost you this week" > "What you could achieve". S'applique au hook ET aux bodies ET aux CTA ("Stop losing your mornings → get WakeApp" > "Get more done"). Variable trackée : `framing` (loss/gain) dans le Sheet — garder ~1 post gain-framed tous les 2-3 jours en contrôle pour que l'analyste mesure l'écart réel par niche ; la data prime sur la règle.

## Hook formula & variants
`[number] + [angle] + [benefit]`. Angles that convert: "barely-legal", "unconventional", "X truths no one tells you", "what X does to your brain", "I tried X for 7 days", "the science of…", "the truth about…".

**Clivant > consensual.** A hook that makes some readers go "no, that's wrong" (and stop to argue/comment) beats one everyone nods along to — disagreement is a swipe-stopper, agreement is scroll-past. Before shipping a hook, ask: *does this take a side, or could literally anyone have written it?* If it's the latter, sharpen it.
- **Attack a popular belief by name** — "Discipline isn't the thing. Motivation isn't either." / "Everything you know about willpower is backwards."
- **Blame something people defend** — the productivity-guru industry, "just delete the app", morning routines, hustle culture.
- **Say the uncomfortable version out loud** — "You're not lazy. You're optimized — just for the wrong reward." / "Your 'relapse' was never a failure. It was the plan working."
- **Contradict the reader's self-image** — "You didn't lose your focus. You never trained it." Make it personal (`you/your`), not abstract.
- **Pick a fight with a number** — reframe a stat people are proud of as evidence against them (streak count, hours "productive", times checked phone).
- Guardrail: clivant ≠ false. The contrarian claim still has to resolve into the real science by slide 2-3 — the hook picks the fight, the body wins the argument.

## Elevated text-first visual system (THE differentiator — must beat a character)
Text-first ≠ plain. Every slide out-performs a character via striking design:
- **One hero device per slide** — a huge word, a giant number, or a chart. Never a wall of even text.
- **The stat IS the visual**: lead science points with a massive number (`96×`, `23 MIN`, `43%`) at 200–300px, accent color; one-line meaning under it.
- **Data-viz formats (recurring, high-save):**
  - *Big-number* — giant stat + meaning + a small motif (dot field, bar).
  - *Curve/chart* — visualize the science (dopamine curve, focus-over-time, usage decline): SVG line/area, accent stroke, dashed baseline, 2–3 annotations, a shaded "deficit/gain" zone.
  - *Comparison bars* — with/without, before/after (2 bars).
  - *Progress/steps* — ascending bars or concentric rings.
- **Signature motif per niche** (recurring graphic language):
  - reset (anti-scroll): dot field · infinite-scroll spiral · dopamine curve.
  - focus: concentric target rings · one sharp converging line.
  - discipline: ascending bars · mountain steps.
  - reclaim: clock · hourglass · a grid of "hours".
- **Depth (subtle, flat)**: ONE faint accent glow circle (low opacity), layered panels, strong fg/bg contrast. No gradients/noise.
- **Typography**: one dominant element, mixed weights, tight `letter-spacing` on headlines, big scale jumps.
- **MEANING-ONLY (hard rule)**: every graphic must ENCODE the point — a real data-viz/motif (bars = comparison, curve = a real trend, dot field = a count). NEVER add decorative shapes/squiggles/filler. If there is no meaningful visual, clean typography alone is better than a pretty-but-meaningless object.

## Output & logging
1. Render **each slide** with `mcp__visualize__show_widget`, title `wakeapp_{account}_{postid}_slide{n}`, correct BG/accent for the niche.
2. Return the **full copy** (all slides) + **caption + hashtags**.
3. Emit the **experiment tag row** for the Google Sheet: `account · niche · visual_style · accent · hook_type · format · pillar · topic · hypothesis`.
4. Keep the same system elements + character language so every post is unmistakably that account.

## Guardrails
- Real studies only; put the source on the slide.
- No "AI"/"IA" in content.
- CTA = waitlist until the app is live.
- Match the account's BG/accent exactly (consistency = brand).
