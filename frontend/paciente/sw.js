// VitaCare - Service worker do Portal do Paciente (PWA)
// Guarda as telas em cache para o app abrir rápido no celular.
// Os dados da API nunca ficam em cache: sempre vêm do servidor.
const CACHE = 'vitacare-v1';
const ARQUIVOS = [
  'index.html', 'entrar.html', 'agendar.html', 'minhas-consultas.html',
  'css/paciente.css', 'js/topo.js',
  '../shared/css/base.css', '../shared/css/components.css',
  '../shared/js/api.js', '../shared/js/guarda.js', '../shared/js/ui.js',
  '../shared/js/validacao.js', '../shared/js/acessibilidade.js',
  'icones/icone-192.png', 'icones/icone-512.png'
];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(ARQUIVOS)));
  self.skipWaiting();
});

self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((chaves) =>
    Promise.all(chaves.filter((k) => k !== CACHE).map((k) => caches.delete(k)))));
  self.clients.claim();
});

self.addEventListener('fetch', (e) => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET' || url.pathname.startsWith('/api/')) return; // API: sempre rede
  // Telas: tenta a rede primeiro; sem internet, usa a cópia em cache
  e.respondWith(
    fetch(e.request)
      .then((resp) => {
        const copia = resp.clone();
        caches.open(CACHE).then((c) => c.put(e.request, copia));
        return resp;
      })
      .catch(() => caches.match(e.request))
  );
});
