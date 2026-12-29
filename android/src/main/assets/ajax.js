const body = new URLSearchParams();
for (const [k, v] of Object.entries(fields)) body.append(k, v);
const resp = await fetch(url, {
  method: 'POST',
  credentials: 'include',
  headers: { 'X-Requested-With': 'XMLHttpRequest', 'Accept': 'application/json' },
  body
});
const text = await resp.text();
return JSON.stringify({ status: resp.status, text });