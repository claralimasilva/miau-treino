// A new version waits until all existing tabs are closed. Never force a reload
// or skipWaiting while a workout may be in progress.
if ('serviceWorker' in navigator && window.isSecureContext) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register(new URL('miau-sw.js', document.baseURI), {
      updateViaCache: 'none'
    }).catch(error => console.warn('Cache offline indisponível:', error));
  });
}
