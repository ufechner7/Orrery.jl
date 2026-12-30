// The diagram: drawing it, and everything done to it with the mouse.
import { byId, svg, toast } from "./dom.js";
import { addBlock, app, commit, connect, connectToScope, findBlock, place, portsOf, problemsHere, setBends, shiftBends, signalName, snapshot, split, wiresWithin, wireTo } from "./model.js";
import { allPorts, boxOf, drawBlock, GRID, portPosition } from "./shapes.js";
import { openNameBox, openPointMenu, pointMark, pointOn } from "./points.js";
import { branchPoints, goesAcross, movePiece, pathThrough, route, segments } from "./routing.js";

const canvas = byId("canvas");
const view = { x: 0, y: 0, scale: 1 };
let wires = [];          // { to, from, points } as last drawn
let gesture = null;      // what the mouse is doing
let lastClick = {};
let openBlock = () => {};
export const onOpenBlock = handler => { openBlock = handler; };

const snap = v => Math.round(v / GRID) * GRID;
const toModel = event => {
  const frame = canvas.getBoundingClientRect();
  return { x: (event.clientX - frame.left - view.x) / view.scale, y: (event.clientY - frame.top - view.y) / view.scale };
};

// ---- Drawing ----

function routeWires() {
  const boxes = app.doc.blocks.map(boxOf), bySource = new Map();
  wires = app.doc.connections.flatMap(({ from, to, bends }, index) => {
    const [source, output] = split(from), [target, input] = split(to);
    const a = findBlock(source), b = findBlock(target);
    if (!a || !b) return [];
    const start = portPosition(a, output, true), end = portPosition(b, input, false);
    return [{ from, to, index, start, end, points: bends ? pathThrough(start, end, bends) : null,
      size: portsOf(a).outputs.find(p => p.name === output)?.size ?? [] }];
  });
  // The paths placed by hand are known already, and the other wires keep clear of them.
  const drawn = wires.filter(w => w.points);
  for (const wire of wires) {
    if (!wire.points) {
      // Wires from the same output may share a path; others should not.
      const others = drawn.filter(d => d.from !== wire.from).flatMap(d => segments(d.points));
      wire.points = route(wire.start, wire.end, boxes, others);
      drawn.push(wire);
    }
    bySource.set(wire.from, [...(bySource.get(wire.from) ?? []), wire]);
  }
  return bySource;
}

function drawWire({ from, to, points, size, index }, first, wrongWires) {
  const wrong = wrongWires.has(index) ? " wrong" : "";
  const end = points.at(-1), before = points.at(-2) ?? end;
  const angle = Math.atan2(end.y - before.y, end.x - before.x) * 180 / Math.PI;
  const d = "M" + points.map(p => `${p.x} ${p.y}`).join("L");
  return [
    app.wire === to && svg("path", { class: "wire-halo", d }),
    svg("path", { class: "wire" + (size.length ? " vector" : "") + wrong, d }),
    svg("path", { class: "arrow" + wrong, d: "M0 0L-8 -3.5V3.5Z", transform: `translate(${end.x} ${end.y}) rotate(${angle})` }),
    size.length > 0 && first && svg("text", { class: "wire-size", x: points[0].x + (points[1].x > points[0].x ? 6 : -22), y: points[0].y - 6 }, size.join("×")),
    first && signalName(from) && nameLabel(signalName(from), points),
    first && pointOn(from) && pointMark(pointOn(from), points[0].x + 8, points[0].y),
  ].filter(Boolean);
}

// Below the longest stretch of a wire that goes across.
function nameLabel(name, points) {
  const across = segments(points).filter(([a, b]) => a.y === b.y).sort(([a, b], [c, d]) => Math.abs(d.x - c.x) - Math.abs(b.x - a.x))[0] ?? [points[0], points[0]];
  return svg("text", { class: "signal-name", x: (across[0].x + across[1].x) / 2, y: across[0].y + 12 }, name);
}

export function draw() {
  const { wrong, wires: wrongWires } = problemsHere();
  const connected = new Set(app.doc.connections.flatMap(c => [c.from, c.to]));
  const bySource = routeWires();
  const overlay = [];
  if (gesture?.kind === "wire") {
    const { port, point, target } = gesture;
    overlay.push(svg("path", { class: "pending" + (target ? " ready" : ""), d: `M${port.x} ${port.y}L${target?.x ?? point.x} ${target?.y ?? point.y}` }));
    if (target) overlay.push(svg("circle", { class: "target", cx: target.x, cy: target.y, r: 8 }));
  } else if (gesture?.kind === "marquee") {
    overlay.push(svg("rect", { class: "marquee", ...area(gesture.start, gesture.point), "stroke-width": 1 / view.scale }));
  }
  byId("zoom-level").textContent = `${Math.round(view.scale * 100)}%`;
  canvas.replaceChildren(
    svg("g", { transform: `translate(${view.x} ${view.y}) scale(${view.scale})` },
      [...bySource.values()].flatMap(group => [
        ...group.flatMap((wire, k) => drawWire(wire, k === 0, wrongWires)),
        ...branchPoints(group.map(w => w.points)).map(p => svg("circle", { class: "branch", cx: p.x, cy: p.y, r: 2.6 })),
      ]),
      app.doc.blocks.map(b => drawBlock(b, wrong.has(b.name), connected)),
      overlay));
}

const area = (a, b) => ({ x: Math.min(a.x, b.x), y: Math.min(a.y, b.y), width: Math.abs(a.x - b.x), height: Math.abs(a.y - b.y) });

// ---- Finding what is under the mouse ----

const near = distance => distance / Math.min(1, view.scale);   // easier targets when zoomed out

function findPort(point, wanted = () => true, reach = near(10)) {
  let best = null, bestDistance = reach;
  for (const block of app.doc.blocks) for (const port of allPorts(block)) {
    const distance = Math.hypot(port.x - point.x, port.y - point.y);
    if (distance < bestDistance && wanted(port)) { best = port; bestDistance = distance; }
  }
  return best;
}

const findBlockAt = (point, margin = 0) => app.doc.blocks.findLast(block => {
  const b = boxOf(block);
  return point.x >= b.x + margin && point.x <= b.x + b.w - margin && point.y >= b.y + margin && point.y <= b.y + b.h - margin;
});

// What pressing the mouse here would act on. Ports are taken from outside a block
// or just within its edge, so that small blocks can still be picked up.
function under(point) {
  const port = findBlockAt(point, 3) ? null : findPort(point);
  const block = port ? null : findBlockAt(point) ?? findBlockAt(point, -near(3));
  return { port, block, wire: port || block ? null : findWireAt(point) };
}

const isOn = (point, [a, b]) => point.x > Math.min(a.x, b.x) - near(6) && point.x < Math.max(a.x, b.x) + near(6)
  && point.y > Math.min(a.y, b.y) - near(6) && point.y < Math.max(a.y, b.y) + near(6);
const findWireAt = point => wires.findLast(w => segments(w.points).some(piece => isOn(point, piece)));

// The nearest piece of a wire. At a corner, where two are equally near, the longer one.
function pieceAt(wire, point) {
  const pieces = segments(wire.points);
  const away = ([a, b]) => Math.hypot(Math.max(Math.min(a.x, b.x) - point.x, 0, point.x - Math.max(a.x, b.x)), Math.max(Math.min(a.y, b.y) - point.y, 0, point.y - Math.max(a.y, b.y)));
  const length = ([a, b]) => Math.abs(a.x - b.x) + Math.abs(a.y - b.y);
  return pieces.map((piece, k) => ({ piece, k })).sort((p, q) => away(p.piece) - away(q.piece) || length(q.piece) - length(p.piece))[0];
}

// What dragging a piece of a wire moves: that piece, and those of other branches that lie on it.
function piecesToMove(wire, point) {
  const { piece, k } = pieceAt(wire, point), across = goesAcross(piece);
  const [line, along] = across ? ["y", "x"] : ["x", "y"];
  const low = Math.min(piece[0][along], piece[1][along]), high = Math.max(piece[0][along], piece[1][along]);
  const liesOn = ([a, b]) => a[line] === piece[0][line] && b[line] === piece[0][line] && Math.max(a[along], b[along]) > low && Math.min(a[along], b[along]) < high;
  const branches = wires.filter(w => w !== wire && w.from === wire.from)
    .map(w => ({ wire: w, k: segments(w.points).findIndex(liesOn) })).filter(w => w.k >= 0);
  return { line, at: piece[0][line], pieces: [{ wire, k }, ...branches]
    .map(({ wire: { to, points }, k }) => ({ to, points, k, bends: wireTo(to).bends })) };
}

// Where a wire being drawn would end: a port, a block with a free input, or,
// when drawn backwards from an input, an existing wire to branch from.
function findTarget(port, point) {
  const direct = findPort(point, p => p.output !== port.output, near(16));
  if (direct) return direct;
  const block = findBlockAt(point);
  if (block) {
    const ports = allPorts(block).filter(p => p.output !== port.output);
    const free = ports.find(p => !app.doc.connections.some(c => c.to === p.path));
    if (port.output && !free && block.type === "Scope") {       // a scope gets another input
      const box = boxOf(block);
      return { path: `${block.name}.`, output: false, x: box.x, y: box.y + box.h };
    }
    if (port.output) return free ?? null;
    return ports.length === 1 ? ports[0] : null;
  }
  const wire = port.output ? null : findWireAt(point);
  return wire ? { path: wire.from, output: true, ...point } : null;
}

// ---- Mouse ----

canvas.addEventListener("pointerdown", event => {
  canvas.focus({ preventScroll: true });
  document.getSelection()?.removeAllRanges();
  const point = toModel(event);
  canvas.setPointerCapture(event.pointerId);
  if (event.button !== 0) {
    gesture = { kind: "pan", x: event.clientX - view.x, y: event.clientY - view.y, startX: event.clientX, startY: event.clientY, wire: event.button === 2 ? under(point).wire : null };
    return;
  }
  const { port, block, wire } = under(point);
  if (port) {
    gesture = { kind: "wire", port, point, target: null, from: point };
  } else if (block) {
    if (event.shiftKey || event.ctrlKey || event.metaKey) {
      if (!app.selection.delete(block.name)) app.selection.add(block.name);
    } else if (!app.selection.has(block.name)) {
      app.selection = new Set([block.name]);
    }
    app.wire = null;
    gesture = { kind: "move", start: point, before: snapshot(), wires: wiresWithin(app.selection),
      blocks: [...app.selection].map(name => ({ name, x: place(name).x, y: place(name).y })), clicked: block.name };
    app.onChange();
  } else if (wire) {
    app.selection.clear();
    app.wire = wire.to;
    app.onChange();
    const twice = lastClick.wire === wire.from && event.timeStamp - lastClick.time < 450;
    lastClick = twice ? {} : { wire: wire.from, time: event.timeStamp };
    if (twice) {
      event.preventDefault();             // or the canvas takes the focus from the box
      openNameBox(wire.from, event.clientX, event.clientY);
    } else gesture = { kind: "bend", start: point, before: snapshot(), ...piecesToMove(wire, point) };
  } else {
    gesture = { kind: "marquee", start: point, point, kept: event.shiftKey ? new Set(app.selection) : new Set() };
    app.selection = new Set(gesture.kept);
    app.wire = null;
    app.onChange();
  }
});

canvas.addEventListener("pointermove", event => {
  const point = toModel(event);
  if (!gesture) {
    const { port, block, wire } = under(point);
    canvas.style.cursor = port ? "crosshair" : block ? "move" : !wire ? "default" : goesAcross(pieceAt(wire, point).piece) ? "ns-resize" : "ew-resize";
    return;
  }
  if (gesture.kind === "pan") {
    view.x = event.clientX - gesture.x;
    view.y = event.clientY - gesture.y;
  } else if (gesture.kind === "move") {
    const dx = snap(point.x - gesture.start.x), dy = snap(point.y - gesture.start.y);
    for (const b of gesture.blocks) Object.assign(place(b.name), { x: b.x + dx, y: b.y + dy });
    for (const { to, bends } of gesture.wires) setBends(to, shiftBends(bends, dx, dy));
    gesture.moved ||= dx !== 0 || dy !== 0;
  } else if (gesture.kind === "bend") {
    const { line, at, start, pieces } = gesture;
    // A click with a little movement only selects the wire.
    if (!gesture.moved && Math.abs(point[line] - start[line]) < near(4)) return;
    gesture.moved = true;
    const now = Math.round((at + point[line] - start[line]) / 5) * 5;       // ports can lie at 5
    for (const { to, points, k, bends: before } of pieces) {
      const bends = movePiece(points, k, now), path = pathThrough(points[0], points.at(-1), bends);
      if (String(path?.map(p => [p.x, p.y])) === String(points.map(p => [p.x, p.y]))) setBends(to, before);     // back where it was
      else if (path) setBends(to, bends);          // otherwise it would run back into its port
    }
  } else if (gesture.kind === "wire") {
    gesture.point = point;
    gesture.target = findTarget(gesture.port, point);
  } else if (gesture.kind === "marquee") {
    gesture.point = point;
    const m = area(gesture.start, point);
    const caught = app.doc.blocks.filter(block => {
      const b = boxOf(block);
      return b.x < m.x + m.width && b.x + b.w > m.x && b.y < m.y + m.height && b.y + b.h > m.y;
    });
    app.selection = new Set([...gesture.kept, ...caught.map(b => b.name)]);
  }
  draw();
});

canvas.addEventListener("pointerup", event => {
  const done = gesture;
  gesture = null;
  if (!done) return;
  if (done.kind === "pan") {
    if (done.wire && Math.hypot(event.clientX - done.startX, event.clientY - done.startY) < 4) {
      app.selection.clear();
      app.wire = done.wire.to;
      app.onChange();
      openPointMenu(done.wire.from, event.clientX, event.clientY);
      return;
    }
  } else if (done.kind === "bend") {
    if (done.moved) { lastClick = {}; commit(done.before); }
    return;
  } else if (done.kind === "move" && done.moved) {
    commit(done.before);
  } else if (done.kind === "move" && !(event.shiftKey || event.ctrlKey || event.metaKey)) {
    app.selection = new Set([done.clicked]);
    // The browser's own double-click event is lost when the block is redrawn
    // between the clicks, so recognise it here.
    const twice = lastClick.name === done.clicked && event.timeStamp - lastClick.time < 450;
    lastClick = twice ? {} : { name: done.clicked, time: event.timeStamp };
    if (twice) {
      app.onChange();
      openBlock(findBlock(done.clicked));
      return;
    }
  } else if (done.kind === "wire") {
    const point = toModel(event), target = findTarget(done.port, point);
    const dragged = Math.hypot(point.x - done.from.x, point.y - done.from.y) > near(6);
    if (dragged && target) {
      const [from, to] = done.port.output ? [done.port.path, target.path] : [target.path, done.port.path];
      const [name, input] = split(to), taken = app.doc.connections.some(c => c.to === to);
      if (findBlock(name).type === "Scope" && !taken) connectToScope(from, findBlock(name), input);
      else if (connect(from, to)) toast(`${to} had another wire, which this one replaces.`);
    } else if (!dragged) {
      app.selection = new Set([split(done.port.path)[0]]);
      app.wire = null;
    }
  }
  app.onChange();
});

export const busyWithMouse = () => gesture !== null;
// Returns whether there was one.
export function cancelGesture() {
  const was = gesture !== null;
  if (gesture?.kind === "move") {
    for (const b of gesture.blocks) Object.assign(place(b.name), { x: b.x, y: b.y });
    for (const { to, bends } of gesture.wires) setBends(to, bends);
  }
  if (gesture?.kind === "bend") for (const { to, bends } of gesture.pieces) setBends(to, bends);
  gesture = null;
  draw();
  return was;
}
canvas.addEventListener("pointercancel", cancelGesture);
canvas.addEventListener("contextmenu", event => event.preventDefault());

// ---- View ----

function zoomAt(x, y, factor) {
  const scale = Math.min(3, Math.max(0.2, view.scale * factor));
  view.x = x - (x - view.x) * scale / view.scale;
  view.y = y - (y - view.y) * scale / view.scale;
  view.scale = scale;
  draw();
}

canvas.addEventListener("wheel", event => {
  event.preventDefault();
  const frame = canvas.getBoundingClientRect();
  zoomAt(event.clientX - frame.left, event.clientY - frame.top, Math.exp(-event.deltaY * 0.0012));
}, { passive: false });

export const zoom = factor => zoomAt(canvas.clientWidth / 2, canvas.clientHeight / 2, factor);

export function fit() {
  const boxes = app.doc.blocks.map(boxOf);
  if (boxes.length === 0) {
    Object.assign(view, { x: 0, y: 0, scale: 1 });
    return draw();
  }
  const left = Math.min(...boxes.map(b => b.x)) - 50, top = Math.min(...boxes.map(b => b.y)) - 50;
  const w = Math.max(...boxes.map(b => b.x + b.w)) + 50 - left, h = Math.max(...boxes.map(b => b.y + b.h)) + 60 - top;
  view.scale = Math.min(1.4, canvas.clientWidth / w, canvas.clientHeight / h);
  view.x = (canvas.clientWidth - w * view.scale) / 2 - left * view.scale;
  view.y = (canvas.clientHeight - h * view.scale) / 2 - top * view.scale;
  draw();
}

// ---- Adding blocks ----

export function addInMiddle(type) {
  const x = snap((canvas.clientWidth / 2 - view.x) / view.scale - 20), y = snap((canvas.clientHeight / 2 - view.y) / view.scale - 20);
  // Step aside from a block already there.
  let shift = 0;
  while (Object.values(app.doc.layout).some(at => at.x === x + shift && at.y === y + shift)) shift += 30;
  addBlock(type, x + shift, y + shift);
}

canvas.addEventListener("dragover", event => event.preventDefault());
canvas.addEventListener("drop", event => {
  event.preventDefault();
  const type = event.dataTransfer.getData("text/plain");
  if (!app.library.has(type)) return;
  const point = toModel(event);
  addBlock(type, snap(point.x - 20), snap(point.y - 20));
  canvas.focus({ preventScroll: true });
});

new ResizeObserver(draw).observe(canvas);
