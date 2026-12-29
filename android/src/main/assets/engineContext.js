const html = document.documentElement.outerHTML;
let requestParameters = null;
const rp = html.match(/"requestParameters"\s*:\s*(\{[^{}]*\})/);
if (rp) { try { requestParameters = JSON.parse(rp[1]); } catch (e) { /* ignore */ } }
const js = html.match(/;jsessionid=([A-Za-z0-9!._-]+)/);
return JSON.stringify({ requestParameters, jsessionid: js ? js[1] : null });