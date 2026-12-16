const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const handlers = {};
const storage = new Map();
const window = {
  matchMedia: () => ({matches: false}),
  addEventListener: (name, handler) => handlers[name] = handler,
  dispatchEvent: () => {}
};
const navigator = {};
vm.runInNewContext(fs.readFileSync('web/pwa-install.js', 'utf8'), {
  window, navigator, Event, Promise,
  localStorage: {getItem: k => storage.get(k), setItem: (k,v) => storage.set(k,v)}
});
(async () => {
  assert.equal(window.miauInstallAvailable(), false);
  assert.equal(window.miauAppleMobile(), false);
  navigator.userAgent = 'Mozilla/5.0 (iPhone)';
  assert.equal(window.miauAppleMobile(), true);
  navigator.userAgent = 'Mozilla/5.0 (Macintosh)';
  navigator.platform = 'MacIntel';
  navigator.maxTouchPoints = 5;
  assert.equal(window.miauAppleMobile(), true);
  navigator.maxTouchPoints = 0;
  assert.equal(window.miauAppleMobile(), false);
  let prevented = false, prompted = 0;
  const event = {
    preventDefault: () => prevented = true,
    prompt: () => { prompted++; },
    userChoice: Promise.resolve({outcome:'dismissed'})
  };
  handlers.beforeinstallprompt(event);
  assert(prevented);
  assert(window.miauInstallAvailable());
  window.miauDismissInstall();
  assert(window.miauInstallDismissed());
  assert(window.miauInstallAvailable()); // Settings still has the action.
  window.miauPromptInstall();
  assert.equal(prompted, 1);
  assert.equal(window.miauInstallAvailable(), false);
  await new Promise(resolve => setImmediate(resolve));
  handlers.beforeinstallprompt({...event, userChoice: Promise.resolve({outcome:'accepted'})});
  window.miauPromptInstall();
  await new Promise(resolve => setImmediate(resolve));
  assert(window.miauIsInstalled());
  assert.equal(window.miauInstallAvailable(), false);
  handlers.appinstalled();
  assert(window.miauIsInstalled());
  console.log('PWA native prompt checks passed.');
})().catch(error => { console.error(error); process.exitCode=1; });
