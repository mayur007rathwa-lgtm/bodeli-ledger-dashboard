// Offline copy of the staff remarks page (staff.html) only. The main dashboard is not touched.
// Network first: a new version is used whenever there is internet; the saved copy opens with no network.
const CACHE = 'bd-staff-v1';
self.addEventListener('install', (e) => { e.waitUntil(caches.open(CACHE).then((c) => c.add('staff.html')).catch(() => {})); self.skipWaiting(); });
self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k.startsWith('bd-staff-') && k !== CACHE).map((k) => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET' || req.mode !== 'navigate' || !new URL(req.url).pathname.endsWith('/staff.html')) return;
  e.respondWith(fetch(req).then((r) => {
    if (r.ok) { const copy = r.clone(); caches.open(CACHE).then((c) => c.put('staff.html', copy)); }
    return r;
  }).catch(() => caches.open(CACHE).then((c) => c.match('staff.html')).then((r) => r || Response.error())));
});
