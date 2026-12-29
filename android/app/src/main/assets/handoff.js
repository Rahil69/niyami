// This runs only after explicit review and hold confirmation.
if (!["https://book.maldivian.aero", "https://maldivian.aero"].includes(location.origin)) return "other";
if (/already in progress|already processing/i.test(document.body?.innerText || "")) return "pending";
if (window.pageDefinitionConfig?.pageId === "PURC" ||
    location.pathname.includes("AddDynamicCatalogSelectionToTripPlan")) return "review";

const terms = document.querySelector("#terms_agree");
const submit = document.querySelector("#form-submit");
if (terms && location.pathname.includes("/EXTMPI/")) {
  if (!window.niyamiSubmitted) {
    if (!terms.checked) terms.click();
    if (terms.checked && submit && !submit.disabled) {
      window.niyamiSubmitted = true;
      submit.click();
    }
  }
  return "terms";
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
  }
}
return "waiting";