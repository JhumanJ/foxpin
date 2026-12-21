Ce bouton-là [#1] je veux le descendre ici. [#2] Et pour le style, inspire-toi de ça. [#3] Au survol, j’aimerais le même genre de tooltip qu’ici. [#4]

## Repères
- [#1] · localhost:3000/forms/:id/edit · bouton « Publier » · icône path · `[data-testid="publish"]` (unique)
  FormEditor > PublishActions > BaseButton · `components/editor/PublishActions.vue:42:7` (usage observé) · `components/ui/BaseButton.vue` (définition) · x=680 y=150 · 112×36 px · rayon 8px
- [#2] · même page que #1 · zone x=608 y=244 · 284×72 px CSS
- [#3] · example.org/pricing · bouton « Start free »
  x=490 y=700 · 124×40 px · rayon 10px · graisse 600
- [#4] · Finder · AXButton « Partager »

**Foxpin CLI · Contexte supplémentaire facultatif**
`foxpin inspect 70c45c31-3ecd-49e1-9af0-b44e139783f8 {numeroRepere}`
Filtres combinables · `--components` sources · `--dom` structure · `--css` styles · `--ax` accessibilité
Remplace {numeroRepere} par le numéro souhaité (ex. 2 pour #2). inspect accepte plusieurs numéros (ex. 2 5) ou --all pour tous.
`foxpin screenshot 70c45c31-3ecd-49e1-9af0-b44e139783f8 {numeroRepere}` · 📷 [#2], [#4]
