// Fireflies over the lake. They rest while the tab is hidden. Chosen on purpose, so they also fly when
// Windows animations are off (they are, for speed). Remove this file to be without them.
(() => {
  if (document.getElementById("fireflies")) return;
  const canvas = document.createElement("canvas");
  canvas.id = "fireflies";
  canvas.setAttribute("aria-hidden", "true");
  document.body.appendChild(canvas);
  const ctx = canvas.getContext("2d");
  const flies = Array.from({ length: 24 }, () => ({ x: Math.random(), y: 0.3 + Math.random() * 0.66, phase: Math.random() * 6.28, speed: 0.7 + Math.random() * 0.6 }));
  const size = () => { canvas.width = innerWidth; canvas.height = innerHeight; };
  size();
  addEventListener("resize", size);

  // One glowing dot, drawn once and then only copied
  const dot = document.createElement("canvas");
  dot.width = dot.height = 26;
  const d = dot.getContext("2d"), glow = d.createRadialGradient(13, 13, 0, 13, 13, 13);
  glow.addColorStop(0, "rgba(255,232,160,1)");
  glow.addColorStop(0.2, "rgba(255,210,120,.55)");
  glow.addColorStop(1, "rgba(255,190,90,0)");
  d.fillStyle = glow;
  d.fillRect(0, 0, 26, 26);

  let last = 0;
  function draw(t) {
    requestAnimationFrame(draw);
    if (t - last < 33) return; // 30 pictures a second are enough
    last = t;
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    for (const f of flies) {
      const light = Math.sin((t / 1500) * f.speed + f.phase * 3);
      if (light <= 0) continue;
      ctx.globalAlpha = light * 0.75;
      ctx.drawImage(dot, f.x * canvas.width + Math.sin(t / 3300 + f.phase) * 60 - 13, f.y * canvas.height + Math.cos(t / 2900 + f.phase) * 36 - 13);
    }
  }
  requestAnimationFrame(draw);
})();
