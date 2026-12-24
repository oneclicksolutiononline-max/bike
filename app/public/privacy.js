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
for (const form of document.forms) {
  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    const say = form.querySelector(".say"), button = form.querySelector("button");
    button.disabled = true;
    try {
      const res = await fetch("/api/contact", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(Object.fromEntries(new FormData(form))) });
      if (!res.ok) throw new Error(String(res.status));
      form.reset();
      say.textContent = say.dataset.sent;
    } catch {
      say.textContent = say.dataset.failed;
    }
    button.disabled = false;
  });
}
