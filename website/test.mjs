import { strict as assert } from 'node:assert'
import { existsSync, readFileSync, readdirSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { chromium } from 'playwright-core'

const dist = new URL('./dist/', import.meta.url)
const languages = readdirSync('locales').map(file => file.slice(0, -5))
const tags = { pt: 'pt-BR', zh: 'zh-Hans' }
const pageUrl = lang => new URL((lang === 'en' ? '' : lang + '/') + 'index.html', dist).href

// Intercept all requests before the network to exercise directory URLs and the
// manual copy fallback on a separate origin, without starting a local server.
async function testHostedRoutes(browser) {
  const page = await browser.newPage({ reducedMotion: 'reduce' })
  const host = new URL('https://foxpin.example/')
  const failures = []
  page.on('pageerror', error => failures.push(error.message))
  await page.route('**/*', route => {
    const url = new URL(route.request().url())
    const file = new URL(url.pathname.slice(1) + (url.pathname.endsWith('/') ? 'index.html' : ''), dist)
    if (url.origin !== host.origin || !file.href.startsWith(dist.href) || !existsSync(file)) {
      failures.push(url.href)
      return route.abort()
    }
    return route.fulfill({ path: fileURLToPath(file) })
  })
  await page.addInitScript(() => Object.defineProperty(navigator, 'clipboard', {value: undefined}))
  await page.goto(host.href)
  assert.equal(await page.locator('html').getAttribute('lang'), 'en')
  for (const id of languages) {
    const lang = tags[id] || id
    const path = id === 'en' ? '' : id + '/'
    await page.click('.picker summary')
    await page.click(`.picker a[lang="${lang}"]`)
    await page.waitForURL(host.href + path)
    assert.equal(await page.locator('html').getAttribute('lang'), lang)
    const alternates = await page.locator('link[rel="alternate"]').evaluateAll(links => links.map(link => link.href))
    const prefix = process.env.FOXPIN_SITE_URL?.replace(/\/+$/, '') + '/'
    const base = process.env.FOXPIN_SITE_URL ? prefix : host.href
    for (const langId of languages) assert.ok(alternates.includes(base + (langId === 'en' ? '' : langId + '/')))
    if (process.env.FOXPIN_SITE_URL) {
      assert.equal(await page.locator('meta[name=robots][content=noindex]').count(), 0)
      assert.equal(await page.locator('link[rel="canonical"]').getAttribute('href'), base + path)
    }
  }
  if (process.env.FOXPIN_DOWNLOAD_URL) {
    // Simulate the attachment without contacting GitHub.
    await page.route(new URL(process.env.FOXPIN_DOWNLOAD_URL).href, route => route.fulfill({
      headers: { 'Content-Disposition': 'attachment; filename="Foxpin.dmg"' },
      contentType: 'application/octet-stream', body: 'download fixture'
    }))
    const before = page.url()
    for (const selector of ['header .download', '.intro .download', '.outro .download']) {
      const [saved] = await Promise.all([
        page.waitForEvent('download', { timeout: 5000 }),
        page.click(selector)
      ])
      assert.equal(saved.suggestedFilename(), 'Foxpin.dmg')
      assert.equal(readFileSync(await saved.path(), 'utf8'), 'download fixture')
      assert.equal(page.url(), before)
    }
  }
  await page.click('.pin-switch [data-pin="3"]')
  await page.click('#prompt-button')
  await page.click('#copy')
  assert.ok(await page.isVisible('.manual'))
  assert.ok((await page.evaluate(() => getSelection().toString())).includes('ProductTitle.vue'))
  assert.deepEqual(failures, [])
  await page.close()
}


// Exercise each illustration at every breakpoint. This is separate from the
// interaction checks so measuring elements does not move keyboard focus.
async function checkContextLayout(page, locale, width) {
  const issues = await page.locator('#context').evaluate(section => {
    const bad = []
    const choices = section.querySelectorAll('input[name=topic]')
    const stack = section.querySelectorAll('input[name=stack]')
    for (const choice of choices) {
      choice.checked = true
      const panel = document.getElementById(choice.getAttribute('aria-controls'))
      const stage = panel.querySelector('.sample-stage').getBoundingClientRect()
      const card = panel.querySelector('.snippet').getBoundingClientRect()
      const body = panel.querySelector('p').getBoundingClientRect()
      if (stage.width === 0 || card.width === 0 || card.left < stage.left || card.right > stage.right ||
          card.top < stage.top || card.bottom > stage.bottom || document.documentElement.scrollWidth > innerWidth) {
        bad.push(choice.id + ' overflows')
      }
      if (stage.left < body.right && stage.top < body.bottom && stage.bottom > body.top) bad.push(choice.id + ' covers text')
      if (choice.id === 'topic-framework') {
        for (const option of stack) {
          option.checked = true
          const files = panel.querySelector(option.id === 'react' ? '.files-tsx' : '.files-vue')
          if (!files.offsetWidth || files.scrollWidth > files.clientWidth + 1) bad.push(option.id)
        }
        stack[0].checked = true
      }
    }
    choices[0].checked = true
    return bad
  })
  assert.deepEqual(issues, [], `${locale} context at ${width}px: ${issues.join(', ')}`)
}

async function checkContextControls(page, t) {
  await page.click('.links [href="#context"]')
  await page.waitForURL(/#context$/)
  assert.equal(await page.locator('#context-heading').textContent(), t.context.title)
  const sample = page.locator('.sample-stage:visible')
  assert.equal(await sample.count(), 1)
  assert.ok((await sample.textContent()).includes('1.png'))
  await page.locator('#topic-image').focus()
  await page.keyboard.press('ArrowDown')
  assert.ok(await page.isVisible('.files-vue'))
  await page.click('label[for=react]')
  assert.ok((await sample.innerText()).includes('BuyButton.tsx'))
  assert.ok(!await page.isVisible('.files-vue'))
  for (const [id, match] of [['web', 'add-to-bag'], ['mac', 'AXButton'], ['timeline', t.context.actions[2]]]) {
    await page.click(`label[for=topic-${id}]`)
    assert.equal(await sample.count(), 1)
    assert.ok((await sample.innerText()).includes(match))
  }
}


async function checkSlideshows(browser) {
  const pinDelay = 3200
  const topicDelay = 5000
  const page = await browser.newPage({ viewport: { width: 1512, height: 500 }, reducedMotion: 'no-preference' })
  page.setDefaultTimeout(3000)
  const { clock } = page
  await clock.install({ time: new Date('2026-01-01T10:00:00Z') })
  await clock.pauseAt(new Date('2026-01-01T10:00:01Z'))
  await page.goto(pageUrl('fr'))
  const playing = region => page.waitForSelector(region + ' .playback[data-running=true]')
  const expectPin = async n => {
    assert.ok(await page.isVisible('[data-quote="' + n + '"]'))
    assert.equal(await page.locator('.target[aria-pressed=true]').getAttribute('data-pin'), String(n))
    assert.equal(await page.locator('[data-prompt]:not([hidden])').getAttribute('data-prompt'), String(n))
  }
  // Start without a click even when only the top of the demo fits on screen.
  await page.evaluate(() => document.fonts.ready)
  const bounds = await page.locator('#demo').boundingBox()
  assert.ok(bounds.y < 500 && bounds.y + bounds.height * 0.45 > 500)
  await playing('#demo')
  assert.equal(await page.locator('#context .playback').getAttribute('data-running'), 'false')
  await clock.runFor(pinDelay - 1)
  await expectPin(1)
  await clock.runFor(1)
  await expectPin(2)
  await page.setViewportSize({ width: 1512, height: 861 })
  await page.hover('.speech')
  await clock.runFor(pinDelay + 100)
  await expectPin(2)
  await page.hover('.product')
  await clock.runFor(pinDelay)
  await expectPin(3)
  await clock.runFor(pinDelay)
  await expectPin(1)
  await page.click('.pin-switch [data-pin="3"]')
  await page.click('#prompt-button')
  await clock.runFor(pinDelay + 100)
  assert.ok(await page.isVisible('[data-prompt="3"]'))
  await page.keyboard.press('Escape')
  await page.mouse.move(0, 0)
  await page.locator('.brand').first().focus()
  await clock.runFor(pinDelay)
  await expectPin(3)
  await page.click('#demo .playback')
  await clock.runFor(pinDelay)
  await expectPin(1)
  await page.click('.pin-switch [data-pin="2"]')
  await page.click('#try')
  await playing('#demo')
  await expectPin(1)
  await clock.runFor(pinDelay)
  await expectPin(2)

  await page.mouse.move(0, 0)
  await page.evaluate(() => document.querySelector('.explorer').scrollIntoView({behavior: 'instant', block: 'center'}))
  await playing('#context')
  const start = await page.evaluate(() => scrollY)
  for (const topic of ['framework', 'web', 'mac', 'timeline', 'image']) {
    await clock.runFor(topicDelay - 1)
    assert.ok(!await page.isChecked('#topic-' + topic))
    await clock.runFor(1)
    assert.ok(await page.isChecked('#topic-' + topic))
    assert.equal(await page.evaluate(() => scrollY), start)
  }
  await expectPin(2)
  await page.click('#context .playback')
  await clock.runFor(topicDelay + 100)
  assert.ok(await page.isChecked('#topic-image'))
  await page.click('#context .playback')
  await clock.runFor(topicDelay)
  assert.ok(await page.isChecked('#topic-framework'))
  await page.click('label[for=react]')
  await page.mouse.move(0, 0)
  await page.locator('.brand').first().evaluate(el => el.focus({preventScroll: true}))
  await clock.runFor(topicDelay + 100)
  assert.ok(await page.isVisible('.files-tsx'))
  await page.close()
}

const appLangs = '../Resources/Localizable.xcstrings'
if (existsSync(appLangs)) {
  const app = JSON.parse(readFileSync(appLangs)).strings['Installer Foxpin'].localizations
  assert.deepEqual(languages.map(id => tags[id] || id).sort(), Object.keys(app).sort())
}
assert.equal(languages.length, 10)
const macChrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
const executablePath = process.env.FOXPIN_CHROMIUM || (existsSync(macChrome) ? macChrome : undefined)
const dmgPath = process.env.FOXPIN_DMG || '../build/Foxpin.dmg'
const browser = await chromium.launch({ executablePath })
const layouts = [
  [320, 667], [375, 812], [390, 844], [580, 820], [728, 990], [768, 1024], [1020, 840], [1021, 850],
  [1024, 810], [1151, 861], [1180, 850], [1201, 861], [1231, 880], [1280, 800], [1440, 900], [1512, 861]
]
try {
  await checkSlideshows(browser)
  console.log('Slideshows ✓')
  const page = await browser.newPage({ reducedMotion: 'reduce' })
  page.setDefaultTimeout(4000)
  const errors = []
  page.on('pageerror', error => errors.push(error.message))
  page.on('requestfailed', request => {
    // Chromium hands off the navigation to its download manager. The test compares the saved bytes.
    if (request.url() === new URL('Foxpin.dmg', dist).href && request.failure().errorText === 'net::ERR_ABORTED') return
    errors.push(request.url() + ' ' + request.failure().errorText)
  })
  await page.addInitScript(() => {
    Object.defineProperty(navigator, 'clipboard', { value: {
      writeText: async text => { window.testClipboard = text }
    } })
  })
  const checkA11y = async label => {
    // Avoid re-fetching file:// styles through XHR. CSS and fonts have already loaded.
    const issues = await page.evaluate(async () => (await axe.run(document, { preload: false })).violations
      .map(v => [v.id, v.nodes.map(n => [n.target, n.failureSummary])]))
    assert.deepEqual(issues, [], label + ' ' + JSON.stringify(issues))
  }
  for (const id of languages) {
    await page.goto(pageUrl(id))
    assert.ok(await page.evaluate(async () => {
      await document.fonts.ready
      return [...document.fonts].every(font => font.status !== 'error')
    }))
    const t = JSON.parse(readFileSync('locales/' + id + '.json'))
    assert.equal(await page.title(), t.title)
    const github = page.locator('header').getByRole('link', {name: 'GitHub', exact: true})
    assert.equal(await github.getAttribute('href'), 'https://github.com/JhumanJ/foxpin')
    assert.ok(await github.locator('svg').isVisible())
    assert.equal(await github.innerText(), '')
    assert.equal(await page.locator('a[href*="#build-from-source"]').count(), 0)
    assert.equal((await page.locator('header .download').innerText()).trim(), t.download)
    assert.equal((await page.locator('.intro .actions > :first-child.download').innerText()).trim(), t.downloadMac)
    const source = page.getByRole('region', { name: t.openSource, exact: true })
    assert.ok(await source.isVisible())
    assert.equal(await page.locator('#open-source + #faq').count(), 1)
    assert.equal(await source.locator('p').textContent(), t.sourceCopy)
    for (const [area, name, path] of [
      [source, t.viewCode, ''],
      [source, t.contribute, '/blob/main/CONTRIBUTING.md'],
      [source, 'MIT', '/blob/main/LICENSE'],
      [page.locator('footer'), 'GitHub', '']
    ]) {
      const link = area.getByRole('link', { name, exact: true })
      assert.ok(await link.isVisible(), id + ': ' + name)
      assert.equal(await link.getAttribute('href'), 'https://github.com/JhumanJ/foxpin' + path)
    }
    const credit = page.locator('footer .creator')
    assert.equal(await credit.getAttribute('href'), 'https://x.com/jhumanj')
    assert.equal((await credit.innerText()).trim(), 'Made by jhumanj')
    assert.ok(await credit.locator('svg').isVisible())
    assert.equal(await page.locator('.playback[data-enabled=false]').count(), 2)
    assert.equal(await page.locator('.playback').first().getAttribute('aria-label'), t.resume)
    assert.equal(await page.locator('html').getAttribute('lang'), tags[id] || id)
    assert.equal(await page.locator('link[rel="alternate"]').count(), 11)
    assert.equal(await page.locator('.picker a').count(), 10)
    assert.equal(await page.locator('.picker [aria-current]').getAttribute('lang'), tags[id] || id)
    assert.ok(await page.evaluate(() => Array.from(document.images).filter(img => !img.loading).every(img => img.naturalWidth > 0)))
    const favicon = await page.locator('link[rel="icon"]').getAttribute('href')
    const logos = await page.locator('header .brand img, #privacy .rings + img, footer .brand img').evaluateAll(
      images => images.map(image => image.getAttribute('src'))
    )
    assert.deepEqual(logos, [favicon, favicon, favicon], id + ': shared app icon')
    for (const [width, height] of layouts) {
      await page.setViewportSize({ width, height })
      await checkContextLayout(page, id, width)
      const clipping = await page.evaluate(() => {
        const rect = selector => document.querySelector(selector).getBoundingClientRect()
        const center = selector => rect(selector).top + rect(selector).height / 2
        const bad = []
        if (document.documentElement.scrollWidth > innerWidth) bad.push('page')
        const header = ['.mobile summary', 'header .brand', '.links', '.picker summary', '.github-link', 'header .download']
        let right = 0
        for (const sel of header) {
          const box = rect(sel)
          if (box.width === 0 && (sel === '.links' || sel === '.mobile summary')) continue
          if (!box.width || box.left < right || box.right > innerWidth || box.height > 55) bad.push(sel)
          if (Math.abs(center(sel) - center('header')) > 1) bad.push(sel + ' header alignment')
          if (sel !== 'header .brand' && Math.abs(box.height - rect('header .download').height) > 1) bad.push(sel + ' control height')
          right = box.right
        }
        const links = rect('.links')
        if (links.width && Math.abs(links.left + links.width / 2 - innerWidth / 2) > 1) bad.push('header navigation alignment')
        if (links.width && rect('.tools').left - links.right < 12) bad.push('navigation spacing')
        for (const sel of ['header .brand img', '.github-link svg', 'header .download svg', '.picker summary svg:last-child']) {
          if (Math.abs(center(sel) - center('header')) > 1) bad.push(sel + ' header icon alignment')
        }
        if (Math.abs(rect('header .download').right - rect('header').right) > 1 ||
            rect('header .download').left - rect('.github-link').right > 16) bad.push('download placement')
        for (const sel of ['header .download', '.github-link', '.intro .download']) {
          const node = document.querySelector(sel)
          const box = rect(sel)
          if (box.height < 36 || box.left < 0 || box.right > innerWidth) bad.push(sel + ' clipped')
          if (!node.contains(document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2))) bad.push(sel + ' covered')
        }
        for (const link of document.querySelectorAll('.creator, .repo-link, .source-actions a')) {
          const box = link.getBoundingClientRect()
          const icon = link.querySelector('svg').getBoundingClientRect()
          const label = link.querySelector('span')
          const text = label.getBoundingClientRect()
          if (!box.width || box.left < 0 || box.right > innerWidth || box.height < 24) bad.push(link.className)
          if (Math.min(icon.width, icon.height) < 17) bad.push(link.className + ' small icon')
          if (parseFloat(getComputedStyle(label).fontSize) < 15) bad.push(link.className + ' small text')
          if (Math.abs((icon.top + icon.height / 2) - (text.top + text.height / 2)) > 1.5) bad.push(link.className + ' off-center icon')
          if (icon.left < text.right && icon.right > text.left) bad.push(link.className + ' icon overlaps text')
        }
        if (rect('.creator span').height > 25) bad.push('wrapped creator')
        const nav = rect('footer nav')
        const repo = rect('footer .repo-link')
        if (rect('footer .brand').right > repo.left || repo.right > rect('.back-top').left) bad.push('footer GitHub overlap')
        if (Math.abs(nav.left + nav.width / 2 - innerWidth / 2) > 1) bad.push('footer navigation alignment')
        if (innerWidth > 1200) {
          for (const selector of ['footer .brand', 'footer .repo-link', 'footer .creator', '.back-top']) {
            if (Math.abs(center(selector) - center('footer nav')) > 1) bad.push(selector + ' footer alignment')
          }
          if (repo.right > nav.left || nav.right > rect('.creator').left || rect('.creator').right > rect('.back-top').left) bad.push('footer overlap')
        }
        if (rect('h1 span').left < 0 || rect('h1 span').right > innerWidth) bad.push('headline')
        for (const target of document.querySelectorAll('.target, .pin-switch button, #prompt-button')) {
          const box = target.getBoundingClientRect()
          if (box.left < 0 || box.right > innerWidth) bad.push(target.className)
          if (box.bottom > rect('.landscape').bottom) bad.push('panel')
          if (box.top < innerHeight && !target.contains(document.elementFromPoint(box.x + box.width/2, box.y + box.height/2))) {
            if (box.y + box.height/2 < innerHeight) bad.push(target.outerHTML.slice(0, 50))
          }
        }
        return bad
      })
      assert.deepEqual(clipping, [], id + ' ' + width + ' ' + clipping.join(', '))
    }

    await page.addScriptTag({path: 'node_modules/axe-core/axe.min.js'})
    await checkA11y(id)
    await checkContextControls(page, t)
    if (id === 'en') {
      for (const name of ['timeline', 'mac', 'web', 'framework']) {
        await page.click('label[for=topic-' + name + ']')
        await checkA11y(name)
      }
    }
    await page.click('#try')
    assert.equal(await page.locator('#demo .playback').getAttribute('data-enabled'), 'false')
    assert.ok(await page.isVisible('.switch'))
    await page.click('.switch')
    assert.ok(await page.isVisible('[data-quote="2"]'))
    for (const n of [3, 2, 1]) {
      await page.click('.target-' + n)
      assert.equal(await page.locator('.pin-switch [aria-pressed=true]').textContent(), String(n))
      await page.click('#prompt-button')
      const excerpt = await page.locator('pre:visible').textContent()
      assert.ok(excerpt.startsWith(t.quotes[n-1]))
      assert.ok(excerpt.includes(['BuyButton.vue','Swatches.vue','ProductTitle.vue'][n-1]))
      if (id === 'en' && n === 3) await checkA11y('prompt')
      await page.click('#copy')
      assert.equal(await page.evaluate(() => window.testClipboard), excerpt)
      await page.keyboard.press('Escape')
      assert.equal(await page.isVisible('#prompt'), false)
    }
    assert.equal(await page.locator('#install, [data-install], a[href*=".zip"]').count(), 0)
    if (process.env.FOXPIN_DOWNLOAD_URL) {
      const links = await page.locator('a.download[download="Foxpin.dmg"]').evaluateAll(items => items.map(item => item.href))
      assert.deepEqual(links, Array(3).fill(new URL(process.env.FOXPIN_DOWNLOAD_URL).href))
      assert.ok(!existsSync(new URL('Foxpin.dmg', dist)))
    } else if (process.env.FOXPIN_SITE_URL || !existsSync(dmgPath)) {
      assert.equal((await page.locator('#release-status').innerText()).trim(), t.installerPending)
      assert.equal(await page.locator('button.download:disabled').count(), 3)
      assert.equal(await page.locator('a[download]').count(), 0)
      assert.ok(!existsSync(new URL('Foxpin.dmg', dist)))
    } else {
      assert.equal(await page.locator('.intro .test-build').innerText(), t.localBuild)
      const links = await page.locator('a.download').evaluateAll(items => items.map(item => item.href))
      assert.deepEqual(links, Array(3).fill(new URL('Foxpin.dmg', dist).href))
      if (id === 'en') {
        const saved = page.waitForEvent('download')
        await page.click('.intro .download')
        const dmg = await saved
        assert.ok(readFileSync(await dmg.path()).equals(readFileSync(dmgPath)))
      }
    }
    await page.click('#faq summary')
    assert.ok(await page.isVisible('#faq details:first-of-type p'))
    await page.setViewportSize({width: 390, height: 844})
    await page.click('.mobile summary')
    await page.click('.mobile a[href="#context"]')
    await page.waitForURL(pageUrl(id) + '#context')
    await page.click('label[for=topic-framework]')
    const bounds = await page.locator('#panel-framework').evaluate(panel => {
      const rect = panel.closest('.topic').getBoundingClientRect()
      return [rect.top, rect.bottom, innerHeight]
    })
    assert.ok(bounds[0] >= -1 && bounds[1] <= bounds[2] + 1, id + ' mobile context ' + bounds)
    await page.click('.picker summary')
    const next = id === 'en' ? 'fr' : 'en'
    await page.click('.picker a[lang="' + next + '"]')
    await page.waitForURL(pageUrl(next) + '#context')
    await page.waitForLoadState('load')
    await page.evaluate(() => document.fonts.ready)
    assert.equal(await page.locator('html').getAttribute('lang'), next)
    console.log(id, '✓')
  }
  assert.deepEqual(errors, [])
  await testHostedRoutes(browser)
  console.log(`${languages.length * layouts.length} layouts, 5 context panels, prompt samples, navigation, download and accessibility passed.`)
} finally {
  await browser.close()
}
