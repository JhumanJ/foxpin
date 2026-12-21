# Foxpin website

The landing page is a static site. It ships its own images, fonts and JavaScript. The demo uses three fictional product controls and sample prompts. It never requests microphone or screen permission. The copy button writes to the clipboard only when pressed.

The `#context` section illustrates five kinds of context with synthetic examples. The first three use the store demo. The Mac accessibility example uses Finder, and the last example shows a local timeline. The switch between Vue and React illustrates different source locations for the same button. No live app data is accessed. The examples distinguish the copied text from details available through the CLI on the same Mac.

The three pins rotate every four seconds and the five context examples every six seconds while in view. Each slideshow has its own pause and resume control. Hovering, focusing the content, hiding the page or opening a dialog suspends playback. Selecting an example stops its slideshow until the visitor restarts it. Reduced motion starts both slideshows paused.

## Local preview

From the repository root, use Node.js 20 or later to build the site.

```sh
cd website
npm run build
```

Open `dist/index.html` in a browser. The generator needs no dependencies or Mac app build. On a fresh clone the main buttons link to the [build instructions](https://github.com/JhumanJ/foxpin#build-from-source).

If `../build/Foxpin.dmg` exists, the generator copies it into `dist/` and enables local downloads with a testing notice. Set `FOXPIN_DMG` to use another local disk image. Previews carry a `noindex` directive. **Keep this directory private when it contains a development build.**

## Locales

| Address | Language | HTML language |
| --- | --- | --- |
| `/` | English | `en` |
| `/fr/` | Français | `fr` |
| `/es/` | Español | `es` |
| `/de/` | Deutsch | `de` |
| `/it/` | Italiano | `it` |
| `/pt/` | Português (Brasil) | `pt-BR` |
| `/zh/` | 简体中文 | `zh-Hans` |
| `/ja/` | 日本語 | `ja` |
| `/ko/` | 한국어 | `ko` |
| `/ru/` | Русский | `ru` |

English is always served at the root, regardless of browser settings. Each translation has its own HTML, title, description and alternate links. The language switcher retains section fragments and resolves direct file links in local previews. Edit `locales/*.json`. The build verifies keys, arrays and placeholders against English.

## Checking changes

Run `npm ci`, then `npm test`. The test runner launches an isolated headless Chrome session. It uses the Mac Chrome application if available, or Playwright Chromium installed with `npx playwright-core install chromium`. Set `FOXPIN_CHROMIUM` for another executable.

The suite checks all languages against the native catalogue, the five context panels and the footer at eleven viewport sizes per language, autoplay timing, pause and resume, selecting and copying each sample, keyboard dismissal, FAQ, static-host routing, alternate links and the manual copy fallback. It runs automated accessibility checks with axe. A local download is compared with the source disk image.

## Public build

Supply both HTTPS environment variables using the real public site address and the public release disk image URL. The example uses reserved test domains.

```sh
FOXPIN_SITE_URL=https://foxpin.example \
FOXPIN_DOWNLOAD_URL=https://downloads.example/Foxpin.dmg \
node build.mjs
```

This removes the local DMG from the generated site, uses the supplied release link and adds canonical URLs. The build does not distribute, sign or notarize a Mac application. Host the contents of `dist/` on a static host serving `index.html` in each directory with the usual trailing-slash redirect. No rewrite to the English page is required.

## Assets

The icon comes from Foxpin's approved app artwork. The alpine background and headphone product image were generated specifically for the demo. Local copies of DM Sans and Instrument Serif are distributed under their respective SIL Open Font Licenses in `assets/`.
