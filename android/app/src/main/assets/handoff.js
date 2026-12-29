// This runs only after explicit review and hold confirmation.
if (!["https://book.maldivian.aero", "https://maldivian.aero"].includes(location.origin)) return "other";
if (/already in progress|already processing/i.test(document.body?.innerText || "")) return "pending";
const engine = window.pageDefinitionConfig;
// An engine page in answer to the booking means that it wasn't taken. Its errors say why.
if (engine?.pageId && location.pathname.includes("/BookTripPlan.action")) {
  const errors = engine.pageData?.errorList?.globalErrors || {};
  const said = ["E", "F"].flatMap(k => errors[k] || []).map(e => e?.localizedMessage || e?.message || "").filter(Boolean);
  return "refused " + said.join(" ").replace(/<[^>]*>/g, " ").slice(0, 200);
}
if (engine?.pageId === "PURC" ||
    location.pathname.includes("AddDynamicCatalogSelectionToTripPlan")) return "review";

const terms = document.querySelector("#terms_agree");
const pay = document.querySelector("#form-submit");
if (terms && location.pathname.includes("/EXTMPI/")) {
  // #form-submit is the form, which can't be clicked. The page tells the airline first and only then
  // goes on to the bank, but not until its own script is ready, which is when it shows itself.
  if (!pay || document.readyState === "loading" || document.querySelector("#mpi-content.invisible")) return "terms loading";
  const tries = window.niyamiTries || 0;
  const button = document.querySelector("#btn-submit");
  // Its button works again when the airline couldn't be told. Nothing is charged here.
  if (tries < 3 && !(button && button.disabled) && Date.now() - (window.niyamiTried || 0) > 5000) {
    window.niyamiTries = tries + 1;
    window.niyamiTried = Date.now();
    if (!terms.checked) terms.click();
    pay.requestSubmit();
  }
  return "terms sent " + window.niyamiTries;
}

// Forward the airline's signed form unchanged. Never submit the booking form.
if (!window.niyamiSubmitted && location.pathname.includes("/BookTripPlan.action")) {
  const form = Array.from(document.forms).find(f => {
    const action = new URL(f.action);
    return action.origin === "https://maldivian.aero" &&
      action.pathname === "/EXTMPI/payment.action" && f.method.toLowerCase() === "post";
  });
  if (form) {
    window.niyamiSubmitted = true;
    form.requestSubmit ? form.requestSubmit() : form.submit();
    return "forwarding";
  }
}
return location.origin === "https://maldivian.aero" ? "airline" : "waiting";
