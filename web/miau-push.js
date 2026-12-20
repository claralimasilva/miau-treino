// The browser never receives the private VAPID key or a server secret.
(() => {
  const cacheName = 'miau-treino-push-consent-v1';
  const scope = new URL('./', document.baseURI).href;
  const key = new URL('__push_consent__', scope).href;
  const supported = () => isSecureContext && 'Notification' in window &&
    'PushManager' in window && 'serviceWorker' in navigator && 'caches' in window;
  async function registration() {
    if (!supported()) throw new Error('unsupported');
    const reg = await navigator.serviceWorker.getRegistration(scope);
    if (!reg || reg.scope !== scope || !reg.active) throw new Error('not-ready');
    return reg;
  }
  async function consent() {
    const cache = await caches.open(cacheName);
    const response = await cache.match(key);
    return response ? await response.json() : null;
  }
  window.miauPushSupported = supported;
  window.miauPushState = async () => {
    try {
      const reg = await registration();
      const value = await consent();
      const sub = await reg.pushManager.getSubscription();
      if (!sub || Notification.permission !== 'granted' ||
          !value || Date.parse(value.expires) <= Date.now()) return '';
      return value.id;
    } catch (_) { return ''; }
  };
  window.miauPushSubscribe = async publicKey => {
    // requestPermission is called before any await, directly from the tap.
    if (!supported()) throw new Error('unsupported');
    const permission = await Notification.requestPermission();
    if (permission !== 'granted') throw new Error('permission');
    const reg = await registration();
    const normalized = publicKey.replace(/-/g, '+').replace(/_/g, '/');
    const bytes = Uint8Array.from(atob(normalized.padEnd(Math.ceil(normalized.length / 4) * 4, '=')), c => c.charCodeAt(0));
    if (bytes.length !== 65) throw new Error('invalid-key');
    const sub = await reg.pushManager.subscribe({userVisibleOnly: true, applicationServerKey: bytes});
    return JSON.stringify({
      subscription: sub.toJSON(),
      timezone: Intl.DateTimeFormat().resolvedOptions().timeZone
    });
  };
  window.miauPushCommit = async (id, expires) => {
    const reg = await registration();
    if (!await reg.pushManager.getSubscription()) throw new Error('no-subscription');
    if (!/^[0-9a-f-]{36}$/.test(id) || !(Date.parse(expires) > Date.now())) throw new Error('invalid-consent');
    const cache = await caches.open(cacheName);
    await cache.put(key, new Response(JSON.stringify({id, expires}), {
      headers: {'Content-Type': 'application/json'}
    }));
  };
  window.miauPushStop = async () => {
    // Clear worker consent even offline; browser unsubscribe is best effort.
    try { await (await caches.open(cacheName)).delete(key); } catch (_) {}
    try {
      const reg = await registration();
      const sub = await reg.pushManager.getSubscription();
      if (sub) await sub.unsubscribe();
    } catch (_) {}
  };
})();
