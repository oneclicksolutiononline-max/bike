// Keeps every wording of what people approve in consent-texts.js, as the app shows it
// (flutter_app/assets/legal/consent). A wording someone may have agreed to is never changed:
// for a new one raise VERSION here and in flutter_app/lib/services/consents.dart, name there in
// `since` which purposes have new words, then run
//   node app/scripts/build-consents.mjs
import fs from "node:fs";
import { fileURLToPath } from "node:url";

export const VERSION = "2", LANGS = ["en", "hi", "mr", "ur"];
const at = (p) => new URL(p, import.meta.url), out = at("../consent-texts.js");
export function parse(text) {
  const all = { common: {} };
  let now = null;
  for (const line of text.trim().split("\n")) {
    const [mark, id, ...rest] = line.split(" ");
    if (mark === "@") all.common[id] = rest.join(" ");
    else if (mark === "#") all[id] = now = { title: rest.join(" ") };
    else now[mark] = [id, ...rest].join(" ");
  }
  return all;
}
export const current = () => Object.fromEntries(LANGS.map((l) => [l, parse(fs.readFileSync(at(`../../flutter_app/assets/legal/consent/${l}.txt`), "utf8"))]));
if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const { TEXTS } = fs.existsSync(out) ? await import(out.href) : { TEXTS: {} };
  // Only the newest may still be corrected, and only until it is released.
  TEXTS[VERSION] = current();
  fs.writeFileSync(out, `// Written by scripts/build-consents.mjs. What people agreed to, word for word, by version and language.\nexport const NOW = ${JSON.stringify(VERSION)};\nexport const TEXTS = ${JSON.stringify(TEXTS, null, 1)};\n`);
}
