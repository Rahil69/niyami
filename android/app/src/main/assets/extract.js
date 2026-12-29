const cfg = (function () {
  if (window.pageDefinitionConfig) return window.pageDefinitionConfig;
  const scripts = document.querySelectorAll('script:not([src])');
  for (const s of scripts) {
    const text = s.textContent || '';
    const idx = text.indexOf('"pageDefinitionConfig"');
    if (idx === -1) continue;
    const braceStart = text.indexOf('{', idx);
    if (braceStart === -1) continue;
    let depth = 0, inStr = false, esc = false, end = -1;
    for (let i = braceStart; i < text.length; i++) {
      const ch = text[i];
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
        if (depth === 0) { end = i + 1; break; }
      }
    }
    if (end === -1) continue;
    try { return JSON.parse(text.slice(braceStart, end)); } catch (e) { continue; }
  }
  return null;
})();
return cfg ? JSON.stringify(cfg) : null;