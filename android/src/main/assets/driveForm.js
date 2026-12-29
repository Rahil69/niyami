const $ = window.jQuery;
const radio = document.querySelector(tidRadio);
if (radio) radio.click();
const dep = document.getElementById('seldcity1');
const arr = document.getElementById('selacity1');
if (dep) { dep.value = origin; if ($) $(dep).trigger('change'); }
if (arr) { arr.value = dest; if ($) $(arr).trigger('change'); }
const nat = document.getElementById('selnationality');
if (nat) { nat.value = nationality; if ($) $(nat).trigger('change'); }
// Passenger counts are Bootstrap TouchSpin inputs — set value + change.
const pax = { seladults: adults, selchildren: children, selinfants: infants };
for (const id in pax) {
  const el = document.getElementById(id);
  if (el) { el.value = pax[id]; if ($) $(el).trigger('change'); }
}
const d1 = document.getElementById('selddate1');
if (d1) { d1.value = depart; if ($) $(d1).trigger('change'); }
if (ret) {
  const d2 = document.getElementById('seladate1');
  if (d2) { d2.value = ret; if ($) $(d2).trigger('change'); }
}
return JSON.stringify({
  dep: dep ? dep.value : '',
  arr: arr ? arr.value : '',
  date: d1 ? d1.value : ''
});