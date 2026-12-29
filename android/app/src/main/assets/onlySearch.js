// The page has a form each for searching, managing a booking and checking in, and runs a security
// check for each of them at once. Only the search is used here, so slow phones do its check alone.
// The site itself skips the check of a form that isn't there.
const leave = () => ['ibe-myb', 'ibe-ssci'].forEach((id) => {
  const form = document.getElementById(id);
  if (form) form.remove();
});
if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', leave);
else if (document.readyState === 'interactive') leave();
