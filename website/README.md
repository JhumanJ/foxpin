# Foxpin website

The landing page is a static site. It ships its own images, fonts and JavaScript. The demo uses three fictional product controls and sample prompts. It never requests microphone or screen permission. The copy button writes to the clipboard only when pressed.

The `#context` section illustrates five kinds of context with synthetic examples. The first three use the store demo. The Mac accessibility example uses Finder, and the last example shows a local timeline. The switch between Vue and React illustrates different source locations for the same button. No live app data is accessed. The examples distinguish the copied text from details available through the CLI on the same Mac.

Both slideshows start automatically as soon as they enter the viewport. The three pins rotate every 3.2 seconds and the five context examples every 5 seconds. Each has its own pause and resume control. Hovering over text or controls, focusing the content, hiding the page or opening a dialog suspends playback. Selecting an example stops its slideshow until the visitor restarts it. “Try the demo” restarts the pins from the beginning. With reduced motion enabled, both slideshows wait for explicit playback.

## Local preview

From the repository root, use Node.js 20 or later to build the site.

```sh
cd website
npm run build
```

Open `dist/index.html` in a browser. The generator needs no dependencies or Mac app build. Without an installer the download buttons are disabled.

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

The suite checks all languages against the native catalogue, the header, five context panels and footer at sixteen viewport sizes per language, autoplay timing, pause and resume, selecting and copying each sample, keyboard dismissal, FAQ, static-host routing, alternate links and the manual copy fallback. It runs automated accessibility checks with axe. A local download is compared with the source disk image.

## Public build

Before the first release, run `FOXPIN_SITE_URL=https://getfoxpin.com node build.mjs`. With no release URL configured, the page labels the Mac installer as pending. The download buttons remain visible and disabled until a DMG is available. The GitHub icon in the header links to the repository. Public builds ignore `FOXPIN_DMG` and remove any previous local `dist/Foxpin.dmg`.

Once the latest public GitHub release includes an asset named `Foxpin.dmg`, enable one-click downloads. Keep that exact filename on each new release so the same link stays current.

```sh
FOXPIN_SITE_URL=https://getfoxpin.com \
FOXPIN_DOWNLOAD_URL=https://github.com/JhumanJ/foxpin/releases/latest/download/Foxpin.dmg \
node build.mjs
```

Both public builds include canonical URLs. The build does not distribute, sign or notarize a Mac application. Host the contents of `dist/` on a static host serving `index.html` in each directory with the usual trailing-slash redirect. No rewrite to the English page is required.

## Assets

The icon comes from Foxpin's approved app artwork. The alpine background and headphone product image were generated specifically for the demo. Local copies of DM Sans and Instrument Serif are distributed under their respective SIL Open Font Licenses in `assets/`.

## Hosting

Deploy the Dockerfile with `website/` as its build context and port 80 behind the HTTPS proxy. Serve `getfoxpin.com` and redirect `www` to the apex. Nginx serves the ten static routes and returns 404 for unknown paths.

The image contains two static variants built from the same commit, with and without download links. On startup the container checks the public release URL using HEAD, following HTTPS redirects. Once available, the DMG downloads directly from the header, hero or footer call to action without a dialog. The container retries every 30 minutes until the first success, then switches the site atomically and stops checking. Later releases use the same URL immediately. There is no client-side API call or release token. See [the release guide](../docs/releases.md).
