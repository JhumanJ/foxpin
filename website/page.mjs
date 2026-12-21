import { contextSection } from './context.mjs'
import { icon, playback } from './icons.mjs'

const escape = s => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;')
const keys = { record: '⌃ ⌥ R', option: '⌥', paste: '⌘ V' }
const repository = 'https://github.com/JhumanJ/foxpin'

function demo(t, root) {
  const pointer = n => `<span class="pin-badge" data-badge="${n}" aria-hidden="true"></span>${icon('cursor', 'pointer')}`
  const pin = n => `type="button" class="target target-${n}" data-pin="${n}" aria-pressed="${n === 1}" aria-label="${[t.buy, t.color, 'Studio H1'][n-1]} · ${t.pin.replace('{n}', n)}"`
  const waveform = [4,10,7,17,12,23,11,6,12,16,24,17,10,5,14,9,22,18,8,12,6,11,5]
  return `
  <section class="demo" id="demo" aria-label="${t.demo}" aria-describedby="hint" tabindex="-1">
    <div class="browser">
      <div class="toolbar" aria-hidden="true">
        <span class="lights"><i></i><i></i><i></i></span>
        ${icon('nav','arrows')}
        <div class="address">${icon('lock')} forma.audio ${icon('reload')}</div>
        ${icon('share')}${icon('plus')}
      </div>
      <div class="store">
        <img class="product" src="${root}assets/studio.webp" alt="" width="760" height="760" fetchpriority="high">
        <div class="details">
          <div class="forma" aria-hidden="true"><i></i>forma</div>
          <button ${pin(3)}>Studio H1${pointer(3)}</button>
          <div class="subtitle">${t.product}</div>
          <div class="price">$349</div>
          <button ${pin(2)}>
            <span class="swatch"></span><span class="swatch"></span><span class="swatch"></span>${pointer(2)}
          </button>
          <button ${pin(1)}>${icon('bag')}${t.buy}${pointer(1)}</button>
        </div>
      </div>
    </div>
    <div class="recorder">
      <button type="button" class="switch" id="hint" hidden>${t.switch}${icon('arrow')}</button>
      <div class="pill">
        <span class="mic">${icon('mic')}</span>
        <span class="wave">${waveform.map((h, i) => `<i style="--h:${h}px;--delay:-${i * 73}ms"></i>`).join('')}</span>
        <span aria-hidden="true">0:08</span>${playback(t)}
      </div>
      <div class="speech">
        <div class="quote" aria-live="off" aria-atomic="true">${t.quotes.map((q,i) =>
          `<p data-quote="${i+1}" ${i ? 'hidden' : ''}>${q.replace('[#' + (i+1) + ']', `<strong>#${i+1}</strong>`)}</p>`
        ).join('')}</div>
        <div class="speech-actions">
          <div class="pin-switch" role="group" aria-label="${t.switch}">
            ${[1,2,3].map(n=> `<button type="button" data-pin="${n}" aria-label="${t.pin.replace('{n}',n)}" aria-pressed="${n===1}">${n}</button>`).join('')}
          </div>
          <button type="button" id="prompt-button" aria-haspopup="dialog">${t.preview}${icon('arrow')}</button>
        </div>
      </div>
    </div>
  </section>`
}

function promptDialog(t) {
  const contexts = [
    [t.buy, '[data-testid="add-to-bag"]', 'BuyButton', 'background: #191918'],
    [t.color, '[data-color="orange"]', 'Swatches', 'background: #ef6525'],
    ['Studio H1', 'h1', 'ProductTitle', 'font-size: 40px']
  ]
  return `<dialog id="prompt" aria-labelledby="prompt-label">
    <form method="dialog">
      <button class="close" aria-label="${t.close}">${icon('close')}</button>
      <small>${t.example}</small>
      <h2 id="prompt-label">${t.result}</h2>
      ${contexts.map(([label, selector, component, css], i) => {
        const sample = `${t.quotes[i]}

## ${t.pins}
- [#${i+1}] · forma.audio/studio-h1 · ${t.roles[i]} “${label}” · \`${selector}\`
  ProductPage > ${component} · \`components/${component}.vue\` · ${css}`
        return `<pre tabindex="0" data-prompt="${i+1}" ${i ? 'hidden' : ''}>${escape(sample)}</pre>`
      }).join('')}
      <p class="manual" hidden role="status">${t.manual}</p>
      <div class="dialog-actions">
        <button class="button secondary">${t.back}</button>
        <button type="button" id="copy" class="button primary" aria-live="polite">
          <span>${icon('copy')}${t.copy}</span><span hidden>${icon('check')}${t.copied}</span>
        </button>
      </div>
    </form>
  </dialog>`
}

export function page({ t, language, languages, origin, download, localInstall }) {
  const root = language.dir ? '../' : './'
  const asset = root + 'assets/'
  const url = dir => escape((origin ? origin + '/' : root) + dir)
  const logo = `<a class="brand" href="#top"><img src="${asset}foxpin.webp" width="48" height="48" alt="">Foxpin</a>`
  const downloadButton = (short = false) => {
    const label = icon('apple') + (short ? t.download : t.downloadMac)
    if (download) return `<a class="button primary download" download="Foxpin.dmg" href="${escape(download)}">${label}</a>`
    if (localInstall) return `<button type="button" aria-haspopup="dialog" class="button primary download" data-install>${label}</button>`
    return `<a class="button primary" href="${repository}#build-from-source" target="_blank" rel="noopener noreferrer">${icon('github')}${short ? 'GitHub' : t.viewCode}</a>`
  }
  const availability = `<small class="availability">
    <a class="source-link" href="${repository}" target="_blank" rel="noopener noreferrer" aria-label="${t.openSource} · GitHub">
      ${icon('github')}<span>${t.openSource}</span>
    </a>
    <span class="requirements">${t.requirements}</span>
  </small>`
  const nav = `<a href="#how">${t.how}</a><a href="#context">${t.context.nav}</a><a href="#privacy">${t.privacy}</a><a href="#faq">${t.faq}</a>`
  const languageLinks = languages.map(l => `<a href="${root}${l.dir}" lang="${l.tag}" hreflang="${l.tag}" ${l.id === language.id ? 'aria-current="page"' : ''}>${l.name}${l.id === language.id ? icon('check') : ''}</a>`).join('')
  return `<!doctype html>
<html lang="${language.tag}">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${t.title}</title>
  <meta name="description" content="${escape(t.description)}">
  <meta name="theme-color" content="#f5fbff">
  <meta property="og:title" content="${escape(t.title)}">
  <meta property="og:description" content="${escape(t.description)}">
  <meta property="og:type" content="website">
  ${origin ? `<link rel="canonical" href="${url(language.dir)}">
  <meta property="og:url" content="${url(language.dir)}">
  <meta property="og:image" content="${url('assets/alpine.webp')}">` : '<meta name="robots" content="noindex">'}
  ${languages.map(l=> `<link rel="alternate" hreflang="${l.tag}" href="${url(l.dir)}">`).join('\n  ')}
  <link rel="alternate" hreflang="x-default" href="${url('')}">
  <link rel="icon" href="${asset}foxpin.webp">
  <link rel="preload" as="image" href="${asset}alpine.webp">
  <link rel="stylesheet" href="${asset}site.css">
  <script defer src="${asset}site.js"></script>
</head>
<body>
  <main>
    <div class="landscape" id="top">
      <header>
        ${logo}
        <nav class="links" aria-label="${t.menu}">${nav}</nav>
        <div class="tools">
          <details class="picker">
            <summary aria-label="${language.id.toUpperCase()} · ${t.language}" title="${t.language}">${icon('globe')}${language.id.toUpperCase()}${icon('down')}</summary>
            <div class="dropdown">${languageLinks}</div>
          </details>
          ${downloadButton(true)}
          <details class="mobile">
            <summary aria-label="${t.menu}">${icon('menu')}</summary>
            <nav class="dropdown" aria-label="${t.menu}">${nav}</nav>
          </details>
        </div>
      </header>
      <div class="intro">
        <h1><span>${t.hero[0]} ${t.hero[1]}</span> <em>${t.hero[2]}<svg aria-hidden="true" viewBox="0 0 220 22" preserveAspectRatio="none"><path d="M3 16C44 5 146 -3 215 9C233 14 199 12 183 12C135 9 74 13 6 21C0 22 -2 18 3 16Z"/></svg></em></h1>
        <p>${t.intro}</p>
        <div class="actions">
          ${downloadButton()}
          <button type="button" id="try" class="button secondary">${icon('play')}${t.try}</button>
        </div>
        ${availability}
      </div>
      ${demo(t, root)}
    </div>
    <section id="how" class="wrap">
      <div class="eyebrow">${t.how}</div>
      <h2>${t.howTitle}</h2>
      <ol class="steps">
        ${t.steps.map(([title, detail], i) => `<li>
          <div class="step-icon">${icon(['mic', 'cursor', 'command'][i])}<span>${i+1}</span></div>
          <h3>${title}</h3>
          <p>${detail.replace(/\{(record|option|paste)\}/g, (_, key) => '<kbd>' + keys[key] + '</kbd>')}</p>
        </li>`).join('')}
      </ol>
    </section>
    ${contextSection(t)}
    <section class="feature wrap" id="privacy">
      <div class="privacy-art" aria-hidden="true">
        <div class="rings"></div><img src="${asset}foxpin.webp" alt="" loading="lazy" width="126" height="126"><span>${icon('lock')}</span>
      </div>
      <div><div class="eyebrow">${t.privacy}</div><h2>${t.privacyTitle}</h2><p>${t.privacyCopy}</p></div>
    </section>
    <section class="wrap" id="open-source" aria-labelledby="source-title">
      <div>
        <h2 id="source-title">${t.openSource}</h2>
        <p>${t.sourceCopy.replace('MIT', `<a href="${repository}/blob/main/LICENSE" target="_blank" rel="noopener noreferrer">MIT</a>`)}</p>
      </div>
      <div class="source-actions">
        <a class="button primary" href="${repository}" target="_blank" rel="noopener noreferrer">${icon('github')}<span>${t.viewCode}</span></a>
        <a class="contribute" href="${repository}/blob/main/CONTRIBUTING.md" target="_blank" rel="noopener noreferrer"><span>${t.contribute}</span>${icon('arrow')}</a>
      </div>
    </section>
    <section class="wrap" id="faq">
      <h2>${t.faqTitle}</h2>
      <div>${t.questions.map(([q,a]) => `<details><summary>${q}${icon('plus')}</summary><p>${a}</p></details>`).join('')}</div>
    </section>
    <div class="outro">
      <h2>${t.final}</h2>
      ${downloadButton()}
      ${availability}
    </div>
  </main>
  <footer id="footer" class="wrap">
    <div class="footer-project">
      ${logo}
      <a class="repo-link" href="${repository}" target="_blank" rel="noopener noreferrer">${icon('github')}<span>GitHub</span></a>
    </div>
    <nav>${nav}</nav>
    <a class="creator" lang="en" href="https://x.com/jhumanj" target="_blank" rel="noopener noreferrer" aria-label="Made by jhumanj on X">
      <span>Made by <strong>jhumanj</strong></span>${icon('x')}
    </a>
    <a class="back-top" href="#top" title="${t.top}"><span>${t.top}</span>${icon('up')}</a>
  </footer>
  ${promptDialog(t)}
  ${localInstall ? `<dialog id="install" aria-labelledby="install-label">
    <form method="dialog">
      <button class="close" aria-label="${t.close}">${icon('close')}</button>
      <img src="${asset}foxpin.webp" alt="" width="80" height="80">
      <h2 id="install-label">${t.install}</h2>
      <small>${t.requirements}</small>
      <p>${t.installHelp}</p>
      <aside>${t.localBuild}</aside>
      <a class="button primary" download="Foxpin.dmg" href="${root}Foxpin.dmg">${icon('download')}${t.save}</a>
    </form>
  </dialog>` : ''}
</body>
</html>`
}
