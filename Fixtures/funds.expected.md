Dans ce tableau [#1] je veux que l’identifiant [#2] ait la même couleur que le BIC [#3] sans changer sa police. [#4]

## Repères
- [#1] · localhost:3000/funds/supports · p « Support » · `p` (ambigu) · tableau « Supports » · section « Placements »
  `app/components/DataTable.vue` (style Vue d’un parent) · `app/components/PageShell.vue` (style Vue d’un parent) · x=27 y=81 · 125×14 px · monospace 12px · graisse 400 · texte rgb(0, 0, 0)
- [#2] · même page que #1 · ligne 1, colonne 5 « Identifiant » · Support démo · `p` (ambigu) · libellés comme #1
  sources comme #1 · x=579 y=114 · 125×28 px · monospace 12px · graisse 400 · texte rgb(23, 23, 23) · `font-mono text-neutral-900`
- [#3] · même ligne que #2, colonne 6 « BIC » à droite · `span` (ambigu)
  sources comme #1 · x=717 y=121 · 125×14 px · même typo que #2 · couleur différente rgb(115, 115, 115) · `font-mono text-neutral-500`
- [#4] · Identifiant · même cible que #2

**Foxpin CLI · Contexte supplémentaire facultatif**
`foxpin inspect 22222222-2222-4222-8222-222222222222 {numeroRepere}`
Filtres combinables · `--components` sources · `--dom` structure · `--css` styles · `--ax` accessibilité
Remplace {numeroRepere} par le numéro souhaité (ex. 2 pour #2). inspect accepte plusieurs numéros (ex. 2 5) ou --all pour tous.
`foxpin screenshot 22222222-2222-4222-8222-222222222222 {numeroRepere}` · 📷 [#2], [#3] · `--full` pour [#3]
`foxpin timeline 22222222-2222-4222-8222-222222222222` · Parcours utilisateur, clics et navigation pendant la prise
