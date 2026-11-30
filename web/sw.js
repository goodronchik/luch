/* Луч — Service Worker для установки PWA и своевременного обновления веб-сборки. */
const VERSION = 'luch-pwa-v0.2.0a';
const BASE = new URL('./', self.registration.scope).pathname;
const SHELL = [
  BASE,
  `${BASE}manifest.json`,
  `${BASE}favicon.png`,
  `${BASE}icons/Icon-192.png`,
  `${BASE}icons/Icon-512.png`,
  `${BASE}icons/Icon-maskable-512.png`,
  `${BASE}icons/apple-touch-icon.png`,
];

function isAppShellOrCode(request, pathname) {
  return (
    request.mode === 'navigate' ||
    pathname === BASE ||
    pathname.endsWith('.html') ||
    pathname.endsWith('/flutter_bootstrap.js') ||
    pathname.endsWith('/flutter.js') ||
    pathname.endsWith('/main.dart.js') ||
    pathname.endsWith('/main.dart.mjs') ||
    pathname.endsWith('/main.dart.wasm') ||
    pathname.endsWith('/manifest.json') ||
    pathname.endsWith('.json')
  );
}

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches
      .open(VERSION)
      .then((cache) => cache.addAll(SHELL))
      .then(() => self.skipWaiting())
      .catch(() => undefined),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) =>
        Promise.all(keys.filter((k) => k !== VERSION).map((k) => caches.delete(k))),
      )
      .then(() => self.clients.claim()),
  );
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;

  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  if (
    url.pathname.includes('/signal') ||
    url.pathname.includes('/api/') ||
    url.pathname.includes('/downloads/') ||
    url.pathname.endsWith('/healthz')
  ) {
    return;
  }

  // Always prefer network (bypassing browser HTTP cache) for unhashed Flutter app shell & bundles.
  if (isAppShellOrCode(request, url.pathname)) {
    event.respondWith(
      fetch(new Request(request, { cache: 'no-cache' }))
        .then((response) => {
          if (response.ok) {
            const copy = response.clone();
            void caches.open(VERSION).then((cache) => cache.put(request, copy));
          }
          return response;
        })
        .catch(async () => (await caches.match(request)) ?? (await caches.match(BASE)) ?? Response.error()),
    );
    return;
  }

  event.respondWith(
    caches.match(request).then((cached) => {
      if (cached) return cached;
      return fetch(request).then((response) => {
        if (response.ok) {
          const copy = response.clone();
          void caches.open(VERSION).then((cache) => cache.put(request, copy));
        }
        return response;
      });
    }),
  );
});
