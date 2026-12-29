const token = document.querySelector('[name="cf-turnstile-response"]');
const ready = typeof ibe === 'undefined' || ibe.ready === undefined || !!ibe.ready;
return JSON.stringify({
  passed: location.origin === 'https://maldivian.aero' && !!(token && token.value) && ready,
  loaded: document.readyState === 'complete',
  // The check is normally invisible, and then nobody can tick it.
  box: !!document.querySelector('.cf-turnstile')
});
