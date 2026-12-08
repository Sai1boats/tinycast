const shell = ["./", "/index.html", "/manifest.webmanifest", "/icon-192.png", "/icon-512.png", "/apple-touch-icon.png",
  "/app.js","/style.css","/shared/theme.css","/shared/theme.js","/shared/ui.js","/shared/api.js","/shared/idb.js",...self.extra];
self.addEventListener("install", e => e.waitUntil(caches.open(self.cacheName).then(c => c.addAll(shell)).then(() => self.skipWaiting())));
self.addEventListener("activate", e => e.waitUntil((async () => {
  for (const key of await caches.keys()) if (key.startsWith("tinycast-shell-") && key !== self.cacheName) await caches.delete(key);
  await self.clients.claim();
})()));
self.addEventListener("fetch", e => {
  const url = new URL(e.request.url);
  if (e.request.method !== "GET" || url.origin !== location.origin) return;
  if (url.pathname.startsWith("/api/") || url.pathname.startsWith("/cert/")) return;
  if (e.request.mode !== "navigate" && !shell.includes(url.pathname)) return;
  e.respondWith((async () => {
    const cache = await caches.open(self.cacheName);
    if (e.request.mode === "navigate") return (await cache.match("/index.html")) || fetch(e.request);
    return (await cache.match(url.pathname)) || fetch(e.request);
  })());
});
self.addEventListener("push", e => {
  const p = e.data?.json() || {};
  e.waitUntil(self.registration.showNotification(p.title || "Tinycast", {body:p.body || "",icon:"/icon-192.png",
    badge:"/icon-192.png",tag:p.tag,data:p.data || {url:"/"}}));
});
self.addEventListener("notificationclick", e => {
  e.notification.close();
  const target = new URL(e.notification.data?.url || "/", location.origin);
  if (target.origin !== location.origin) return;
  e.waitUntil((async () => {
    const windows = await self.clients.matchAll({type:"window",includeUncontrolled:true});
    const client = windows.find(w => new URL(w.url).origin === target.origin);
    if (client) {
      await client.focus();
      client.postMessage({type:"notification",url:target.href});
    } else await self.clients.openWindow(target.href);
  })());
});
