const html = document.documentElement.outerHTML;
const at = html.indexOf('ibe.init(');
if (at === -1) return null;
function walk(start) {
  const braceStart = html.indexOf('{', start);
  if (braceStart === -1) return null;
  let depth = 0, inStr = false, esc = false;
  for (let i = braceStart; i < html.length; i++) {
    const ch = html[i];
    if (inStr) {
      if (esc) { esc = false; continue; }
      if (ch === '\\') { esc = true; continue; }
      if (ch === '"') inStr = false;
      continue;
    }
    if (ch === '"') { inStr = true; continue; }
    if (ch === '{') depth++;
    else if (ch === '}') {
      depth--;
      if (depth === 0) return { text: html.slice(braceStart, i + 1), end: i + 1 };
    }
  }
  return null;
}
const a = walk(at);
if (!a) return null;
const b = walk(a.end);
if (!b) return null;
try {
  return JSON.stringify({ airports: JSON.parse(a.text), routes: JSON.parse(b.text) });
} catch (e) { return null; }