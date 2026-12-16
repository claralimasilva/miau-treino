(() => {
  let pending = null;
  let installed = window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
  const changed = () => window.dispatchEvent(new Event('miau-install-change'));
  window.miauInstallAvailable = () => pending !== null && !installed;
  window.miauIsInstalled = () => installed;
  window.miauAppleMobile = () => /iPhone|iPad|iPod/i.test(navigator.userAgent || '') ||
    (navigator.platform === 'MacIntel' && (navigator.maxTouchPoints || 0) > 1);
  window.miauInstallDismissed = () => {
    try { return localStorage.getItem('miau-install-dismissed') === '1'; }
    catch (_) { return false; }
  };
  window.miauDismissInstall = () => {
    try { localStorage.setItem('miau-install-dismissed', '1'); } catch (_) {}
    changed();
  };
  window.miauPromptInstall = () => {
    if (!window.miauInstallAvailable()) return;
    const event = pending;
    pending = null;
    try {
      // Must run synchronously inside the user's click.
      Promise.resolve(event.prompt()).then(() => event.userChoice).then(choice => {
        if (choice && choice.outcome === 'accepted') installed = true;
      }).catch(() => {}).finally(changed);
    } catch (_) { changed(); }
    changed();
  };
  window.addEventListener('beforeinstallprompt', event => {
    event.preventDefault();
    if (!installed) pending = event;
    changed();
  });
  window.addEventListener('appinstalled', () => {
    installed = true;
    pending = null;
    changed();
  });
})();
