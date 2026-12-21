import { icon, playback } from './icons.mjs'

const badge = number => `<span class="example-number">#${number}</span>`

function cropExample(t) {
  return `<div class="snippet crop-shot">
    <div class="shot-body">
      <div class="shot-photo"></div>
      <div class="shot-info">
        <b>$349</b>
        <div class="shot-colors"><i></i><i></i><i></i></div>
        <div class="shot-button">${icon('bag')}${t.buy}<span>1</span></div>
      </div>
    </div>
    <div class="shot-caption">${icon('crop')} ${t.context.crop} <code>1.png</code></div>
  </div>`
}

function componentExample(t) {
  const c = t.context
  return `<div class="snippet">
    <div class="snippet-header">${badge(1)} ${t.buy}</div>
    <div class="stack-switch" role="group" aria-label="${c.framework[0]}">
      <input class="sr-control" type="radio" name="stack" id="vue" checked><label for="vue">Vue</label>
      <input class="sr-control" type="radio" name="stack" id="react"><label for="react">React</label>
      ${['vue', 'tsx'].map(ext => `<div class="source-files files-${ext}">
        <code>ProductPage <span>›</span> <b>BuyButton</b></code>
        <dl>
          <dt>${c.usage}</dt><dd><code>pages/ProductPage.${ext}<b>:42</b></code></dd>
          <dt>${c.definition}</dt><dd><code>components/BuyButton.${ext}</code></dd>
        </dl>
      </div>`).join('')}
    </div>
  </div>`
}

function webExample(t) {
  return `<div class="snippet">
    <div class="snippet-header">${badge(1)} ${t.buy}</div>
    <code class="selector">[data-testid=<b>"add-to-bag"</b>]</code>
    <dl class="facts">
      <dt>width × height</dt><dd>224 × 44 px</dd>
      <dt>background-color</dt><dd><i></i>#191918</dd>
      <dt>border-radius</dt><dd>9px</dd>
      <dt>font-size</dt><dd>16px</dd>
    </dl>
  </div>`
}

function macExample(c) {
  return `<div class="snippet">
    <div class="snippet-header">${badge(4)} Finder <span class="mac-control">${icon('share')}</span></div>
    <dl class="facts ax">
      <dt>${c.role}</dt><dd>AXButton</dd>
      <dt>${c.label}</dt><dd>${c.share}</dd>
      <dt>${c.parent}</dt><dd>AXToolbar</dd>
    </dl>
  </div>`
}

function timelineExample(t) {
  const c = t.context
  const events = [
    ['00:01', c.actions[0]], ['00:03', c.actions[1]], ['00:05', t.buy, 1],
    ['00:06', t.color, 2], ['00:08', 'Studio H1', 3], ['00:09', c.actions[2]], ['00:11', c.share, 4]
  ]
  return `<ol class="snippet action-trace">
    ${events.map(([time, text, n]) => `<li><code>${time}</code>${n ? badge(n) : ''}${text}</li>`).join('')}
  </ol>`
}

export function contextSection(t) {
  const c = t.context
  const examples = [
    ['image', 'crop', cropExample(t)],
    ['framework', 'layers', componentExample(t)],
    ['web', 'code', webExample(t)],
    ['mac', 'person', macExample(c)],
    ['timeline', 'clock', timelineExample(t)]
  ]
  return `<section class="wrap" id="context" aria-labelledby="context-heading">
    <div class="eyebrow">${c.nav}</div>
    <h2 id="context-heading">${c.title}</h2>
    <p class="context-intro">${c.intro}</p>
    <div class="explorer" role="group" aria-labelledby="context-heading">
      ${playback(t)}
      ${examples.map(([key, symbol, sample], i) => `<div class="topic">
        <input type="radio" class="sr-control" name="topic" id="topic-${key}" aria-controls="panel-${key}" aria-describedby="hint-${key}" ${i === 0 ? 'checked' : ''}>
        <label for="topic-${key}">${icon(symbol)}${c[key][0]}${icon('arrow')}</label>
        <div class="topic-body" id="panel-${key}">
          <div class="topic-content">
            <p id="hint-${key}">${c[key][1]}</p>
            <div class="sample-stage">${sample}</div>
          </div>
        </div>
      </div>`).join('')}
    </div>
  </section>`
}
