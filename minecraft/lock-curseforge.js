// Finds the same mod files on CurseForge and writes curseforge.lock.json, for the players' pack.
// Run it after lock-mods.js, then make-modpack.py. Project numbers are in curseforge-projects.json.
// A mod that isn't on CurseForge (number 0) is put into the pack itself, so its license must allow that.
const crypto = require("crypto"), fs = require("fs"), path = require("path");
const here = (p) => path.join(__dirname, p), same = (s) => s.replace(/[+ ]/g, "-").toLowerCase(); // CurseForge writes a + as -
const project = async (id) => {
  for (;;) {
    const r = await fetch("https://api.cfwidget.com/" + id, { headers: { "User-Agent": "homelab-minecraft-setup" } });
    if (r.status === 202) { await new Promise((go) => setTimeout(go, 5000)); continue; }
    if (!r.ok) throw Error(id + " -> " + r.status);
    return r.json();
  }
};
(async () => {
  const numbers = JSON.parse(fs.readFileSync(here("curseforge-projects.json"), "utf8"));
  const lock = JSON.parse(fs.readFileSync(here("mods.lock.json"), "utf8")), files = [], bundled = [];
  const folder = here("pack/overrides/mods");
  fs.rmSync(folder, { recursive: true, force: true });
  fs.mkdirSync(folder, { recursive: true });
  for (const m of lock.mods.filter((m) => m.side !== "server")) {
    if (m.curseforge) { files.push({ slug: m.slug, projectID: m.curseforge.project, fileID: m.curseforge.file, file: m.file }); continue; }
    if (numbers[m.slug] === 0) {
      const data = Buffer.from(await (await fetch(m.url)).arrayBuffer());
      if (crypto.createHash("sha512").update(data).digest("hex") !== m.sha512) throw Error("wrong checksum: " + m.file);
      fs.writeFileSync(path.join(folder, m.file), data);
      bundled.push(m.file);
      continue;
    }
    if (!numbers[m.slug]) throw Error("add the CurseForge project number of " + m.slug + " to curseforge-projects.json");
    const all = (await project(numbers[m.slug])).files.filter((f) => same(f.name) === same(m.file));
    const f = all.find((f) => f.filesize === m.size) || all[0];
    if (!f) throw Error("CurseForge has no file " + m.file);
    if (f.filesize !== m.size) console.log("note: CurseForge has its own build of " + m.file);
    files.push({ slug: m.slug, projectID: numbers[m.slug], fileID: f.id, file: m.file });
  }
  fs.writeFileSync(here("curseforge.lock.json"), JSON.stringify({ files, bundled }, null, 2) + "\n");
  console.log(files.length + " mods from CurseForge, " + bundled.length + " inside the pack");
})().catch((e) => { console.error(e.message); process.exit(1); });
