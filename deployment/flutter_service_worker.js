// Retire only Flutter's old offline cache. Do not touch Auth/localStorage or
// unrelated service workers/caches on this origin. Keep this URL on redeploys.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    await Promise.all(['flutter-app-cache', 'flutter-temp-cache', 'flutter-app-manifest']
      .map((name) => caches.delete(name)));
    await self.clients.claim();
    await self.registration.unregister();
  })());
});
// No fetch handler: every request goes to the network.
