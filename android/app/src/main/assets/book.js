// Books from the airline's own page, as its button does, so that its cookies and origin go along.
if (location.origin !== "https://book.maldivian.aero" || !document.body) return "elsewhere";
const form = document.createElement("form");
form.method = "post";
form.action = action;
form.acceptCharset = "iso-8859-1";
form.style.display = "none";
for (const [name, value] of Object.entries(fields)) {
  const input = document.createElement("input");
  input.type = "hidden";
  input.name = name;
  input.value = value;
  form.appendChild(input);
}
document.body.appendChild(form);
HTMLFormElement.prototype.submit.call(form);
return "sent";
