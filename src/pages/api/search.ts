// src/pages/api/search.ts
import type { APIRoute } from 'astro';
import { getOrCreate } from '../../lib/session';
import { waitForPage, remember } from '../../lib/engine';

export const prerender = false;

export const POST: APIRoute = async ({ request }) => {
  const raw = await request.text();
  if (!raw.trim()) {
    return new Response(
      JSON.stringify({ error: 'Request body is empty; expected a JSON search payload.' }),
      { status: 400, headers: { 'content-type': 'application/json' } }
    );
  }

  let body: any;
  try {
    body = JSON.parse(raw);
  } catch {
    return new Response(
      JSON.stringify({ error: 'Request body is not valid JSON.' }),
      { status: 400, headers: { 'content-type': 'application/json' } }
    );
  }

  const s = await getOrCreate(body.sessionId ?? 'default');

  await s.page.goto('https://maldivian.aero/', { waitUntil: 'domcontentloaded' });

  // ── Diagnostic: record what actually loaded before we wait. ──
  await s.page.waitForTimeout(3000);
  const home = await s.page.evaluate(() => ({
    url: location.href,
    title: document.title,
    hasIbe: typeof (window as any).ibe,
    ibeReady: (window as any).ibe?.ready ?? null,
    turnstile: !!(document.querySelector('[name="cf-turnstile-response"]') as HTMLInputElement)?.value,
    bodyStart: (document.body?.innerText ?? '').slice(0, 300),
  }));
  console.log('[search] homepage state:', home);
  // ────────────────────────────────────────────────────────────

  // Wait for ibe.ready + Turnstile token. If this times out, the homepage
  // is likely showing a Cloudflare challenge — open with headless:false to see.
  await s.page.waitForFunction(
    () => {
      const tok = (document.querySelector('[name="cf-turnstile-response"]') as HTMLInputElement | null)?.value;
      return (window as any).ibe?.ready === true && !!tok && tok.length > 0;
    },
    undefined,
    { timeout: 90_000 }
  );

  await s.page.evaluate(
    ({ origin, destination, depart, ret, adults, children, infants, nationality, tripType }) => {
      const f = document.querySelector('#ibe-search') as HTMLFormElement;
      (f.querySelector('[name="tid"]') as HTMLInputElement).value = tripType;
      (f.querySelector('[name="seldcity1"]') as HTMLInputElement).value = origin;
      (f.querySelector('[name="selacity1"]') as HTMLInputElement).value = destination;
      (f.querySelector('[name="selddate1"]') as HTMLInputElement).value = depart;
      if (ret) (f.querySelector('[name="seladate1"]') as HTMLInputElement).value = ret;
      (f.querySelector('[name="seladults"]') as HTMLInputElement).value = adults;
      (f.querySelector('[name="selchildren"]') as HTMLInputElement).value = children;
      (f.querySelector('[name="selinfants"]') as HTMLInputElement).value = infants;
      (f.querySelector('[name="selnationality"]') as HTMLInputElement).value = nationality;
      f.submit();
    },
    {
      origin: body.origin,
      destination: body.destination,
      depart: body.depart,
      ret: body.ret ?? null,
      adults: String(body.adults ?? 1),
      children: String(body.children ?? 0),
      infants: String(body.infants ?? 0),
      nationality: body.nationality ?? 'MV',
      tripType: body.tripType === 'sb' ? 'tid_sb' : 'tid_ow',
    }
  );

  // The reply auto-submits redirect_form to the engine; land on FPOW or FDCT.
  const p = await waitForPage(s.page, ['FPOW', 'FDCT'], 30_000);
  remember(s, p);
  return new Response(JSON.stringify(p), {
    headers: { 'content-type': 'application/json' },
  });
};
