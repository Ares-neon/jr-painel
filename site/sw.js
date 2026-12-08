// Duas funções aqui:
//
// 1) Existir. O Android exige um service worker pra reconhecer a página como
//    app instalável.
// 2) Receber e mostrar as notificações de lead novo, mesmo com o app fechado.
//
// Ele NÃO guarda cache de propósito. Painel de lead é dado ao vivo — se ele
// servisse página velha, o vendedor abriria o app e não veria o lead que
// acabou de chegar. Isso seria pior que não ter app nenhum.
self.addEventListener("fetch", () => {});

self.addEventListener("push", evento => {
  let d = {};
  try { d = evento.data.json(); } catch (e) { /* push sem corpo */ }

  evento.waitUntil(self.registration.showNotification(d.titulo || "Novo lead", {
    body: d.corpo || "Abra o painel para atender.",
    icon: "icon-192.png",
    badge: "icon-192.png",
    // Mesma tag = a notificação nova substitui a anterior em vez de empilhar
    // dez avisos na tela do vendedor.
    tag: d.tag || "lead",
    renotify: true,
    vibrate: [200, 100, 200],
    data: { url: d.url || "/" }
  }));
});

self.addEventListener("notificationclick", evento => {
  evento.notification.close();

  // O endereço vem de dentro da notificação, que é dado de fora: só abre página
  // do próprio painel. Sem isso, uma notificação forjada podia levar o vendedor
  // a uma cópia falsa da tela de login.
  let destino = self.registration.scope;
  try {
    const u = new URL(evento.notification.data?.url || "/", self.registration.scope);
    if (u.origin === self.location.origin) destino = u.href;
  } catch (e) { /* endereço ilegível: fica no painel */ }

  evento.waitUntil((async () => {
    const abas = await clients.matchAll({ type: "window", includeUncontrolled: true });
    // Se o painel já está aberto em algum lugar, foca nele em vez de abrir
    // uma segunda aba do mesmo app.
    for (const aba of abas) {
      if (aba.url.startsWith(self.registration.scope)) return aba.focus();
    }
    return clients.openWindow(destino);
  })());
});
