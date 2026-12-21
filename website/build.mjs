import { copyFileSync, cpSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { deepStrictEqual, ok } from 'node:assert/strict'
import { page } from './page.mjs'

const root = dirname(fileURLToPath(import.meta.url))
const dist = join(root, 'dist')
const names = {
  en: 'English', fr: 'Français', es: 'Español', de: 'Deutsch', it: 'Italiano',
  pt: 'Português (Brasil)', zh: '简体中文', ja: '日本語', ko: '한국어', ru: 'Русский'
}
const languages = Object.entries(names).map(([id, name]) => ({
  id, name, dir: id === 'en' ? '' : id + '/',
  tag: ({ pt: 'pt-BR', zh: 'zh-Hans' })[id] || id
}))
const readText = id => JSON.parse(readFileSync(join(root, 'locales', id + '.json'), 'utf8'))
const structure = value => {
  if (Array.isArray(value)) return value.map(structure)
  if (typeof value === 'string') {
    ok(value.trim(), 'Missing translation')
    return value.match(/\{\w+\}|\[#\d+\]/g)?.sort() || []
  }
  return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, structure(item)]))
}

const reference = structure(readText('en'))
const origin = process.env.FOXPIN_SITE_URL?.replace(/\/+$/, '')
const download = process.env.FOXPIN_DOWNLOAD_URL
for (const url of [origin, download]) {
  if (url) ok(new URL(url).protocol === 'https:', 'Use HTTPS for the public site and its release.')
}
if (origin) ok(download, 'Provide FOXPIN_DOWNLOAD_URL for a public build.')
const defaultDmg = join(root, '..', 'build', 'Foxpin.dmg')
const localDmg = !download && (process.env.FOXPIN_DMG || (existsSync(defaultDmg) && defaultDmg))
const pages = languages.map(language => {
  const t = readText(language.id)
  deepStrictEqual(structure(t), reference, 'Check translations and placeholders for ' + language.id)
  return [language.dir, page({ t, language, languages, origin, download, canDownload: Boolean(download || localDmg) })]
})

mkdirSync(dist, { recursive: true })
const localFile = join(dist, 'Foxpin.dmg')
if (localDmg) {
  copyFileSync(localDmg, localFile)
  console.log('Private preview using the local development DMG. Do not publish this directory.')
} else {
  rmSync(localFile, { force: true })
  if (!download) console.log('No installer found. Preview links to the build instructions on GitHub.')
}
cpSync(join(root, 'assets'), join(dist, 'assets'), { recursive: true })
for (const [dir, html] of pages) {
  mkdirSync(join(dist, dir), { recursive: true })
  writeFileSync(join(dist, dir, 'index.html'), html)
}
console.log('Built ' + pages.length + ' languages at ' + dist)
