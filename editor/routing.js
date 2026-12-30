// Right-angled wires. Each wire tries a set of simple shapes and takes the one
// that is shortest and straightest, and crosses the fewest blocks.

const STUB = 15;
const LANES = [0, 10, 20, 30, 40, 50];

const inside = (a, b, low, high) => Math.max(a, b) > low && Math.min(a, b) < high;

// Space to keep above and below a block, more on the side that has its name.
const above = box => box.nameAbove ? 20 : 4, below = box => box.nameAbove ? 4 : 20;

const crosses = (p, q, box) => inside(p.x, q.x, box.x - 4, box.x + box.w + 4) && inside(p.y, q.y, box.y - above(box), box.y + box.h + below(box));

function simplify(points) {
  const result = [];
  for (const p of points) {
    const a = result.at(-1), b = result.at(-2);
    if (a && a.x === p.x && a.y === p.y) continue;
    if (b && ((a.x === b.x && a.x === p.x) || (a.y === b.y && a.y === p.y))) {
      result.pop();
      if (b.x === p.x && b.y === p.y) continue;      // it went there and back
    }
    result.push(p);
  }
  return result;
}

export const segments = points => points.slice(1).map((q, k) => [points[k], q]);

// Whether two straight pieces lie on top of each other, or touch end to end and look like one.
function overlap([a, b], [c, d]) {
  if (a.x === b.x && c.x === d.x && a.x === c.x) return inside(a.y, b.y, Math.min(c.y, d.y) - 5, Math.max(c.y, d.y) + 5);
  if (a.y === b.y && c.y === d.y && a.y === c.y) return inside(a.x, b.x, Math.min(c.x, d.x) - 5, Math.max(c.x, d.x) + 5);
  return false;
}

// Whether one goes across and the other up, and they cross.
function meets([a, b], [c, d]) {
  if (a.y === b.y) return c.x === d.x && inside(a.x, b.x, c.x, c.x) && inside(c.y, d.y, a.y, a.y);
  return c.y === d.y && inside(a.y, b.y, c.y, c.y) && inside(c.x, d.x, a.x, a.x);
}

// Whether going from a port to `p` leaves in the direction the port faces.
const leaves = (port, p) => (p.x - port.x) * port.dx + (p.y - port.y) * port.dy > 0;

// Outputs face left or right; inputs can also face up or down.
export function route(from, to, boxes, others) {
  const start = { x: from.x + STUB * from.dx, y: from.y }, end = { x: to.x + STUB * to.dx, y: to.y + STUB * to.dy };
  const snap = v => Math.round(v / 5) * 5;
  const xs = new Set([start.x, end.x, snap((from.x + to.x) / 2)]), ys = new Set([snap((from.y + to.y) / 2)]);
  for (const b of boxes) {
    xs.add(b.x - 15).add(b.x + b.w + 15);
    // Two lanes on each side, so that wires going the same way need not overlap.
    const top = b.y - (b.nameAbove ? 25 : 15), bottom = b.y + b.h + (b.nameAbove ? 15 : 25);
    ys.add(top).add(top - 10).add(bottom).add(bottom + 10);
  }
  // Lanes beside both ports, so that wires fanning out from one block need not overlap either.
  const starts = LANES.map(n => start.x + n * from.dx), ends = to.dy === 0 ? LANES.map(n => end.x + n * to.dx) : [to.x];
  for (const x of [...starts, ...ends]) xs.add(x);
  const shapes = [];
  if (to.dy === 0) {
    for (const x of xs) shapes.push([from, { x, y: from.y }, { x, y: to.y }, to]);
    for (const y of ys) starts.forEach((x, k) => shapes.push([from, { x, y: from.y }, { x, y }, { x: ends[k], y }, { x: ends[k], y: to.y }, to]));
  } else {
    shapes.push([from, { x: to.x, y: from.y }, to]);
    for (const x of xs) shapes.push([from, { x, y: from.y }, { x, y: end.y }, end, to]);
    for (const y of ys) for (const a of starts) shapes.push([from, { x: a, y: from.y }, { x: a, y }, { x: to.x, y }, to]);
  }

  let best, bestCost = Infinity;
  for (const shape of shapes) {
    if (!leaves(from, shape[1]) || !leaves(to, shape.at(-2))) continue;
    const points = simplify(shape);
    let cost = points.length * 25;
    for (const [p, q] of segments(points)) {
      cost += Math.abs(p.x - q.x) + Math.abs(p.y - q.y);
      if (cost >= bestCost) break;
      for (const box of boxes) if (crosses(p, q, box) && !atItsPort(p, q, box, from, to)) cost += 1000;
      for (const other of others) cost += overlap([p, q], other) ? 300 : meets([p, q], other) ? 15 : 0;
    }
    if (cost < bestCost) { best = points; bestCost = cost; }
  }
  return best ?? simplify([from, start, { x: start.x, y: end.y }, end, to]);
}

// ---- Paths placed by hand ----

// A wire that was dragged keeps its `bends`: where its pieces between the first and the last lie,
// in turn the x of one that goes up or down and the y of one that goes across. The first and last pieces
// belong to the ports, so the wire stretches when a block moves.

// The points of such a wire, or null where the bends do not fit the ports, as after flipping a block.
export function pathThrough(from, to, bends) {
  const across = to.dy === 0;                  // how the wire arrives
  if ((bends.length % 2 === 1) !== across) return null;
  const points = [from];
  let { x, y } = from;
  bends.forEach((at, k) => { if (k % 2 === 0) x = at; else y = at; points.push({ x, y }); });
  points.push(across ? { x, y: to.y } : { x: to.x, y }, to);
  const path = simplify(points);
  return path.length > 1 && path.at(-1) === to && leaves(from, path[1]) && leaves(to, path.at(-2)) ? path : null;
}

// The bends of a path as drawn.
function bendsOf(points) {
  if (points.length === 2) return [(points[0].x + points[1].x) / 2];       // one straight piece
  return points.slice(1, -2).map((p, k) => k % 2 === 0 ? p.x : p.y);
}

// The bends after the piece number `k` of a path is put at `at`: an x if it goes up or down, else a y.
// The first and last pieces stay at their ports, so these get a new piece beside them.
export function movePiece(points, k, at) {
  const [from, to] = [points[0], points.at(-1)], bends = points.length === 2 ? [] : bendsOf(points);
  const isFirst = k === 0, isLast = k === points.length - 2;
  // Ports close to each other have less room between them.
  const stub = isFirst && isLast ? Math.min(STUB, Math.abs(to.x - from.x) / 3) : STUB;
  if (!isFirst && !isLast) return bends.with(k - 1, at);
  const start = isFirst ? [from.x + stub * from.dx, at] : [];
  const end = !isLast ? [] : to.dy !== 0 ? [at, to.y + stub * to.dy] : isFirst ? [to.x + stub * to.dx] : [at, to.x + stub * to.dx];
  return [...start, ...bends, ...end];
}

export const goesAcross = ([a, b]) => a.y === b.y;

// The first and last pieces start on the edge of their own block, which is not a crossing.
function atItsPort(p, q, box, from, to) {
  const onEdge = port => port.x >= box.x && port.x <= box.x + box.w && port.y >= box.y && port.y <= box.y + box.h;
  return (p === from && onEdge(from) && leaves(from, q)) || (q === to && onEdge(to) && leaves(to, p));
}

// Points where wires from one output part ways: three or more directions meet.
export function branchPoints(paths) {
  const pieces = paths.flatMap(segments), found = new Map();
  for (const { x, y } of paths.flatMap(points => points.slice(1, -1))) {
    const directions = new Set();
    for (const [a, b] of pieces) {
      if (a.y === b.y && a.y === y && Math.min(a.x, b.x) <= x && Math.max(a.x, b.x) >= x) {
        if (Math.min(a.x, b.x) < x) directions.add("left");
        if (Math.max(a.x, b.x) > x) directions.add("right");
      }
      if (a.x === b.x && a.x === x && Math.min(a.y, b.y) <= y && Math.max(a.y, b.y) >= y) {
        if (Math.min(a.y, b.y) < y) directions.add("up");
        if (Math.max(a.y, b.y) > y) directions.add("down");
      }
    }
    if (directions.size > 2) found.set(`${x},${y}`, { x, y });
  }
  return [...found.values()];
}
