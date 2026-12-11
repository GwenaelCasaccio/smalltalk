// Maquettes du thème « Monolithe » : barre de navigation, variante, zoom, icônes en pixel art.
// Aucune dépendance, rien de chargé du réseau.

(function () {
  "use strict";

  // ---- Icônes : cartes 16×16, une lettre par pixel, couleurs prises dans le thème ----
  // # encre, w papier, g face, d ombre, l clair, y jaune (focus), r danger, . transparent
  const COLORS = {
    "#": "var(--icon-ink)",
    w: "var(--icon-paper)",
    g: "var(--icon-face)",
    d: "var(--icon-shade)",
    l: "var(--icon-light)",
    m: "var(--icon-mid)",
    y: "var(--icon-yellow)",
    r: "var(--icon-red)",
    h: "var(--icon-hi)",
  };

  const ICONS = {
    // monolithe : la dalle noire, sa tranche, une bande jaune
    logo: [
      "................",
      "......#########.",
      ".....#hhhhhhh##.",
      "....#########d#.",
      "....#########d#.",
      "....#########d#.",
      "....#hhhhhhh#d#.",
      "....#########d#.",
      "....#########d#.",
      "....#########d#.",
      "....#########d#.",
      "....#########d#.",
      "....#########d#.",
      "....##########..",
      "................",
      "................",
    ],
    workspace: [
      "................",
      ".##########.....",
      ".#wwwwwwww##....",
      ".#w#####ww#w#...",
      ".#wwwwwwww####..",
      ".#w#######www#..",
      ".#wwwwwwwwwww#..",
      ".#w#####wwwww#..",
      ".#wwwwwwwwwww#..",
      ".#w########ww#..",
      ".#wwwwwwwwwy#...",
      ".#w####wwwy#....",
      ".#wwwwwwwyy#....",
      ".#wwwwwww##w#...",
      ".############...",
      "................",
    ],
    browser: [
      "................",
      "################",
      "#yyyyyyyyyyyyyy#",
      "################",
      "#wwww#wwww#wwww#",
      "####w#####w#ww##",
      "#wwww#wwww#wwww#",
      "#wwww#wwww#wwww#",
      "#wwww#wwww#wwww#",
      "################",
      "#wwwwwwwwwwwwww#",
      "#w#####wwwwwwww#",
      "#wwww######wwww#",
      "#w####wwwwwwwww#",
      "################",
      "................",
    ],
    transcript: [
      "................",
      "..###########...",
      ".#lllllllllll#..",
      ".#############..",
      "..#wwwwwwwww#...",
      "..#w#####www#...",
      "..#wwwwwwwww#...",
      "..#w#######w#...",
      "..#wwwwwwwww#...",
      "..#w####wwww#...",
      "..#wwwwwwwww#...",
      "..#w######ww#...",
      ".#############..",
      ".#lllllllllll#..",
      "..###########...",
      "................",
    ],
    shell: [
      "................",
      "################",
      "#gggggggggg#r#r#",
      "################",
      "################",
      "##w#############",
      "###w############",
      "####w###########",
      "###w############",
      "##w###wwww######",
      "################",
      "################",
      "################",
      "################",
      "................",
      "................",
    ],
    inspector: [
      "................",
      "....#####.......",
      "...#wwwww#......",
      "..#ww#www##.....",
      ".#ww#wwwwww#....",
      ".#w#wwwwwww#....",
      ".#wwwwwwwww#....",
      ".#wwwwwwwww#....",
      "..#wwwwwww#.....",
      "...#wwwww##.....",
      "....#####d##....",
      "..........###...",
      "...........###..",
      "............###.",
      ".............##.",
      "................",
    ],
    debugger: [
      "................",
      "......#..#......",
      ".......##.......",
      "#....######....#",
      ".#..#yyyyyy#..#.",
      "..###y#yy#y###..",
      "....#yyyyyy#....",
      "#####y####y#####",
      "....#yyyyyy#....",
      "..###y####y###..",
      ".#..#yyyyyy#..#.",
      "#....#yyyy#....#",
      "......####......",
      "................",
      "................",
      "................",
    ],
    objects: [
      "................",
      "....########....",
      "..##wwwwwwww##..",
      ".#wwwwwwwwwwww#.",
      ".##wwwwwwwwww##.",
      ".#g##########g#.",
      ".#gggggggggggg#.",
      ".##gggggggggg##.",
      ".#g##########g#.",
      ".#gggggggggggg#.",
      ".##gggggggggg##.",
      ".#d##########d#.",
      ".#dddddddddddd#.",
      "..##dddddddd##..",
      "....########....",
      "................",
    ],
    worlds: [
      "................",
      ".......######...",
      "......#wwwww##..",
      ".....######w#...",
      ".....#wwww#w#...",
      "..######ww##....",
      ".#yyyyy##w#.....",
      "######y#ww#.....",
      "#yyyy#y####.....",
      "#yyyy#y#........",
      "#yyyy##.........",
      "######..........",
      "................",
      "................",
      "................",
      "................",
    ],
    disk: [
      "................",
      ".#############..",
      ".#ww#####wwww#..",
      ".#ww#g#g#wwww##.",
      ".#ww#g#g#wwww##.",
      ".#ww#####wwwww#.",
      ".#wwwwwwwwwwww#.",
      ".#w##########w#.",
      ".#w#wwwwwwww#w#.",
      ".#w#w######w#w#.",
      ".#w#wwwwwwww#w#.",
      ".#w#w####www#w#.",
      ".#w#wwwwwwww#w#.",
      ".##############.",
      "................",
      "................",
    ],
    folder: [
      "................",
      "................",
      ".#####..........",
      "#yyyyy#.........",
      "#yyyyyy#######..",
      "#yyyyyyyyyyyyy#.",
      "#yyyyyyyyyyyyy#.",
      "##############d.",
      "#yyyyyyyyyyyyy#.",
      "#yyyyyyyyyyyyy#.",
      "#yyyyyyyyyyyyy#.",
      "#yyyyyyyyyyyyy#.",
      "###############.",
      "................",
      "................",
      "................",
    ],
    trash: [
      "................",
      "......####......",
      "..####wwww####..",
      ".#wwwwwwwwwwww#.",
      ".##############.",
      "..#w#w#w#w#w#...",
      "..#w#w#w#w#w#...",
      "..#w#w#w#w#w#...",
      "..#w#w#w#w#w#...",
      "..#w#w#w#w#w#...",
      "..#w#w#w#w#w#...",
      "..#w#w#w#w#w#...",
      "..#w#w#w#w#w#...",
      "..###########...",
      "................",
      "................",
    ],
    warn: [
      "................",
      ".......##.......",
      "......#yy#......",
      "......#yy#......",
      ".....#yyyy#.....",
      ".....#y##y#.....",
      "....#yy##yy#....",
      "....#yy##yy#....",
      "...#yyy##yyy#...",
      "...#yyy##yyy#...",
      "..#yyyyyyyyyy#..",
      "..#yyyy##yyyy#..",
      ".#yyyyy##yyyyy#.",
      ".#yyyyyyyyyyyy#.",
      ".##############.",
      "................",
    ],
    ask: [
      "................",
      ".....######.....",
      "....#wwwwww#....",
      "...#ww####ww#...",
      "...#w#....#w#...",
      "....#.....#w#...",
      ".........#ww#...",
      "........#ww#....",
      ".......#ww#.....",
      ".......#w#......",
      ".......###......",
      "................",
      ".......###......",
      ".......#w#......",
      ".......###......",
      "................",
    ],
    stop: [
      "................",
      ".....######.....",
      "....#rrrrrr#....",
      "...#rrrrrrrr#...",
      "..#rrrrrrrrrr#..",
      ".#rrrrrrrrrrrr#.",
      ".#rwwwwwwwwwwr#.",
      ".#rwwwwwwwwwwr#.",
      ".#rrrrrrrrrrrr#.",
      ".#rrrrrrrrrrrr#.",
      "..#rrrrrrrrrr#..",
      "...#rrrrrrrr#...",
      "....#rrrrrr#....",
      ".....######.....",
      "................",
      "................",
    ],
  };

  function iconSvg(name, size) {
    const map = ICONS[name];
    if (!map) return "";
    let rects = "";
    map.forEach((row, y) => {
      let x = 0;
      while (x < row.length) {
        const ch = row[x];
        let n = 1;
        while (x + n < row.length && row[x + n] === ch) n++;
        if (ch !== "." && COLORS[ch]) {
          rects += `<rect x="${x}" y="${y}" width="${n}" height="1" style="fill:${COLORS[ch]}"/>`;
        }
        x += n;
      }
    });
    return `<svg class="icon" viewBox="0 0 16 16" width="${size}" height="${size}" aria-hidden="true">${rects}</svg>`;
  }

  function renderIcons(root) {
    root.querySelectorAll("[data-icon]").forEach((el) => {
      el.innerHTML = iconSvg(el.dataset.icon, Number(el.dataset.size || 32));
    });
  }

  // ---- Réglages : variante, fond du bureau, côté du défilement, menus, échelle ----
  // Chacun devient un attribut data-… de <html>, gardé dans localStorage ; ?nom=valeur dans l'URL l'emporte.
  const SETTINGS = [
    { key: "theme", label: "Variante", def: "platine", hotkeys: { 1: "platine", 2: "nuit", 3: "gem" },
      options: [["platine", "Platine"], ["nuit", "Nuit"], ["gem", "GEM 1 bit"]] },
    { key: "desk", label: "Bureau", def: "gris", options: [["gris", "gris"], ["vert", "vert GEM"], ["ardoise", "ardoise NeXT"]] },
    { key: "scroll", label: "Défilement", def: "right", hotkey: "s", options: [["right", "à droite"], ["left", "à gauche"]] },
    { key: "menus", label: "Menus", def: "bar", hotkey: "m", options: [["bar", "barre (GEM)"], ["next", "verticaux (NeXT)"]] },
    { key: "zoom", label: "Échelle", def: "1", hotkey: "z", options: [["1", "×1"], ["1.25", "×1,25"], ["1.5", "×1,5"], ["2", "×2"]] },
  ];
  const params = new URLSearchParams(location.search);
  const storeKey = (k) => "monolithe-" + k;

  function current(st) {
    const v = params.get(st.key) || localStorage.getItem(storeKey(st.key)) || st.def;
    return st.options.some(([o]) => o === v) ? v : st.def;
  }
  function apply(st, v) {
    localStorage.setItem(storeKey(st.key), v);
    if (st.key === "zoom") document.querySelectorAll(".zoomable").forEach((el) => (el.style.zoom = v));
    else document.documentElement.dataset[st.key] = v;
  }
  // avant le premier rendu : pas d'éclair de la mauvaise variante
  SETTINGS.forEach((st) => { if (st.key !== "zoom") document.documentElement.dataset[st.key] = current(st); });

  function nav() {
    const here = location.pathname.split("/").pop() || "index.html";
    const pages = [
      ["index.html", "Principes"],
      ["composants.html", "Composants"],
      ["fenetres.html", "Fenêtres"],
      ["bureau.html", "Bureau"],
    ];
    const bar = document.createElement("nav");
    bar.className = "topnav";
    bar.innerHTML =
      `<b style="color:#fff">Monolithe</b>` +
      pages.map(([href, label]) => `<a href="${href}" class="${href === here ? "here" : ""}">${label}</a>`).join("") +
      `<span class="sp"></span>` +
      SETTINGS.map((st) =>
        `<label>${st.label} <select data-setting="${st.key}">` +
        st.options.map(([v, l]) => `<option value="${v}">${l}</option>`).join("") +
        `</select></label>`).join("");
    document.body.prepend(bar);

    SETTINGS.forEach((st) => {
      const sel = bar.querySelector(`[data-setting="${st.key}"]`);
      sel.value = current(st);
      sel.onchange = () => apply(st, sel.value);
      apply(st, sel.value);
    });

    // touches : 1 2 3 variante, s défilement, m menus, z échelle (cran suivant)
    document.addEventListener("keydown", (e) => {
      if (e.target.tagName === "INPUT" || e.target.tagName === "SELECT" || e.ctrlKey || e.metaKey || e.altKey) return;
      SETTINGS.forEach((st) => {
        const sel = bar.querySelector(`[data-setting="${st.key}"]`);
        let v = null;
        if (st.hotkeys && st.hotkeys[e.key]) v = st.hotkeys[e.key];
        if (st.hotkey === e.key) {
          const i = st.options.findIndex(([o]) => o === sel.value);
          v = st.options[(i + 1) % st.options.length][0];
        }
        if (v) { sel.value = v; apply(st, v); }
      });
    });
  }

  // Les pastilles de couleur de la page des principes lisent les jetons calculés.
  function swatches() {
    document.querySelectorAll("[data-swatch]").forEach((el) => {
      const v = el.dataset.swatch;
      const paint = () => {
        const val = getComputedStyle(document.documentElement).getPropertyValue(v).trim();
        el.querySelector(".chip").style.background = `var(${v})`;
        el.querySelector(".val").textContent = val;
      };
      paint();
      new MutationObserver(paint).observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme", "data-desk"] });
    });
  }

  window.Monolithe = { iconSvg, renderIcons };
  document.addEventListener("DOMContentLoaded", () => {
    nav();
    renderIcons(document);
    swatches();
  });
})();
