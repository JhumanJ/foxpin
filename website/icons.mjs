const icons = {
  // GitHub and X marks from Simple Icons (CC0).
  github: '<path fill="currentColor" stroke="none" d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12"/>',
  x: '<path fill="currentColor" stroke="none" d="M14.234 10.162 22.977 0h-2.072l-7.591 8.824L7.251 0H.258l9.168 13.343L.258 24H2.33l8.016-9.318L16.749 24h6.993zm-2.837 3.299-.929-1.329L3.076 1.56h3.182l5.965 8.532.929 1.329 7.754 11.09h-3.182z"/>',
  apple: '<path fill="currentColor" stroke="none" d="M17.08 1c.12 1.26-.43 2.46-1.17 3.32-.8.93-2.1 1.67-3.34 1.58-.15-1.21.46-2.47 1.15-3.25C14.5 1.76 15.92 1.07 17.08 1ZM20.96 16.9c-.35 1-.7 1.76-1.23 2.56-.78 1.2-1.9 2.7-3.35 2.72-1.3.02-1.65-.82-3.43-.81-1.78.01-2.17.84-3.47.82-1.46-.02-2.52-1.37-3.3-2.56C4 16.3 2.75 10.96 4.99 8.19c1.01-1.24 2.6-2 4.1-2 1.43 0 2.35.8 3.52.8 1.12 0 1.8-.8 3.52-.8 1.36 0 2.8.56 3.84 1.78-3.37 1.91-2.84 6.91.99 8.93Z"/>',
  globe: '<circle cx="12" cy="12" r="9.5"/><ellipse cx="12" cy="12" rx="4" ry="9.5"/><path d="M3 9h18M3 15h18"/>',
  down: '<path d="m6 9 6 6 6-6"/>',
  arrow: '<path d="M4 12h16m-6-6 6 6-6 6"/>',
  check: '<path d="m4 12 5 5L20 6"/>',
  pause: '<path d="M8 5v14m8-14v14" stroke-width="4"/>',
  play: '<path d="M5.5 4.5a1.7 1.7 0 0 1 2.6-1.4l12 7.5a1.7 1.7 0 0 1 0 2.8l-12 7.5a1.7 1.7 0 0 1-2.6-1.4Z" fill="currentColor" stroke="none"/>',
  menu: '<path d="M3 7h18M3 17h18"/>',
  mic: '<rect x="9" y="2" width="6" height="13" rx="3"/><path d="M5 10v1a7 7 0 0 0 14 0v-1m-7 8v4"/>',
  cursor: '<path d="M4.2 2.5a1.2 1.2 0 0 0-1.6 1.6l6.5 17.1a1.2 1.2 0 0 0 2.3-.1l2.4-7.3 7.3-2.4a1.2 1.2 0 0 0 .1-2.3Z" fill="currentColor" stroke="#fff" stroke-width="1.55"/>',
  lock: '<rect x="5" y="10" width="14" height="11" rx="3"/><path d="M8 10V7a4 4 0 0 1 8 0v3"/>',
  share: '<path d="M8 9H5v12h14V9h-3M12 14V2m-4 4 4-4 4 4"/>',
  reload: '<path d="M19.2 10A7.4 7.4 0 1 0 19 16M19 4v6h-6"/>',
  nav: '<path d="m7 6-6 6 6 6m10-12 6 6-6 6"/>',
  bag: '<path d="m4 7-1 14h18L20 7ZM8 10V6a4 4 0 0 1 8 0v4"/>',
  plus: '<path d="M4 12h16m-8-8v16"/>',
  close: '<path d="m6 6 12 12M6 18 18 6"/>',
  copy: '<rect x="8" y="8" width="13" height="13" rx="3"/><path d="M4 16a3 3 0 0 1-1-2V6a3 3 0 0 1 3-3h8a3 3 0 0 1 2 1"/>',
  command: '<path d="M15 9H6a3 3 0 1 1 3-3v12a3 3 0 1 1-3-3h12a3 3 0 1 1-3 3V6a3 3 0 1 1 3 3h-3Z"/>',
  crop: '<rect x="3" y="4" width="18" height="16" rx="3"/><circle cx="9" cy="10" r="2"/><path d="m4 18 4-4 3 3 5-6 5 5"/>',
  layers: '<path d="M2 7 12 2l10 5-10 5L2 7Zm0 5 10 5 10-5M2 17l10 5 10-5"/>',
  person: '<circle cx="12" cy="4.3" r="2.1"/><path d="m3 8 9 2 9-2m-9 2v4m-5 8 5-8 5 8"/>',
  clock: '<circle cx="12" cy="12" r="9.5"/><path d="M12 6.5V12l4 2.5"/>',
  code: '<path d="m7 7-5 5 5 5M17 7l5 5-5 5m-4-14-2 18"/>',
  download: '<path d="M4 16v4h16v-4M7 10l5 5 5-5m-5 5V2"/>',
  up: '<path d="M12 20V4m-6 6 6-6 6 6"/>'
}

export function icon(name, cls = '') {
  return `<svg aria-hidden="true" class="icon ${cls}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round">${icons[name]}</svg>`
}


export function playback(t) {
  return `<button hidden type="button" class="playback" data-pause="${t.pause}" data-resume="${t.resume}" aria-label="${t.pause}">
    <svg aria-hidden="true" class="progress" viewBox="0 0 32 32"><circle cx="16" cy="16" r="14" pathLength="1"/></svg>
    ${icon('pause', 'pause-icon')}${icon('play', 'play-icon')}
  </button>`
}
