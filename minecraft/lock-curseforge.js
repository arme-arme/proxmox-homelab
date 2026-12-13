// Finds the same mod files on CurseForge (same name and size as in mods.lock.json)
// and writes curseforge.lock.json. Run it after lock-mods.js, then make-modpack.py.
const fs = require("fs"), path = require("path");
const PROJECTS = { // CurseForge project numbers
  appleskin: 248787, balm: 531761, clumps: 256717, "farmers-delight": 398521, "ferrite-core": 429235, jade: 324717, jei: 238222,
  lithium: 360438, mekanism: 268560, "mekanism-additions": 345425, "mekanism-generators": 268566, "mekanism-tools": 268567,
  mezzconfig: 1689768, modernfix: 790626, "mouse-tweaks": 60089, "sophisticated-backpacks": 422301, "sophisticated-core": 618298,
  waystones: 245755, "xaeros-minimap": 263420, "xaeros-world-map": 317780,
};
(async () => {
  const lock = JSON.parse(fs.readFileSync(path.join(__dirname, "mods.lock.json"), "utf8")), files = [];
  for (const m of lock.mods.filter((m) => m.side !== "server")) {
    if (!PROJECTS[m.slug]) throw Error("add the CurseForge project number of " + m.slug);
    const r = await fetch("https://api.cfwidget.com/" + PROJECTS[m.slug], { headers: { "User-Agent": "homelab-minecraft-setup" } });
    if (!r.ok) throw Error(m.slug + " -> " + r.status);
    // CurseForge writes a + in file names as -
    const f = (await r.json()).files.find((f) => f.name.replace(/\+/g, "-") === m.file.replace(/\+/g, "-") && f.filesize === m.size);
    if (!f) throw Error("CurseForge has no identical file for " + m.file);
    files.push({ slug: m.slug, projectID: PROJECTS[m.slug], fileID: f.id, file: m.file });
  }
  fs.writeFileSync(path.join(__dirname, "curseforge.lock.json"), JSON.stringify(files, null, 2) + "\n");
  console.log(files.length + " mods found on CurseForge");
})().catch((e) => { console.error(e.message); process.exit(1); });
