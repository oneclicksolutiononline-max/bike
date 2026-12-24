// Shows the page in one language and sends what is written on it.
const page = document.documentElement, pick = document.getElementById("lang"), LANGS = ["en", "hi", "mr", "ur"];
function show(l) {
  page.dataset.l = page.lang = pick.value = l;
  page.dir = l === "ur" ? "rtl" : "ltr";
  if (location.hash === "#terms") document.getElementById(`terms-${l}`).scrollIntoView();
}
pick.addEventListener("change", () => show(pick.value));
const asked = new URLSearchParams(location.search).get("l");
show(LANGS.includes(asked) ? asked : (navigator.languages || []).map((l) => l.slice(0, 2)).find((l) => LANGS.includes(l)) || "en");

// Cloudflare's check that a person is writing. It is loaded only when someone begins to write.
let check;
const checkKey = () => (check ||= (async () => {
  const { check: key } = await (await fetch("/api/contact")).json();
  if (!key) return null;
  await new Promise((done, failed) => {
    const s = document.createElement("script");
    s.src = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit";
    s.onload = done;
    s.onerror = failed;
    document.head.append(s);
  });
  return key;
})().catch(() => (check = null)));
const guard = (form) => (form.guard ||= checkKey().then((key) => {
  if (key) return turnstile.render(form.querySelector(".check"), { sitekey: key, action: "contact", "response-field": false });
  // Not needed, or not to be had now: asked for again the next time.
  form.guard = null;
}));
for (const form of document.forms) {
  form.addEventListener("focusin", () => guard(form));
  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    const say = form.querySelector(".say"), button = form.querySelector("button");
    let widget;
    button.disabled = true;
    try {
      widget = await guard(form);
      const token = widget && await answered(widget);
      const res = await fetch("/api/contact", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ ...Object.fromEntries(new FormData(form)), check: token || undefined }) });
      if (!res.ok) throw new Error(String(res.status));
      form.reset();
      say.textContent = say.dataset.sent;
    } catch {
      say.textContent = say.dataset.failed;
    }
    // An answer counts once.
    if (widget) turnstile.reset(widget);
    button.disabled = false;
  });
}
/** Its answer, which can take some seconds, or a tap of the person. */
async function answered(id) {
  for (let i = 0; i < 120; i++) {
    const token = turnstile.getResponse(id);
    if (token) return token;
    await new Promise((r) => setTimeout(r, 250));
  }
}
