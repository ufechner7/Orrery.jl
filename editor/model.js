// The model being edited, with undo. It has the same layout as a model file.
import { call } from "./api.js";

export const app = {
  root: emptyDocument(),    // the whole model
  path: [],                 // names of the subsystems entered, outermost first
  get doc() { return levelAt(app.path); },      // the diagram being shown
  library: new Map(),       // type name => its description
  ports: {},                // full block name => { inputs, outputs }
  problems: [],             // from the last check or run
  workspace: [],            // variables of the Julia workspace: { name, value }
  sharesWorkspace: false,
  selection: new Set(),     // block names
  wire: null,               // selected wire, named by the input it feeds
  place: "unknown",         // where files the model uses are: "file" (beside it), "example" or "unknown"
  linked: false,            // whether this is a model of the Julia workspace, which changes along
  drawing: 0,               // the number of its latest version that this page has
  behind: false,            // whether that model could not follow the latest change here
  onChange: () => {},       // redraw everything
};

// Ask Julia something about the model.
export const ask = (action, more = {}) => call(action, { document: app.root, is_example: app.place === "example", ...more });

// Whether closing this model would lose something. One of the workspace stays there.
export const wouldLose = () => isDirty() && !(app.linked && !app.behind);

export function emptyDocument() {
  return { name: "untitled", simulation: { stop: 10 }, variables: {}, blocks: [], connections: [], layout: {} };
}

// Diagrams are nested: a subsystem is a block with its own blocks, connections and
// layout. Full names, such as "controller/gain", are what Julia uses for blocks.
function levelAt(path) {
  let level = app.root;
  for (const name of path) level = level.blocks.find(b => b.name === name);
  return level;
}
const prefixOf = path => path.map(name => name + "/").join("");
export const fullName = name => prefixOf(app.path) + name;
export const isSubsystem = block => block.type === "Subsystem";
export const isReference = block => block.type === "ModelReference";      // a model in another file

// The extra input that makes a subsystem run, or null if it always does.
export const controlPort = block => !(isSubsystem(block) || isReference(block)) || (block.runs ?? "always") === "always" ? null
  : block.runs === "enabled" ? "enable" : "trigger";

export function* allBlocks(level = app.root, prefix = "") {
  for (const block of level.blocks) {
    yield { block, name: prefix + block.name };
    if (isSubsystem(block)) yield* allBlocks(block, `${prefix}${block.name}/`);
  }
}

// Show another diagram, as far as `path` exists.
export function enter(path) {
  let level = app.root;
  const found = [];
  for (const name of path) {
    level = level.blocks.find(b => b.name === name && isSubsystem(b));
    if (!level) break;
    found.push(name);
  }
  if (prefixOf(found) !== prefixOf(app.path)) { app.selection.clear(); app.wire = null; }
  app.path = found;
}

// What is wrong in the diagram shown. A problem further inside marks its subsystem.
export function problemsHere() {
  const prefix = fullName("");
  const wrong = new Set(app.problems.flatMap(p => p.blocks).filter(name => name.startsWith(prefix))
    .map(name => name.slice(prefix.length).split("/")[0]));
  const wires = new Set(app.problems.filter(p => p.connection !== null && p.at === prefix).map(p => p.connection - 1));
  return { wrong, wires };
}

export const findBlock = name => app.doc.blocks.find(b => b.name === name);
export const typeOf = block => app.library.get(block.type);
export const place = name => app.doc.layout[name] ??= { x: 0, y: 0 };
export function portsOf(block) {
  if (isSubsystem(block)) {
    const inner = type => block.blocks.filter(b => b.type === type).map(b => ({ name: b.name, size: Array.isArray(b.size) ? b.size : [] }));
    const control = controlPort(block);
    return { inputs: [...inner("Inport"), ...(control ? [{ name: control, size: [] }] : [])], outputs: inner("Outport") };
  }
  return app.ports[fullName(block.name)] ?? typeOf(block)?.ports ?? { inputs: [], outputs: [] };
}
export const split = path => { const k = path.indexOf("."); return [path.slice(0, k), path.slice(k + 1)]; };
export const settingValue = (block, setting) => block[setting.name] ?? setting.default;

// ---- History ----

// Each entry holds the model as text, and the diagram in which the change was made.
let past = [], future = [], saved = JSON.stringify(app.root);
const snapshot = () => JSON.stringify(app.root);
export const canUndo = () => past.length > 0;
export const canRedo = () => future.length > 0;
export const isDirty = () => snapshot() !== saved;
export const markSaved = (text = snapshot()) => { saved = text; app.onChange(); };
export { snapshot };

// Make one undoable change to the diagram shown, or to the whole model. Returns whether anything changed.
export function edit(change) {
  const before = snapshot();
  change(app.doc, app.root);
  return commit(before);
}

// Finish a change made gradually, such as a drag, that began at `before`.
export function commit(before) {
  if (snapshot() === before) return false;
  past.push({ text: before, path: app.path });
  if (past.length > 200) past.shift();
  future = [];
  changed();
  return true;
}

function travel(from, to) {
  if (from.length === 0) return;
  const { text, path } = from.pop();
  to.push({ text: snapshot(), path });
  app.root = JSON.parse(text);
  enter(path);
  changed();
}
export const undo = () => travel(past, future);
export const redo = () => travel(future, past);

export function replaceDocument(doc) {
  app.root = { ...emptyDocument(), ...doc };
  app.path = [];
  past = []; future = [];
  app.ports = {};
  app.selection.clear();
  app.wire = null;
  const lost = tidyDocument(app.root);
  saved = snapshot();
  changed();
  return lost;
}

// Show the model as it was changed in Julia. It can be undone, like a change made here.
function adopt({ document, drawing }) {
  app.drawing = drawing;
  past.push({ text: snapshot(), path: app.path });
  future = [];
  app.root = { ...emptyDocument(), ...document };
  tidyDocument(app.root);
  app.behind = false;
  changed();
}

// Look for changes made in Julia, unless the user is in the middle of something here.
export async function fetchChanges() {
  const number = checkNumber;
  const answer = await inTurn(() => call("changes", { drawing: app.drawing }));
  if (answer.document && app.linked && number === checkNumber) adopt(answer);
}

// Leave out entries the editor cannot show, and place blocks without a position.
// Returns how many were left out.
function tidyDocument(doc) {
  const names = new Set();
  const count = () => doc.blocks.length + doc.connections.length;
  for (const key of ["blocks", "connections"]) if (!Array.isArray(doc[key])) doc[key] = [];
  for (const key of doc === app.root ? ["simulation", "variables", "layout"] : ["layout"]) {
    if (typeof doc[key] !== "object" || Array.isArray(doc[key])) doc[key] = {};
  }
  if (doc === app.root && doc.linear_points) {
    doc.linear_points = [doc.linear_points].flat().filter(p => typeof p?.signal === "string" && typeof p.type === "string");
  }
  if (doc === app.root && (typeof doc.analysis !== "object" || Array.isArray(doc.analysis))) delete doc.analysis;
  const before = count();
  doc.blocks = doc.blocks.filter(b => typeof b?.name === "string" && typeof b.type === "string"
    && !names.has(b.name) && names.add(b.name));
  doc.connections = doc.connections.filter(c => typeof c?.from === "string" && typeof c.to === "string");
  for (const c of doc.connections) if (!Array.isArray(c.bends) || !c.bends.every(Number.isFinite)) delete c.bends;
  const lost = before - count();
  arrange(doc);
  return doc.blocks.filter(isSubsystem).reduce((total, b) => total + tidyDocument(b), lost);
}

function changed() {
  enter(app.path);
  const names = new Set(app.doc.blocks.map(b => b.name));
  for (const name of app.selection) if (!names.has(name)) app.selection.delete(name);
  for (const name of Object.keys(app.doc.layout)) if (!names.has(name)) delete app.doc.layout[name];
  if (!app.doc.connections.some(c => c.to === app.wire)) app.wire = null;
  app.onChange();
  scheduleCheck();
}

// ---- Checking, done by Julia so that the rules exist only once ----

let checkTimer, checkNumber = 0;
let lastRun = { number: -1, problems: [] };

// Show what a run found. It stays until the model changes, even if a check of the
// same model finishes later, because a run also reports unfinished work.
export function setRunProblems(problems) {
  lastRun = { number: checkNumber, problems };
  app.problems = problems;
}

function scheduleCheck() {
  clearTimeout(checkTimer);
  checkNumber++;
  checkTimer = setTimeout(check, 60);
}

// One at a time, so that each request knows what the one before it did to the model in Julia.
let lastTurn = Promise.resolve();
function inTurn(action) {
  const turn = lastTurn.then(action);
  lastTurn = turn.catch(() => {});
  return turn;
}

// Also called when only the Julia workspace may have changed.
export const check = () => inTurn(checkNow);
async function checkNow() {
  const number = checkNumber;
  try {
    const answer = await ask("check", app.linked ? { drawing: app.drawing } : {});
    if (answer.document) { if (app.linked) adopt(answer); return; }
    if (app.linked && answer.drawing) { app.drawing = answer.drawing; app.behind = answer.behind; }
    if (number !== checkNumber) return;     // the model has changed since
    Object.assign(app.ports, answer.blocks);
    if (JSON.stringify(answer.workspace) !== JSON.stringify(app.workspace)) lastRun.number = -1;
    app.workspace = answer.workspace;
    app.sharesWorkspace = answer.shares_workspace;
    app.problems = lastRun.number === number ? lastRun.problems : answer.problems.filter(p => p.level === "error");
    if (app.linked && answer.trouble) app.behind = true;
    if (answer.trouble) app.problems = [{ level: "error", message: answer.trouble, blocks: [], connection: null, at: "" }, ...app.problems];
  } catch (error) {
    app.problems = [{ level: "error", message: error.message, blocks: [], connection: null, at: "" }];
  }
  app.onChange();
}

// Every { param } and { expr } in the settings of a block, also among the values given to another model.
export const usesOfVariables = block => Object.entries(block)
  .flatMap(([key, value]) => key === "variables" && isReference(block) ? Object.values(value ?? {}) : [value])
  .filter(value => typeof value?.param === "string" || typeof value?.expr === "string");
// The names in one of these. In an expression, a name before a bracket is a function.
const namesIn = value => value.param !== undefined ? [value.param] : value.expr.match(/(?<![\p{L}\p{N}_.])[\p{L}_][\p{L}\p{N}_]*(?!\s*\(|[\p{L}\p{N}_])/gu) ?? [];

// The workspace variables this model uses. Its own variables come first.
export function usedFromWorkspace() {
  const wanted = new Set([...allBlocks()].flatMap(({ block }) => usesOfVariables(block).flatMap(namesIn)));
  return app.workspace.filter(v => wanted.has(v.name) && !(v.name in app.root.variables));
}

// ---- Changes to the model ----

function freeName(wanted, taken = new Set(app.doc.blocks.map(b => b.name))) {
  if (!taken.has(wanted)) return wanted;
  const stem = wanted.replace(/\d+$/, "") || "block";
  let k = 2;
  while (taken.has(stem + k)) k++;
  return stem + k;
}

// The tag of a block, and the tags of a kind of block in a diagram.
const tagOf = block => String(block.tag ?? "A");
const tagsOf = (doc, type) => doc.blocks.filter(b => b.type === type).map(tagOf);

// The tags that a From block in the diagram shown can use.
export const usableTags = () => [...new Set([...tagsOf(app.doc, "Goto"),
  ...[...allBlocks()].filter(({ block }) => block.type === "Goto" && block.scope === "global").map(({ block }) => tagOf(block))])];

// A new Goto gets a tag of its own, and a new From the tag of the first Goto still without one.
function firstTag(type) {
  if (type === "From") {
    const sent = usableTags(), received = tagsOf(app.doc, "From");
    return sent.find(tag => !received.includes(tag)) ?? sent.at(-1) ?? "A";
  }
  const taken = new Set([...allBlocks()].filter(({ block }) => block.type === "Goto").map(({ block }) => tagOf(block)));
  for (let k = 0; ; k++) {
    const tag = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"[k % 26] + (k < 26 ? "" : Math.floor(k / 26));
    if (!taken.has(tag)) return tag;
  }
}

export function addBlock(type, x, y) {
  const name = freeName({ Inport: "in1", Outport: "out1" }[type] ?? type.replace(/(?<=[a-z])(?=[A-Z])/g, "_").toLowerCase());
  app.selection = new Set([name]);
  app.wire = null;
  const tag = type === "Goto" || type === "From" ? { tag: firstTag(type) } : {};
  edit(doc => {
    doc.blocks.push(type !== "Subsystem" ? { name, type, ...tag } : { name, type,
      blocks: [{ name: "in1", type: "Inport" }, { name: "out1", type: "Outport" }],
      connections: [{ from: "in1.out", to: "out1.in" }],
      layout: { in1: { x: 60, y: 100 }, out1: { x: 260, y: 100 } } });
    doc.layout[name] = { x, y };
  });
  return name;
}

// An input has one source, so a new wire replaces the old one.
// The name of a signal is kept on every wire that carries it.
export const signalName = (from, doc = app.doc) => doc.connections.find(c => c.from === from && c.name)?.name ?? "";
const wireOf = (from, to, name, bends) => ({ from, to, ...(name ? { name } : {}), ...(bends ? { bends } : {}) });

// A wire placed by hand has `bends`, explained in routing.js. Others find their own way.
export const wireTo = to => app.doc.connections.find(c => c.to === to);
export function setBends(to, bends) {
  if (bends) wireTo(to).bends = bends; else delete wireTo(to).bends;
}
export const shiftBends = (bends, dx, dy) => bends.map((at, k) => at + (k % 2 === 0 ? dx : dy));
// The wires placed by hand that begin and end at some of these blocks, and so move along with them.
export const wiresWithin = names => app.doc.connections.filter(c => c.bends && names.has(split(c.from)[0]) && names.has(split(c.to)[0]))
  .map(({ to, bends }) => ({ to, bends }));
export function moveSelection(dx, dy) {
  edit(() => {
    for (const name of app.selection) { place(name).x += dx; place(name).y += dy; }
    for (const { to, bends } of wiresWithin(app.selection)) setBends(to, shiftBends(bends, dx, dy));
  });
}

// What is wrong with a name for the signal from an output, or "".
export function problemWithName(from, name) {
  if (/[./,[\]"\p{Cc}]/u.test(name)) return "A signal name cannot contain any of . / , [ ] and \"";
  const other = name && app.doc.connections.find(c => c.name === name && c.from !== from);
  return other ? `"${name}" is already the name of the signal from ${other.from}` : "";
}
export function nameSignal(from, name) {
  edit(doc => { for (const c of doc.connections) if (c.from === from) { if (name) c.name = name; else delete c.name; } });
}

export function connect(from, to) {
  const replaced = app.doc.connections.some(c => c.to === to && c.from !== from);
  app.selection.clear();
  app.wire = to;
  edit(doc => {
    if (doc.connections.some(c => c.to === to && c.from === from)) return;
    doc.connections = doc.connections.filter(c => c.to !== to);
    doc.connections.push(wireOf(from, to, signalName(from, doc)));
  });
  return replaced;
}

// The choices for trimming and linearising name signals and blocks in full, so they must
// follow when a name such as "controller/gain" changes. `port` renames only that signal.
function moveAnalysis(root, from, to, port = false) {
  const move = name => typeof name !== "string" ? name : name === from ? to
    : !port && name.startsWith(from) && "./[".includes(name[from.length]) ? to + name.slice(from.length) : name;
  for (const list of [root.linear_points, ...Object.values(root.analysis ?? {})]) {
    if (Array.isArray(list)) list.forEach((entry, k) => { if (entry?.signal) entry.signal = move(entry.signal); else list[k] = move(entry); });
  }
}

// Drop the linear analysis points whose signal is gone. `gone` tells that from its name.
function dropPoints(root, gone) {
  root.linear_points = (root.linear_points ?? []).filter(p => !gone(p.signal));
  if (root.linear_points.length === 0) delete root.linear_points;
}

// Port blocks are the ports of the subsystem they are in, so its own wires must follow
// when one is renamed, or removed (`to` is null).
function movePort(root, from, to) {
  if (app.path.length === 0) return;
  const outside = levelAt(app.path.slice(0, -1)), old = `${app.path.at(-1)}.${from}`;
  if (to === null) dropPoints(root, signal => signal === `${app.path.join("/")}.${from}`);
  if (to === null) outside.connections = outside.connections.filter(c => c.from !== old && c.to !== old);
  else for (const c of outside.connections) for (const end of ["from", "to"]) if (c[end] === old) c[end] = `${app.path.at(-1)}.${to}`;
  const whole = app.path.join("/");
  if (to !== null) moveAnalysis(root, `${whole}.${from}`, `${whole}.${to}`, true);
}
const isPort = block => block.type === "Inport" || block.type === "Outport";

export function deleteSelection() {
  const gone = app.selection;
  edit((doc, root) => {
    for (const b of doc.blocks) if (gone.has(b.name) && isPort(b)) movePort(root, b.name, null);
    doc.blocks = doc.blocks.filter(b => !gone.has(b.name));
    dropPoints(root, signal => [...gone].some(name => signal.startsWith(fullName(name)) && "./".includes(signal[fullName(name).length] ?? ".")));
    doc.connections = doc.connections.filter(c => c.to !== app.wire
      && !gone.has(split(c.from)[0]) && !gone.has(split(c.to)[0]));
  });
}

export function rename(from, to) {
  if (app.selection.delete(from)) app.selection.add(to);
  app.ports[fullName(to)] = app.ports[fullName(from)];
  delete app.ports[fullName(from)];
  edit((doc, root) => {
    if (isPort(findBlock(from))) movePort(root, from, to);
    findBlock(from).name = to;
    doc.layout[to] = doc.layout[from];
    delete doc.layout[from];
    moveAnalysis(root, fullName(from), fullName(to));
    const move = path => split(path)[0] === from ? to + path.slice(from.length) : path;
    for (const c of doc.connections) { c.from = move(c.from); c.to = move(c.to); }
  });
}

// Changing a setting can remove ports, such as an input of a Sum. Wires to those
// ports go too, as part of the same undo step. `values` maps settings to values,
// with undefined for the default. Resolves to what is now wrong with the block.
let settingChange = Promise.resolve([]);
export const settled = () => settingChange;      // wait for this before using the model
// `also(doc)` can change more in the same step.
export function changeSettings(name, values, also) {
  settingChange = settingChange.then(() => applySettings(name, values, also));
  return settingChange;
}

async function applySettings(name, values, also) {
  const block = findBlock(name), full = fullName(name);
  if (!block) return [];
  const set = block => {
    for (const [setting, value] of Object.entries(values)) {
      if (value === undefined) delete block[setting]; else block[setting] = value;
    }
  };
  const before = JSON.stringify(block);
  set(block);                              // for a moment, to copy the changed model
  const trial = structuredClone(app.root);
  for (const key of Object.keys(block)) delete block[key];
  Object.assign(block, JSON.parse(before));
  let ports, problems = [];
  try {
    const answer = await ask("check", { document: trial });
    ports = answer.blocks[full];
    problems = answer.problems.filter(p => p.level === "error" && p.blocks.includes(full)).map(p => p.message);
  } catch { /* the normal check after the edit reports this */ }
  if (fullName(name) !== full || !findBlock(name)) return [];     // the user has moved on
  edit((doc, root) => {
    set(findBlock(name));
    if (!ports) return;                    // the value is wrong; keep the wires while it is fixed
    app.ports[full] = ports;
    // A single input is called `in`, and the first of several `in1`.
    for (const [old, now] of [["in", "in1"], ["in1", "in"]]) {
      if (ports.inputs.some(p => p.name === old) || !ports.inputs.some(p => p.name === now)) continue;
      for (const c of doc.connections) if (c.to === `${name}.${old}`) c.to = `${name}.${now}`;
    }
    const exists = (path, list) => split(path)[0] !== name || list.some(p => p.name === split(path)[1]);
    dropPoints(root, signal => signal.startsWith(full + ".") && ![...ports.outputs, ...ports.inputs].some(p => signal === `${full}.${p.name}`));
    doc.connections = doc.connections.filter(c => exists(c.from, ports.outputs) && exists(c.to, ports.inputs));
    also?.(doc);
  });
  return problems;
}

// Connect an output to a scope, which takes signals of any size and as many as wanted.
// `input` is where, or nothing for the first free one, or a new one.
export async function connectToScope(from, block, input) {
  const inputs = portsOf(block).inputs, source = split(from);
  const isFree = p => !app.doc.connections.some(c => c.to === `${block.name}.${p.name}`);
  let k = inputs.findIndex(p => input ? p.name === input : isFree(p));
  if (k < 0) k = inputs.length;
  const size = portsOf(findBlock(source[0])).outputs.find(p => p.name === source[1])?.size ?? [];
  const sizes = inputs.map(p => p.size);
  sizes[k] = size;
  const same = sizes.every(s => String(s) === String(sizes[0]));
  const values = { inputs: same ? sizes.length : sizes, size: same && sizes[0].length ? sizes[0] : undefined };
  if (k === inputs.length && block.labels) values.labels = `${block.labels}, ${source[0]}`;
  await changeSettings(block.name, values, doc => {
    const to = `${block.name}.${sizes.length === 1 ? "in" : `in${k + 1}`}`;
    doc.connections = [...doc.connections.filter(c => c.to !== to), wireOf(from, to, signalName(from, doc))];
  });
}

export function flipSelection() {
  edit(() => {
    for (const name of app.selection) {
      const at = place(name);
      if (at.flipped) delete at.flipped; else at.flipped = true;
    }
  });
}

let clipboard = null;
export function copySelection() {
  if (app.selection.size === 0) return false;
  const chosen = app.selection;
  clipboard = structuredClone({
    blocks: app.doc.blocks.filter(b => chosen.has(b.name)),
    connections: app.doc.connections.filter(c => chosen.has(split(c.from)[0]) && chosen.has(split(c.to)[0])),
    layout: Object.fromEntries([...chosen].map(name => [name, place(name)])),
  });
  return true;
}

export function paste() {
  if (!clipboard) return;
  const taken = new Set(app.doc.blocks.map(b => b.name)), names = {};
  for (const b of clipboard.blocks) taken.add(names[b.name] = freeName(b.name, taken));
  const move = path => { const [block, port] = split(path); return names[block] + "." + port; };
  app.selection = new Set(Object.values(names));
  app.wire = null;
  for (const at of Object.values(clipboard.layout)) { at.x += 30; at.y += 30; }
  for (const c of clipboard.connections) if (c.bends) c.bends = shiftBends(c.bends, 30, 30);
  const copy = structuredClone(clipboard);
  edit(doc => {
    for (const b of copy.blocks) {
      doc.layout[names[b.name]] = copy.layout[b.name];
      doc.blocks.push({ ...b, name: names[b.name] });
    }
    // A name stays with the original if that is in this diagram.
    const used = new Set(doc.connections.map(c => c.name));
    for (const c of copy.connections) doc.connections.push(wireOf(move(c.from), move(c.to), used.has(c.name) ? "" : c.name, c.bends));
  });
}

// Put the selected blocks into a new subsystem. Returns its name, or why it cannot be.
export function groupSelection() {
  const doc = app.doc, chosen = doc.blocks.filter(b => app.selection.has(b.name));
  if (chosen.length === 0) return { problem: "Select the blocks to group first." };
  if (chosen.some(isPort)) return { problem: "Inport and Outport blocks belong to this diagram, so they cannot be grouped." };
  const isInside = path => app.selection.has(split(path)[0]);
  const spots = chosen.map(b => place(b.name));
  const left = Math.min(...spots.map(at => at.x)), right = Math.max(...spots.map(at => at.x)), top = Math.min(...spots.map(at => at.y));
  const name = freeName("subsystem");
  const inner = { name, type: "Subsystem", blocks: [], connections: [], layout: {} };
  const taken = new Set(chosen.map(b => b.name)), ports = new Map(), outside = [];

  // One port for each signal that enters or leaves, however many wires carry it.
  const portFor = (from, type) => {
    if (ports.has(from)) return ports.get(from);
    const [block, output] = split(from);
    const port = freeName(output === "out" ? (type === "Inport" ? block : `${block}_out`) : output, taken);
    const size = portsOf(findBlock(block)).outputs.find(p => p.name === output)?.size ?? [];
    taken.add(port);
    ports.set(from, port);
    inner.blocks.push({ name: port, type, ...(size.length ? { size: [...size] } : {}) });
    inner.layout[port] = { x: type === "Inport" ? left - 120 : right + 160,
      y: top + 60 * (inner.blocks.filter(b => b.type === type).length - 1) };
    return port;
  };
  const known = doc.connections.filter(c => findBlock(split(c.from)[0]) && findBlock(split(c.to)[0]));
  for (const c of known) {
    if (isInside(c.from) && isInside(c.to)) inner.connections.push({ ...c });
    else if (isInside(c.to)) {
      const isNew = !ports.has(c.from), port = portFor(c.from, "Inport");
      inner.connections.push(wireOf(`${port}.out`, c.to, c.name));
      if (isNew) outside.push(wireOf(c.from, `${name}.${port}`, c.name));
    } else if (isInside(c.from)) {
      const isNew = !ports.has(c.from), port = portFor(c.from, "Outport");
      if (isNew) inner.connections.push(wireOf(c.from, `${port}.in`, c.name));
      outside.push(wireOf(`${name}.${port}`, c.to, c.name));
    } else outside.push({ ...c });
  }
  // A tag used on both sides now has to reach from one diagram into the other.
  const rest = doc.blocks.filter(b => !chosen.includes(b));
  const splitTags = new Set([...tagsOf({ blocks: rest }, "From").filter(tag => tagsOf({ blocks: chosen }, "Goto").includes(tag)),
    ...tagsOf({ blocks: chosen }, "From").filter(tag => tagsOf({ blocks: rest }, "Goto").includes(tag))]);
  const widened = b => b.type === "Goto" && splitTags.has(tagOf(b)) ? { ...b, scope: "global" } : b;
  for (const b of chosen) { inner.blocks.push(structuredClone(widened(b))); inner.layout[b.name] = { ...place(b.name) }; }
  const middle = list => Math.round(list.reduce((a, b) => a + b, 0) / list.length / 10) * 10;
  const at = { x: middle(spots.map(s => s.x)), y: middle(spots.map(s => s.y)) };
  app.selection = new Set([name]);
  app.wire = null;
  edit((level, root) => {
    for (const b of chosen) moveAnalysis(root, fullName(b.name), fullName(`${name}/${b.name}`));
    level.blocks = [...rest.map(widened), inner];
    level.connections = outside;
    level.layout[name] = at;
  });
  return { name };
}

// Give a position to blocks without one, such as a model saved from Julia code:
// in columns, each block to the right of what feeds it.
function arrange(doc) {
  const known = new Set(doc.blocks.map(b => b.name));
  for (const [name, at] of Object.entries(doc.layout)) {
    if (!known.has(name) || !Number.isFinite(at?.x) || !Number.isFinite(at?.y)) delete doc.layout[name];
  }
  const lost = doc.blocks.filter(b => !doc.layout[b.name]);
  if (lost.length === 0) return;
  const sources = name => doc.connections.filter(c => split(c.to)[0] === name).map(c => split(c.from)[0]);
  const column = new Map(), active = new Set();
  const depth = name => {
    if (column.has(name)) return column.get(name);
    if (active.has(name) || !known.has(name)) return -1;    // a feedback wire
    active.add(name);
    const value = 1 + Math.max(-1, ...sources(name).map(depth));
    active.delete(name);
    column.set(name, value);
    return value;
  };
  const starts = lost.filter(b => sources(b.name).length === 0);
  for (const b of [...starts, ...lost]) depth(b.name);
  const placed = Object.values(doc.layout);
  const top = placed.length ? Math.max(...placed.map(at => at.y)) + 120 : 60;
  const rows = {};
  for (const b of lost) {
    const k = column.get(b.name) ?? 0;
    rows[k] = (rows[k] ?? -1) + 1;
    doc.layout[b.name] = { x: 60 + 150 * k, y: top + 90 * rows[k] };
  }
}
