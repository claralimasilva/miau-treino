// The browser never receives the private VAPID key or a server secret.
(() => {
  const cacheName = 'miau-treino-push-consent-v1';
  const scope = new URL('./', document.baseURI).href;
  const key = new URL('__push_consent__', scope).href;
  // Date keys are scoped to this installation. A separate correction key
  // takes precedence even if a queued notification click arrives afterward.
  const attendanceCache = 'miau-treino-attendance-v1:' + scope;
  const attendancePrefix = new URL('__attendance__/', scope).href;
  window.miauAttendanceDecisions = async () => {
    if (!('caches' in window)) return '{}';
    const cache = await caches.open(attendanceCache);
    const decisions = {};
    for (const {url} of await cache.keys()) {
      if (!url.startsWith(attendancePrefix)) continue;
      const [kind, day] = url.slice(attendancePrefix.length).split('/');
      if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) continue;
      if (kind === 'corrected') decisions[day] = false;
      if (kind === 'absent' && !(day in decisions)) decisions[day] = true;
    }
    return JSON.stringify(decisions);
  };
  window.miauCorrectAttendance = async day => {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) throw new Error('invalid-day');
    await (await caches.open(attendanceCache))
      .put(attendancePrefix + 'corrected/' + day, new Response('1'));
  };
  window.miauClearAttendance = async () => {
    if ('caches' in window) await caches.delete(attendanceCache);
  };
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
  // The active worker consumes the pending click once, across app windows.
  let gymiauNoticeListener = null;
  navigator.serviceWorker?.addEventListener('message', async event => {
    try {
      const reg = await registration();
      if (event.source !== reg.active) return;
      if (event.data?.type === 'MIAU_ATTENDANCE_CHANGED') {
        window.dispatchEvent(new Event('miau-attendance-changed'));
      } else if (event.data?.type === 'GYMIAU_NOTICE_AVAILABLE') {
        gymiauNoticeListener?.();
      }
    } catch (_) {}
  });
  window.miauSetGymiauNoticeListener = callback => { gymiauNoticeListener = callback; };
  window.miauTakeGymiauNotice = async () => {
    try {
      const reg = await registration();
      const channel = new MessageChannel();
      return await new Promise(resolve => {
        const timer = setTimeout(() => { channel.port1.close(); resolve('null'); }, 3000);
        channel.port1.onmessage = event => {
          clearTimeout(timer);
          channel.port1.close();
          resolve(JSON.stringify(event.data ?? null));
        };
        reg.active.postMessage({type: 'GYMIAU_TAKE_NOTICE'}, [channel.port2]);
      });
    } catch (_) { return 'null'; }
  };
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
    await cache.put(key, new Response(JSON.stringify({id, expires, epoch: crypto.randomUUID()}), {
      headers: {'Content-Type': 'application/json'}
    }));
  };
  const socialKey = new URL('__gymcats_push_consent_v1__',scope).href;
  const clickKey = new URL('__gymcats_notice_click_v1__',scope).href;
  const epochKey = new URL('__gymcats_push_epoch_v1__',scope).href;
  async function socialCommand(data){
    const reg=await registration();
    const channel=new MessageChannel();
    return await new Promise(resolve=>{
      const timer=setTimeout(()=>{channel.port1.close();resolve(null);},3000);
      channel.port1.onmessage=event=>{clearTimeout(timer);channel.port1.close();resolve(event.data);};
      reg.active.postMessage(data,[channel.port2]);
    });
  }
  window.miauGymcatsPushState=async owner=>{
    try{
      const reg=await registration();
      if(Notification.permission!=='granted'||!await reg.pushManager.getSubscription())return '';
      return (await socialCommand({type:'GYMIAU_STATE',owner}))||'';
    }catch(_){return '';}
  };
  window.miauGymcatsPushSubscribe=async (publicKey,owner)=>{
    // Existing subscription transport is shared, never its consent record.
    const raw=await window.miauPushSubscribe(publicKey);
    const epoch=await socialCommand({type:'GYMIAU_PREPARE',owner});
    if(!epoch)throw new Error('not-ready');
    return JSON.stringify({...JSON.parse(raw),epoch});
  };
  window.miauGymcatsPushCommit=async (owner,id,expires,epoch)=>{
    const reg=await registration();
    if(!await reg.pushManager.getSubscription())return false;
    return (await socialCommand({type:'GYMIAU_COMMIT',owner,id,expires,epoch}))===true;
  };
  async function unsubscribeIfUnused(){
    const cache=await caches.open(cacheName);
    const reminder=await consent();
    const stored=await cache.match(socialKey);
    const social=stored?await stored.json():null;
    if((reminder&&Date.parse(reminder.expires)>Date.now())||(social&&Date.parse(social.expires)>Date.now()))return;
    const reg=await registration();
    const sub=await reg.pushManager.getSubscription();
    if(sub)await sub.unsubscribe();
  }
  async function clearSocial(){
    try{if(await socialCommand({type:'GYMIAU_CLEAR'})===true)return;}catch(_){}
    // Fail closed locally even when an older worker does not support commands.
    const cache=await caches.open(cacheName);
    await cache.put(epochKey,new Response(JSON.stringify({epoch:crypto.randomUUID(),owner:null})));
    await cache.delete(socialKey);await cache.delete(clickKey);
  }
  window.miauGymcatsPushStop=async()=>{
    try{await clearSocial();await unsubscribeIfUnused();}catch(_){}
  };
  window.miauPushStopReminder=async()=>{
    try{await (await caches.open(cacheName)).delete(key);await unsubscribeIfUnused();}catch(_){}
  };
  window.miauPushStop = async () => {
    try { await clearSocial(); } catch (_) {}
    // Clear worker consent even offline; browser unsubscribe is best effort.
    try { await (await caches.open(cacheName)).delete(key); } catch (_) {}
    try {
      const reg = await registration();
      const sub = await reg.pushManager.getSubscription();
      if (sub) await sub.unsubscribe();
    } catch (_) {}
  };
})();
