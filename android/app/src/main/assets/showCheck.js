// Leaves only Cloudflare's own box in view. The person ticks it; nothing here answers it.
const frame = document.querySelector('iframe[src*="challenges.cloudflare.com"]');
const box = document.querySelector('.cf-turnstile') || (frame && frame.parentElement);
if (!box) return false;
for (let e = box.parentElement; e; e = e.parentElement) e.classList.add('niyami-around');
box.classList.add('niyami-check');
const style = document.createElement('style');
style.textContent = `
  html, body { background: #eaecf2 !important; overflow: hidden !important; }
  body * { visibility: hidden !important; }
  .niyami-around { transform: none !important; filter: none !important; display: block !important; opacity: 1 !important; }
  .niyami-check { position: fixed !important; top: 16px; left: 0; right: 0; margin: 0 auto !important;
    display: flex !important; justify-content: center; z-index: 2147483647; }
  .niyami-check, .niyami-check * { visibility: visible !important; }`;
document.head.append(style);
window.scrollTo(0, 0);
return true;
