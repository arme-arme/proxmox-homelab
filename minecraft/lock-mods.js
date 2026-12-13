// Finds the newest fitting version of every mod in mods.txt, adds what they depend on, and writes
// mods.lock.json: exact files with checksums, so the server and all players get the same mods.
const crypto = require("crypto"), fs = require("fs"), path = require("path");
const GAME = "1.21.1", LOADER = "neoforge";
const REPLACE = { P7dR8mSH: "forgified-fabric-api" }; // Fabric API, made to work on NeoForge
const BOTH_LOADERS = new Set(["9s6osm5g", "1eAoo2KR"]); // Cloth Config and YACL: the NeoForge version also serves Fabric mods
const api = async (p) => {
  const r = await fetch("https://api.modrinth.com/v2/" + p, { headers: { "User-Agent": "homelab-minecraft-setup" } });
  if (r.status === 429) { await new Promise((go) => setTimeout(go, 15000)); return api(p); } // asked too fast
  if (!r.ok) throw Error(p + " -> " + r.status);
  return r.json();
};
// A file that is only on CurseForge. Its checksum is taken from the first download and fixed after that.
const curseforge = async (slug) => {
  const [, project, file] = slug.split(":").map(Number);
  let r;
  do {
    r = await fetch("https://api.cfwidget.com/" + project, { headers: { "User-Agent": "homelab-minecraft-setup" } });
    if (r.status === 202) await new Promise((go) => setTimeout(go, 5000));
  } while (r.status === 202);
  const p = await r.json(), f = p.files.find((f) => f.id === file);
  if (!f) throw Error(slug + " not found");
  const url = `https://edge.forgecdn.net/files/${Math.floor(file / 1000)}/${file % 1000}/${encodeURIComponent(f.name)}`;
  const d = await fetch(url);
  if (!d.ok) throw Error(url + " -> " + d.status);
  const data = Buffer.from(await d.arrayBuffer()), hash = (h) => crypto.createHash(h).update(data).digest("hex");
  return { slug: p.urls.curseforge.split("/").pop(), name: p.title.replace(/ \[.*\]$/, ""), version: f.name.replace(/\.jar$/, ""), type: f.type, file: f.name, url, size: data.length,
    sha1: hash("sha1"), sha512: hash("sha512"), curseforge: { project, file } };
};
(async () => {
  const here = __dirname, queue = fs.readFileSync(path.join(here, "mods.txt"), "utf8").split("\n")
    .map((l) => l.replace(/#.*/, "").trim()).filter(Boolean).map((l) => { const [slug, side, ...about] = l.split(/\s+/); return { slug, side, about: about.join(" ") }; });
  const done = new Map();
  queue.sort((a, b) => b.slug.startsWith("cf:") - a.slug.startsWith("cf:")); // first, so they also count for mods that need them
  while (queue.length) {
    const entry = queue.shift(), { side, why, about } = entry, [slug, from] = entry.slug.split("@"), loader = from || LOADER;
    if (from && side !== "client") throw Error(slug + ": Fabric mods are for players only");
    if (slug.startsWith("cf:")) { done.set(slug, { ...(await curseforge(slug)), side, about }); continue; }
    const p = await api("project/" + (REPLACE[slug] || slug));
    if ([...done.values()].some((m) => m.curseforge && m.slug === p.slug)) continue;
    const old = done.get(p.id);
    if (old) { if (old.side !== side) old.side = "both"; continue; }
    const all = await api(`project/${p.id}/version?loaders=["${loader}"]&game_versions=["${GAME}"]`);
    const v = all.find((x) => x.version_type === "release") || all[0];
    if (!v && why) { console.log(`note: ${why} lists ${p.slug}, which has no ${loader} version`); continue; } // the test start shows if it matters
    if (!v) throw Error(`${slug} has no version for ${GAME}`);
    const f = v.files.find((x) => x.primary) || v.files[0];
    done.set(p.id, { slug: p.slug, name: p.title, version: v.version_number, type: v.version_type, side, about, needed_by: why,
      file: f.filename, url: f.url, size: f.size, sha1: f.hashes.sha1, sha512: f.hashes.sha512 });
    for (const d of v.dependencies) if (d.dependency_type === "required" && d.project_id) queue.push({ slug: d.project_id + (from && !REPLACE[d.project_id] && !BOTH_LOADERS.has(d.project_id) ? "@fabric" : ""), side, why: p.slug });
  }
  const mods = [...done.values()].sort((a, b) => a.slug.localeCompare(b.slug));
  fs.writeFileSync(path.join(here, "mods.lock.json"), JSON.stringify({ game: GAME, loader: LOADER, loader_version: "21.1.268", mods }, null, 2) + "\n");
  for (const m of mods) console.log(`${m.side.padEnd(7)}${m.slug.padEnd(26)}${m.version.padEnd(30)}${m.type.padEnd(8)}${(m.size / 1e6).toFixed(1)} MB${m.needed_by ? "  (needed by " + m.needed_by + ")" : ""}`);
  console.log("server files: " + (mods.filter((m) => m.side !== "client").reduce((a, m) => a + m.size, 0) / 1e6).toFixed(0) + " MB");
})().catch((e) => { console.error(e.message); process.exit(1); });
