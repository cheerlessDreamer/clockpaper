// Shared by every clock: how large it is drawn, where it sits, and keeping its lines sharp.
// The app sets window.chosenSize before a page loads. 1 is the size the clocks were drawn at.

// The chosen size, or as much of it as fits. If the display changes so that a different size fits, start again.
function fitSize(width, height) {
  const fit = () => {
    const room = Math.min((innerWidth * 0.9) / width, (innerHeight * 0.9) / height);
    return Math.min(window.chosenSize ?? 1, Math.max(1, room));
  };
  const size = fit();
  addEventListener("resize", () => { if (fit() !== size) location.reload(); });
  return size;
}

// Runs place() now, and again when the page is resized or moves to a display of another density.
function keepPlaced(place) {
  const watchDensity = () => {
    place();
    matchMedia(`(resolution: ${devicePixelRatio}dppx)`).addEventListener("change", watchDensity, { once: true });
  };
  addEventListener("resize", place);
  watchDensity();
}

// A 1px line straddles its edge, so on a standard-density screen the edge has to sit on half a pixel for the line to
// fill exactly one.
const halfPixel = () => (devicePixelRatio === 1 ? 0.5 : 0);

// Halves round away from zero, so that both sides of a dial round alike.
const wholePixel = (n) => Math.sign(n) * Math.round(Math.abs(n));

// Moves the outlines onto whole pixels, for a drawing with px pixels to a unit. x and y are its top left corner.
function sharpen(svg, px, x = 0, y = 0) {
  const by = (n, from = 0) => +(from + wholePixel(+((n - from) * px).toFixed(6)) / px).toFixed(5);
  for (const el of svg.querySelectorAll("path.line, rect.line, circle.line")) {
    const get = (name) => Number(el.getAttribute(name) ?? 0), set = (name, n) => el.setAttribute(name, n);
    if (el.localName === "circle") set("r", by(get("r")));
    if (el.localName === "rect") {
      const right = by(get("x") + get("width"), x), bottom = by(get("y") + get("height"), y);
      set("x", by(get("x"), x)); set("y", by(get("y"), y));
      set("width", right - get("x")); set("height", bottom - get("y"));
    }
    if (el.localName === "path") {
      set("d", el.getAttribute("d").replace(/([a-z])([^a-z]*)/gi, (_, command, list) => {
        const kind = command.toLowerCase(), absolute = command !== kind;
        const numbers = (list.match(/-?\d*\.?\d+/g) ?? []).map((text, i) => {
          if (kind === "a" && i % 7 > 1 && i % 7 < 5) return text;     // an arc's angle and flags
          const vertical = kind === "v" || (kind !== "h" && (kind === "a" ? i % 7 === 6 : i % 2 === 1));
          return by(Number(text), absolute ? (vertical ? y : x) : 0);
        });
        return command + numbers.join(" ");
      }));
    }
  }
  for (const el of svg.querySelectorAll("g[transform^='translate(']:not(#Words *)")) {
    const move = el.getAttribute("transform").match(/^translate\((-?[\d.]+)(?: (-?[\d.]+))?\)$/);
    if (move) el.setAttribute("transform", `translate(${by(Number(move[1]))} ${by(Number(move[2] ?? 0))})`);
  }
}

// Centres a drawing whose 0,0 is in its middle. room is the part that has to fit on the display, if not all of it.
// medium is how much larger than drawn the clock is at the Medium size.
function placeDrawing(svg, width, height, room = [width, height], medium = 1) {
  const size = medium * fitSize(...room.map((n) => n * medium)), half = [width, height].map((n) => Math.round((n / 2) * size));
  if (size !== 1) sharpen(svg, size);
  svg.style.setProperty("--line", 1 / size);     // one pixel at every size
  svg.style.width = `${half[0] * 2}px`;
  svg.style.height = `${half[1] * 2}px`;
  keepPlaced(() => {
    const [x, y] = half.map((n) => -(n + halfPixel()) / size);
    svg.setAttribute("viewBox", `${x} ${y} ${(half[0] * 2) / size} ${(half[1] * 2) / size}`);
    svg.style.left = `${Math.round(innerWidth / 2 - half[0])}px`;
    svg.style.top = `${Math.round(innerHeight / 2 - half[1])}px`;
  });
}
