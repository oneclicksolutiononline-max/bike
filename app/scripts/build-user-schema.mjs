// Writes user_schema.js from schema.sql, so the Worker can create a person's database.
import fs from "node:fs";
const dir = new URL("../", import.meta.url);
export function statements(sql) {
  return sql.replace(/--.*$/gm, "").split(";").map((s) => s.trim().replace(/\s+/g, " ")).filter((s) => /^CREATE /i.test(s));
}
export function render(sql) {
  return `// Generated from schema.sql by scripts/build-user-schema.mjs. Do not edit.\nexport const USER_SCHEMA = ${JSON.stringify(statements(sql), null, 2)};\n`;
}
if (import.meta.url === `file://${process.argv[1]}`) {
  fs.writeFileSync(new URL("user_schema.js", dir), render(fs.readFileSync(new URL("schema.sql", dir), "utf8")));
}
