# Example feedback

This is the text Foxpin copied for the [example session](screens/history-en.png). The four markers refer to a Vue button, a destination area, a reference website and a Finder control. The commands at the end refer to the demo archive on the recording Mac.

````md
Move this button [#1] down to the empty space. [#2] Match the style of this one. [#3] On hover, show a tooltip like this. [#4]

## Markers
- [#1] · localhost:3000/forms/:id/edit · button « Publish » · icon path · `[data-testid="publish"]` (unique)
  FormEditor > PublishActions > BaseButton · `components/editor/PublishActions.vue:42:7` (observed usage) · `components/ui/BaseButton.vue` (definition) · x=680 y=150 · 112×36 px · radius 8px
- [#2] · same page as #1 · region x=608 y=244 · 284×72 px CSS
- [#3] · example.org/pricing · button « Start free »
  x=490 y=700 · 124×40 px · radius 10px · weight 600
- [#4] · Finder · AXButton « Share »

**Foxpin CLI · Optional additional context**
`foxpin inspect 70c45c31-3ecd-49e1-9af0-b44e139783f8 {numeroRepere}`
Combinable filters · `--components` sources · `--dom` structure · `--css` styles · `--ax` accessibility
Replace {numeroRepere} with the marker number (e.g. 2 for #2). inspect accepts multiple numbers (e.g. 2 5) or --all for all markers.
`foxpin screenshot 70c45c31-3ecd-49e1-9af0-b44e139783f8 {numeroRepere}` · 📷 [#2], [#4]
````
