// The browser never receives the private VAPID key or a server secret.
(() => {
  const cacheName = 'miau-treino-push-consent-v1';
  const scope = new URL('./', document.baseURI).href;
  const key = new URL('__push_consent__', scope).href;
  const reminderEpochKey = new URL('__push_reminder_epoch_v2__',scope).href;
  const revokedPrefix=new URL('__push_reminder_revoked_v2__/',scope).href;
  const reminderUuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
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
    if(await reminderCommand({type:'MIAU_ATTENDANCE_CORRECT',day})===true)return;
    await (await caches.open(attendanceCache)).put(attendancePrefix+'corrected/'+day,new Response('1'));
  };
  window.miauClearAttendance = async () => {
    if(await reminderCommand({type:'MIAU_ATTENDANCE_CLEAR'})===true)return;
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
    const value=response?await response.json():null;
    if(reminderUuid.test(value?.epoch||'')&&await cache.match(revokedPrefix+value.epoch))return null;
    if(value?.owner){
      const marker=await reminderMarker(cache);
      if(marker?.owner!==value.owner||marker?.epoch!==value.epoch)return null;
    }
    return value;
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
  // Read-only account-scoped status for the optional onboarding notice.
  // Legacy receipts have no owner; do not infer their account.
  window.miauReminderNoticeState = async owner => {
    if (!reminderUuid.test(owner || '')) return '';
    try {
      const reg = await registration();
      const value = await consent();
      const sub = await reg.pushManager.getSubscription();
      if (!sub || Notification.permission !== 'granted' ||
          !value || value.owner !== owner || !reminderUuid.test(value.id || '') ||
          !(Date.parse(value.expires) > Date.now())) return '';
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
  // Only the active worker can write a modern attendance receipt. Its queue
  // serializes generation changes, click processing, and correction.
  async function reminderCommand(data){
    try{
      const reg=await navigator.serviceWorker?.getRegistration(scope);
      if(!reg?.active||reg.scope!==scope)return null;
      const channel=new MessageChannel();
      return await new Promise(resolve=>{
        const timer=setTimeout(()=>{channel.port1.close();resolve(null)},2000);
        channel.port1.onmessage=event=>{clearTimeout(timer);channel.port1.close();resolve(event.data)};
        reg.active.postMessage(data,[channel.port2]);
      });
    }catch(_){return null;}
  }
  window.miauPrepareReminder=async owner=>{
    const value=await reminderCommand({type:'MIAU_REMINDER_PREPARE',owner});
    if(typeof value!=='string')throw new Error('update-required');
    return value;
  };
  window.miauPushCommit=async (id,expires,revision,owner,epoch)=>{
    const reg=await registration();
    if(!await reg.pushManager.getSubscription())throw new Error('no-subscription');
    if(await reminderCommand({type:'MIAU_REMINDER_COMMIT',id,expires,revision:revision??null,owner,epoch})!==true)
      throw new Error('stale-consent');
  };
  async function reminderMarker(cache){
    const r=await cache.match(reminderEpochKey);return r?await r.json():null;
  }
  async function fallbackReminderRevoke(cache,expected){
    // The fallback may overlap a new prepare. Write a tombstone for the
    // specific operation only, never change the shared current-epoch marker.
    if(reminderUuid.test(expected?.epoch||'')){
      await cache.put(revokedPrefix+expected.epoch,new Response(JSON.stringify(Date.now()+31*86400000)));
    }
    // Legacy workers ignore tombstones; remove only the known legacy receipt.
    // Modern receipts remain invalid via their tombstone even if delete fails.
    const raw=await cache.match(key),value=raw?await raw.json():null;
    const marker=await reminderMarker(cache);
    if(value&&!value.owner&&!marker&&(!expected||value.epoch===expected.epoch))await cache.delete(key);
  }
  window.miauCancelReminder=async (owner,epoch)=>{
    const answer=await reminderCommand({type:'MIAU_REMINDER_CANCEL',owner,epoch});
    if(answer===null)await fallbackReminderRevoke(await caches.open(cacheName),{owner,epoch});
  };
  async function clearReminder(){
    const cache=await caches.open(cacheName),marker=await reminderMarker(cache);
    const raw=await cache.match(key),receipt=raw?await raw.json():null;
    const expected=marker?.owner?marker:receipt;
    if(await reminderCommand({type:'MIAU_REMINDER_CLEAR'})===true)return;
    await fallbackReminderRevoke(cache,expected);
  }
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
    const marker=await reminderMarker(cache);
    const pending=marker?.owner&&reminderUuid.test(marker.epoch)&&!await cache.match(revokedPrefix+marker.epoch);
    const stored=await cache.match(socialKey);
    const social=stored?await stored.json():null;
    if(pending||(reminder&&Date.parse(reminder.expires)>Date.now())||(social&&Date.parse(social.expires)>Date.now()))return;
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
    try{await clearReminder();await unsubscribeIfUnused();}catch(_){}
  };
  window.miauPushStop = async () => {
    // Revoke reminder immediately, before unrelated social cleanup.
    try { await clearReminder(); } catch (_) {}
    try { await clearSocial(); } catch (_) {}
    try { await unsubscribeIfUnused(); } catch (_) {}
  };
})();
