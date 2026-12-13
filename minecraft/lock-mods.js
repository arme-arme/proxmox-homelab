// Finds the newest fitting version of every mod in mods.txt, adds what they depend on, and writes
// mods.lock.json: exact files with checksums, so the server and all players get the same mods.
const fs = require("fs"), path = require("path");
const GAME = "1.21.1", LOADER = "neoforge";
const api = async (p) => {
  const r = await fetch("https://api.modrinth.com/v2/" + p, { headers: { "User-Agent": "homelab-minecraft-setup" } });
  if (!r.ok) throw Error(p + " -> " + r.status);
  return r.json();
};
(async () => {
  const here = __dirname, queue = fs.readFileSync(path.join(here, "mods.txt"), "utf8").split("\n")
    .map((l) => l.replace(/#.*/, "").trim()).filter(Boolean).map((l) => { const [slug, side, ...about] = l.split(/\s+/); return { slug, side, about: about.join(" ") }; });
  const done = new Map();
  while (queue.length) {
    const { slug, side, why, about } = queue.shift();
    const p = await api("project/" + slug);
    const old = done.get(p.id);
    if (old) { if (old.side !== side) old.side = "both"; continue; }
    const all = await api(`project/${p.id}/version?loaders=["${LOADER}"]&game_versions=["${GAME}"]`);
    const v = all.find((x) => x.version_type === "release") || all[0];
    if (!v) throw Error(`${slug} has no version for ${GAME}`);
    const f = v.files.find((x) => x.primary) || v.files[0];
    done.set(p.id, { slug: p.slug, name: p.title, version: v.version_number, type: v.version_type, side, about, needed_by: why,
      file: f.filename, url: f.url, size: f.size, sha1: f.hashes.sha1, sha512: f.hashes.sha512 });
    for (const d of v.dependencies) if (d.dependency_type === "required" && d.project_id) queue.push({ slug: d.project_id, side, why: p.slug });
  }
  const mods = [...done.values()].sort((a, b) => a.slug.localeCompare(b.slug));
  fs.writeFileSync(path.join(here, "mods.lock.json"), JSON.stringify({ game: GAME, loader: LOADER, loader_version: "21.1.268", mods }, null, 2) + "\n");
  for (const m of mods) console.log(`${m.side.padEnd(7)}${m.slug.padEnd(26)}${m.version.padEnd(30)}${m.type.padEnd(8)}${(m.size / 1e6).toFixed(1)} MB${m.needed_by ? "  (needed by " + m.needed_by + ")" : ""}`);
  console.log("server files: " + (mods.filter((m) => m.side !== "client").reduce((a, m) => a + m.size, 0) / 1e6).toFixed(0) + " MB");
})().catch((e) => { console.error(e.message); process.exit(1); });
