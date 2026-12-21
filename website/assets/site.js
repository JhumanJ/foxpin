const find = query => document.querySelector(query)
const all = query => document.querySelectorAll(query)
const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)')

const menus = all('header details')
function closeMenus(except) {
  for (const menu of menus) if (menu !== except) menu.open = false
}

document.addEventListener('click', event => {
  closeMenus(event.target.closest('header summary')?.closest('details'))
})
document.addEventListener('focusin', event => {
  closeMenus(event.target.closest('header details'))
})
document.addEventListener('keydown', event => {
  if (event.key !== 'Escape') return
  const menu = find('header details[open]')
  if (menu) {
    menu.open = false
    menu.querySelector('summary').focus()
  }
})

// A static host serves directory indexes. Finder needs the actual file name.
function languageLinks() {
  for (const link of all('.picker a')) {
    const url = new URL(link.href)
    if (location.protocol === 'file:' && url.pathname.endsWith('/')) url.pathname += 'index.html'
    url.hash = location.hash
    link.href = url.href
  }
}
languageLinks()
window.addEventListener('hashchange', languageLinks)

// On a phone, closing the previous example can shift the next heading above the viewport.
for (const choice of all('input[name="topic"]')) {
  choice.addEventListener('click', () => {
    if (!window.matchMedia('(max-width: 760px)').matches) return
    const topic = choice.closest('.topic')
    const bounds = topic.getBoundingClientRect()
    if (bounds.top < 0 || bounds.bottom > innerHeight) {
      topic.scrollIntoView({block: bounds.height > innerHeight ? 'start' : 'nearest'})
    }
  })
}

const demo = find('#demo')
const promptDialog = find('#prompt')
const copy = find('#copy')
function showCopied(success) {
  copy.firstElementChild.hidden = success
  copy.lastElementChild.hidden = !success
}
function selectPin(number) {
  for (const button of all('[data-pin]')) {
    button.setAttribute('aria-pressed', String(button.dataset.pin === number))
  }
  for (const item of all('[data-quote], [data-prompt]')) {
    item.hidden = (item.dataset.quote || item.dataset.prompt) !== number
  }
  showCopied(false)
  find('.manual').hidden = true
}
for (const pin of all('[data-pin]')) {
  pin.addEventListener('click', () => {
    selectPin(pin.dataset.pin)
  })
}
function nextPin() {
  const current = Number(find('.target[aria-pressed=true]').dataset.pin)
  selectPin(String(current % all('.target').length + 1))
}
find('.switch').addEventListener('click', nextPin)
find('#try').addEventListener('click', () => {
  demo.classList.add('trying')
  find('.switch').hidden = false
  selectPin('1')
  demo.scrollIntoView({ behavior: reducedMotion.matches ? 'instant' : 'smooth', block: 'center' })
  demo.focus({preventScroll: true})
  restartDemo()
})

for (const dialog of all('dialog')) {
  dialog.addEventListener('click', event => {
    if (event.target === dialog) dialog.close()
  })
}
find('#prompt-button').addEventListener('click', () => {
  showCopied(false)
  find('.manual').hidden = true
  promptDialog.showModal()
})
copy.addEventListener('click', async () => {
  const block = find('[data-prompt]:not([hidden])')
  try {
    await navigator.clipboard.writeText(block.textContent)
    showCopied(true)
  } catch {
    const range = document.createRange()
    range.selectNodeContents(block)
    window.getSelection().removeAllRanges()
    window.getSelection().addRange(range)
    find('.manual').hidden = false
  }
})


// Let every item have a full reading interval after returning to the section.
// Direct choices stay put until the visitor explicitly restarts the slideshow.
function slideshow(root, delay, advance) {
  const toggle = root.querySelector('.playback')
  const live = root.querySelector('[aria-live]')
  let enabled = !reducedMotion.matches
  let visible = false
  let hovering = false
  let timer

  function update() {
    const focused = root.contains(document.activeElement) && ![root, toggle].includes(document.activeElement)
    const run = enabled && visible && !document.hidden && !hovering && !focused && !find('dialog[open]')
    if (run && !timer) timer = setInterval(advance, delay)
    if (!run && timer) {
      clearInterval(timer)
      timer = undefined
    }
    toggle.dataset.running = String(run)
    toggle.dataset.enabled = String(enabled)
    toggle.title = enabled ? toggle.dataset.pause : toggle.dataset.resume
    toggle.setAttribute('aria-label', toggle.title)
    if (live) live.setAttribute('aria-live', run ? 'off' : 'polite')
  }

  function stop() {
    enabled = false
    update()
  }

  toggle.style.setProperty('--interval', delay + 'ms')
  toggle.hidden = false
  toggle.addEventListener('click', () => {
    hovering = false
    enabled = !enabled
    toggle.focus({preventScroll: true})
    update()
  })
  // Only pause over text or controls, not the surrounding artwork.
  root.addEventListener('pointermove', event => {
    if (event.pointerType !== 'mouse') return
    const overContent = !toggle.contains(event.target) &&
      !!event.target.closest('button, label, .speech, .topic-content p, .snippet')
    if (hovering !== overContent) {
      hovering = overContent
      update()
    }
  })
  root.addEventListener('pointerleave', () => {
    hovering = false
    update()
  })
  root.addEventListener('focusin', update)
  root.addEventListener('focusout', () => queueMicrotask(update))
  root.addEventListener('click', event => {
    if (!toggle.contains(event.target) && event.target.closest('button, input, label')) stop()
  }, true)
  root.addEventListener('change', stop)
  document.addEventListener('visibilitychange', update)
  reducedMotion.addEventListener('change', () => {
    if (reducedMotion.matches) stop()
  })
  for (const dialog of all('dialog')) {
    new MutationObserver(update).observe(dialog, { attributes: true, attributeFilter: ['open'] })
  }
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting
    update()
  }).observe(root)
  update()

  // “Try the demo” starts a fresh interval even after a manual pin choice.
  return function restart() {
    stop()
    hovering = false
    enabled = !reducedMotion.matches
    update()
  }
}

const explorer = find('.explorer')
const topics = [...all('input[name="topic"]')]
// Reserve the height of the longest example without moving the visitor's scroll position.
const panels = [...all('.topic-content')]
const measure = new ResizeObserver(() => {
  explorer.style.setProperty('--panel-height', Math.max(...panels.map(panel => panel.offsetHeight)) + 'px')
})
panels.forEach(panel => measure.observe(panel))

const restartDemo = slideshow(demo, 3200, nextPin)
slideshow(explorer, 5000, () => {
  const current = topics.findIndex(topic => topic.checked)
  // No synthetic click: only a manual selection should scroll on phones.
  topics[(current + 1) % topics.length].checked = true
})
