// Resto de la antigua app de Chrome: se borra solo del navegador que lo tuviera instalado.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil(self.registration.unregister()));
