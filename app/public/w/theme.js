// Before anything is drawn, so that the page never flashes in the other colours.
(() => {
  const t = localStorage.getItem("mb_theme"), l = localStorage.getItem("mb_language");
  document.documentElement.dataset.theme = t === "dark" || (t !== "light" && matchMedia("(prefers-color-scheme: dark)").matches) ? "dark" : "light";
  if (l === "ur") document.documentElement.dir = "rtl";
})();
