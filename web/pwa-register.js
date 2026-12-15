// Updates are offered only once the new worker has cached the complete build.
// Never force activation during a workout or while another app tab is open.
(() => {
  let registration = null;
  let checking = false;
  let applying = false;
  let message = '';
  let blocker = null;
  let inertElements = [];
  const sw = navigator.serviceWorker;
  const supported = !!sw && window.isSecureContext;
  const changed = () => window.dispatchEvent(new Event('miau-update-change'));
  const say = value => { message = value; changed(); };
  window.miauUpdateAvailable = () => !!(registration && registration.waiting && sw.controller);
  window.miauUpdateMessage = () => message;

  const unlock = () => {
    if (blocker) blocker.remove();
    blocker = null;
    for (const element of inertElements) element.inert = false;
    inertElements = [];
  };
  const lock = () => {
    blocker = document.createElement('div');
    blocker.setAttribute('role', 'status');
    blocker.tabIndex = -1;
    blocker.textContent = 'Atualizando o Miau Treino…';
    Object.assign(blocker.style, {
      position: 'fixed', inset: '0', zIndex: '2147483647',
      background: '#fff6f8', color: '#573146', display: 'grid',
      placeItems: 'center', font: '600 16px system-ui', textAlign: 'center'
    });
    inertElements = [...document.body.children].filter(element => !element.inert);
    for (const element of inertElements) element.inert = true;
    document.body.appendChild(blocker);
    blocker.focus();
  };

  const watch = worker => {
    if (!worker) return;
    worker.addEventListener('statechange', () => {
      if (worker.state === 'installed') changed();
      if (worker.state === 'redundant' && !applying) say('Não foi possível preparar a atualização.');
    });
  };

  window.miauCheckUpdate = async () => {
    if (!supported) { say('Atualização automática indisponível neste navegador.'); return; }
    if (checking || applying) return;
    if (!registration) { say('O cache offline ainda está sendo preparado.'); return; }
    checking = true;
    say('Verificando atualização…');
    try {
      await registration.update();
      say(window.miauUpdateAvailable() ? 'A nova versão está pronta para instalar.' :
        registration.installing ? 'Preparando a nova versão…' : 'Nenhuma atualização pronta para instalar.');
    } catch (_) {
      say('Não foi possível consultar a atualização. Verifique a conexão.');
    } finally { checking = false; }
  };

  window.miauApplyUpdate = () => {
    if (applying || !window.miauUpdateAvailable()) return;
    applying = true;
    lock();
    const channel = new MessageChannel();
    let accepted = false;
    const fail = value => {
      if (accepted) return;
      applying = false;
      unlock();
      channel.port1.close();
      say(value);
    };
    const timer = setTimeout(() => fail('Não foi possível atualizar. Feche as abas do Miau Treino e abra novamente.'), 15000);
    channel.port1.onmessage = event => {
      clearTimeout(timer);
      channel.port1.close();
      if (event.data === 'accepted') {
        accepted = true;
        // Keep the UI blocked until activation, preventing a new workout.
        setTimeout(() => {
          if (applying && blocker) {
            blocker.textContent = 'Atualização preparada. Se esta tela continuar aberta, recarregue a página.';
          }
        }, 20000);
      } else {
        fail(event.data === 'other-tabs'
          ? 'Feche as outras abas do Miau Treino antes de atualizar.'
          : 'Não foi possível aplicar a atualização. Tente novamente.');
      }
    };
    try { registration.waiting.postMessage({type: 'MIAU_APPLY_UPDATE'}, [channel.port2]); }
    catch (_) { clearTimeout(timer); fail('Não foi possível aplicar a atualização. Tente novamente.'); }
  };

  if (!supported) return;
  sw.addEventListener('controllerchange', () => {
    if (applying) window.location.reload();
  });
  const initialize = async () => {
    try {
      registration = await sw.register(new URL('miau-sw.js', document.baseURI), {updateViaCache: 'none'});
      watch(registration.installing);
      registration.addEventListener('updatefound', () => watch(registration.installing));
      changed();
      if (!registration.waiting) window.miauCheckUpdate();
    } catch (_) { say('Cache offline indisponível neste navegador.'); }
  };
  if (document.readyState === 'complete') initialize();
  else window.addEventListener('load', initialize, {once: true});
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible' && !window.miauUpdateAvailable()) window.miauCheckUpdate();
  });
  setInterval(() => {
    if (document.visibilityState === 'visible' && !window.miauUpdateAvailable()) window.miauCheckUpdate();
  }, 15 * 60 * 1000);
})();
