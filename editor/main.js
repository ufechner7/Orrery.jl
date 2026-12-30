import { call, sayGoodbye } from "./api.js";
import { byId, html, toast } from "./dom.js";
import { allBlocks, app, ask, canRedo, canUndo, check, copySelection, deleteSelection, edit, emptyDocument, enter, fetchChanges, flipSelection,
  fullName, groupSelection, isDirty, isReference, isSubsystem, markSaved, moveSelection, paste, redo, replaceDocument, setRunProblems, settled, snapshot, undo, usedFromWorkspace, wouldLose } from "./model.js";
import { addInMiddle, busyWithMouse, cancelGesture, draw, fit, onOpenBlock, zoom } from "./canvas.js";
import { openAnalysis } from "./analysis.js";
import { openCode } from "./code.js";
import { openDialog } from "./dialog.js";
import { drawInspector, onOpenReference } from "./inspector.js";
import { anyOpen, followResults, keepScopes, openPlots, openScope, setResults, setStale } from "./scopes.js";
import { thumbnail } from "./shapes.js";

// Where Save writes: a file Julia opened, one chosen in this window, or nowhere yet.
let file = null;           // { path } or { handle, name }
let running = false;
let paused = false, canContinue = false;
let liveKeys = new Set();     // the keys that the running model listens to
const held = new Set();
let plotsOnly = false;     // a window from `plot_signals`, without a model
let modelOfRun = null;     // the model as it was when last run

// ---- Drawing everything ----

// Everything that affects the results of a run, so not where blocks and wires are.
const isLayout = (key, value) => (key === "layout" && typeof value === "object" && !Array.isArray(value)) || (key === "bends" && Array.isArray(value));
const essentials = () => { const { name, analysis, linear_points, ...rest } = app.root;
  if (rest.simulation.from === "trim") rest.analysis = analysis;
  return JSON.stringify([rest, usedFromWorkspace()], (key, value) => isLayout(key, value) ? undefined : value); };

app.onChange = () => {
  draw();
  drawInspector();
  drawProblems();
  byId("undo").disabled = !canUndo();
  byId("redo").disabled = !canRedo();
  byId("flip").disabled = app.selection.size === 0;
  byId("group").disabled = app.selection.size === 0;
  byId("delete").disabled = app.selection.size === 0 && !app.wire;
  byId("hint").hidden = app.doc.blocks.length > 0;
  const stop = byId("stop-time");
  if (document.activeElement !== stop) stop.value = app.root.simulation.stop ?? 10;
  const { solver = "variable", step = 0.001, from } = app.root.simulation, fixed = isFixed(solver);
  if (document.activeElement !== byId("step")) byId("step").value = step;
  byId("solver").value = solver;
  byId("step-size").hidden = !fixed;
  byId("solver-name").textContent = (fixed ? `Fixed step of ${step} s, ${byId("solver").selectedOptions[0]?.text.slice(7) ?? solver}` : `Variable step, ${solver === "stiff" ? "Rodas5P" : "Tsit5"}`)
    + (from === "trim" ? ", from the trimmed point" : "");
  const name = file?.path?.split(/[\\/]/).at(-1) ?? file?.name ?? (app.linked ? "In the Julia workspace, not saved to a file" : "Not saved to a file");
  byId("file-name").textContent = (isDirty() ? "● " : "") + name;
  byId("file-name").title = isDirty() ? "There are unsaved changes" : "";
  byId("path-bar").replaceChildren(...[app.root.name, ...app.path].flatMap((name, k) => ["▸ ",
    k === app.path.length ? html("strong", {}, name) : html("button", { class: "link", onclick: () => goTo(app.path.slice(0, k)) }, name), " "]));
  byId("state").textContent = running ? paused ? "Paused" : "Running…" : app.linked && app.behind ? "The model in the workspace waits until this is put right" : app.problems.length ? `${app.problems.length} problem(s)` : "Ready";
  document.body.classList.toggle("running", running);
  byId("run").disabled = running;
  byId("stop").disabled = byId("pause").disabled = !running;
  byId("pause").setAttribute("aria-pressed", paused);
  byId("continue").disabled = running || !canContinue;
  byId("real-time").checked = (app.root.simulation.pace ?? 0) > 0;
  byId("real-time").disabled = running;
  keepScopes(new Set([...allBlocks()].filter(({ block }) => block.type === "Scope").map(({ name }) => name)));
  document.title = `${isDirty() ? "● " : ""}${app.root.name} – Embody`;
  if (modelOfRun !== null) setStale(essentials() !== modelOfRun);
};

// Show another diagram of the model.
const isFixed = solver => solver !== "variable" && solver !== "stiff";

function goTo(path) {
  enter(path);
  app.onChange();
  fit();
}

function drawProblems() {
  const panel = byId("problems");
  panel.hidden = app.problems.length === 0;
  panel.replaceChildren(...app.problems.map(p => {
    const inWire = p.connection !== null, path = (inWire ? p.at : p.blocks[0] ?? "").split("/").slice(0, -1);
    const show = () => { if (path.join("/") !== app.path.join("/")) goTo(path); };
    const choose = () => {
      show();
      app.selection = new Set(p.blocks.map(name => name.split("/")).filter(parts => parts.slice(0, -1).join("/") === path.join("/")).map(parts => parts.at(-1)));
      app.wire = inWire ? app.doc.connections[p.connection - 1]?.to ?? null : null;
      app.onChange();
    };
    const remove = () => { show(); edit(doc => { doc.connections.splice(p.connection - 1, 1); }); };
    const where = p.blocks.length === 1 ? p.blocks[0] + ": " : "";
    return html("div", { class: "problem" }, html("span", { "aria-hidden": "true" }, "⚠"),
      p.blocks.length || inWire ? html("button", { class: "link", onclick: choose }, where + p.message) : html("span", {}, p.message),
      inWire && html("button", { onclick: remove }, "Remove wire"));
  }));
}

function drawLibrary() {
  const wanted = byId("search").value.trim().toLowerCase();
  const types = [...app.library.values()].filter(t => `${t.name} ${t.summary} ${t.category}`.toLowerCase().includes(wanted));
  const categories = [...new Set(types.map(t => t.category))];
  byId("library-list").replaceChildren(...categories.flatMap(category => [
    html("h2", {}, category),
    html("div", { class: "library-grid" }, types.filter(t => t.category === category).map(t => html("button", {
      class: "library-item", draggable: "true", title: `${t.summary}. Drag it in, or click to add it.`,
      ondragstart: event => event.dataTransfer.setData("text/plain", t.name),
      onclick: () => addInMiddle(t.name),
    }, thumbnail(t), t.name.replace(/(?<=[a-z])(?=[A-Z])/g, "\u200b")))),
  ]), types.length === 0 ? html("p", {}, "No blocks match.") : "");
}

// ---- Running ----

async function run(goOn = false) {
  if (running) return;
  running = true;
  paused = false;
  await finishTyping();
  await check();            // the workspace may have changed
  app.onChange();
  const model = essentials();
  try {
    const request = ask("simulate", { go_on: goOn });
    watchRun();
    const answer = await request;
    if (answer.problems) {
      setRunProblems(answer.problems);
      if (shownLive) setResults([]);
    }
    else {
      setRunProblems([]);
      const first = modelOfRun === null;
      setResults(answer.scopes, answer.runs);
      if (first && !anyOpen() && answer.scopes.length) openScope(answer.scopes[0].name);
      if (answer.scopes.length === 0) toast("The model ran. Use Plot signals to see any signal, or add a Scope.");
      if (answer.not_set.length) toast(`Not stored in the workspace: ${answer.not_set.join(", ")}. The name is already something else there.`, 8);
      modelOfRun = model;
      canContinue = true;
      if (answer.stopped) toast(`Stopped at ${Number(answer.time.toPrecision(5))} s. Continue goes on from there.`);
      else if (answer.behind > 0.5) toast(`The model could not keep up with real time, and lost ${answer.behind.toFixed(1)} s. A longer step or sample time helps.`, 8);
    }
  } catch (error) {
    toast(error.message, 8);
  }
  running = false;
  liveKeys = new Set();
  held.clear();
  app.onChange();
}

// ---- While it runs ----

let shownLive = false;        // whether the scopes show a run that is still going on
const wait = seconds => new Promise(done => setTimeout(done, 1000 * seconds));

async function watchRun() {
  let number = null;
  shownLive = false;
  while (running) {
    await wait(0.2);
    if (!running) return;
    let answer;
    try { answer = await call("live", { plots: true, run: number }); } catch { continue; }
    if (!running || !answer.running) continue;
    if (liveKeys.size === 0 && answer.keys.length) {
      liveKeys = new Set(answer.keys);
      toast(`This window sends these keys to the model: ${answer.keys.join(", ")}`, 6);
    }
    if (answer.runs) {
      number = answer.runs.at(-1).number;
      const first = modelOfRun === null && !shownLive;
      shownLive = true;
      setResults(answer.scopes, answer.runs);
      if (first && !anyOpen() && answer.scopes.length) openScope(answer.scopes[0].name);
    } else if (number !== null) followResults(answer.from, answer.to);
    if (!paused && answer.to !== undefined) byId("state").textContent = `Running: ${answer.to.toFixed(1)} s`;
  }
}

function pause() {
  if (!running) return;
  paused = !paused;
  app.onChange();
  return call("live", { paused });
}

const keyName = event => event.key === " " ? "space" : event.key.toLowerCase();
// One request after the other, or a release could overtake its press. A short press lasts long enough
// for the model to see it.
let sending = false, unsent = [];
async function sendKeys() {
  unsent.push([...held]);
  if (sending) return;
  sending = true;
  try {
    while (running && unsent.length) {
      // After a pause, only the first change and the last state matter.
      if (unsent.length > 4) unsent.splice(1, unsent.length - 2);
      await call("live", { keys: unsent.shift() });
      await wait(0.03);
    }
  } catch { /* the run itself reports that the server is gone */ }
  unsent = [];
  sending = false;
}
function pilotKey(event, down) {
  const key = keyName(event);
  if (!running || !liveKeys.has(key)) return false;
  if (down && (event.ctrlKey || event.metaKey || event.target.matches("input, select, textarea"))) return false;
  event.preventDefault();
  if (down !== held.has(key)) {
    if (down) held.add(key); else held.delete(key);
    sendKeys();
  }
  return true;
}
// In front of everything else, because a scope or button may have the focus.
window.addEventListener("keydown", event => { if (pilotKey(event, true)) event.stopPropagation(); }, true);
window.addEventListener("keyup", event => { if (pilotKey(event, false)) event.stopPropagation(); }, true);
window.addEventListener("blur", () => { if (held.size) { held.clear(); sendKeys(); } });

onOpenBlock(block => {
  if (block.type === "Scope") openScope(fullName(block.name));
  else if (isSubsystem(block)) goTo([...app.path, block.name]);
  else if (isReference(block) && block.file) openReference(block);
  else openDialog(block);
});

// Another model that this one uses. Its changes count here once it is saved.
const openReference = guard(async block => { await ask("open_file", { file: block.file }); toast(`Opening ${block.file}…`); });
onOpenReference(openReference);

function group() {
  const { problem } = groupSelection();
  if (problem) toast(problem);
}

// ---- Files ----

const pickers = "showOpenFilePicker" in window;     // Edge and Chrome
const fileTypes = { types: [{ description: "Embody model", accept: { "application/toml": [".toml"] } }] };
const mayDiscard = () => !wouldLose() || confirm("Discard the unsaved changes to this model?");

function show(doc, newFile, place = newFile?.path ? "file" : "unknown", linked = false) {
  if (app.linked && !linked) toast("This window no longer shows the model of the workspace. That model stays as it was.", 6);
  app.linked = linked;
  app.behind = false;
  file = newFile;
  app.place = place;
  modelOfRun = null;
  canContinue = false;
  setResults([]);
  keepScopes(new Set());
  const lost = replaceDocument(doc);
  fit();
  if (lost) toast(`${lost} entries could not be shown and will be left out when you save.`, 8);
}

async function openText(text, newFile) {
  show((await call("parse", { text })).document, newFile);
}

async function open() {
  if (!mayDiscard()) return;
  if (!pickers) { byId("file-input").click(); return; }
  const [handle] = await window.showOpenFilePicker(fileTypes);
  await openText(await (await handle.getFile()).text(), { handle, name: handle.name });
}

byId("file-input").addEventListener("change", guard(async event => {
  const [chosen] = event.target.files;
  event.target.value = "";
  if (chosen) await openText(await chosen.text(), { name: chosen.name });
}));

// Apply a value still being typed.
async function finishTyping() {
  document.activeElement?.blur();
  await settled();
}

async function save() {
  await finishTyping();
  const state = snapshot();
  if (file?.path) {
    try {
      await call("save", { document: app.root });
    } catch (error) {
      if (error.status !== 409) throw error;
      if (!confirm("Another program has changed this file. Replace it with the model shown here?")) return;
      await call("save", { document: app.root, overwrite: true });
    }
  } else if (file?.handle) await writeTo(file.handle);
  else return saveAs();
  markSaved(state);
  toast("Saved.", 1.5);
}

async function writeTo(handle) {
  const { text } = await call("format", { document: app.root });
  const stream = await handle.createWritable();
  await stream.write(text);
  await stream.close();
}

async function saveAs() {
  await finishTyping();
  const suggestedName = (app.root.name.replace(/[^\p{L}\p{N}_-]+/gu, "_") || "model") + ".toml";
  if (pickers) {
    const handle = await window.showSaveFilePicker({ suggestedName, ...fileTypes });
    const state = snapshot();
    await writeTo(handle);
    file = { handle, name: handle.name };
    app.place = "unknown";
    markSaved(state);
    toast("Saved.", 1.5);
  } else {
    const { text } = await call("format", { document: app.root });
    const link = html("a", { download: suggestedName, href: URL.createObjectURL(new Blob([text])) });
    link.click();
    URL.revokeObjectURL(link.href);
    markSaved();
  }
}

// Show a failure instead of losing it in the console. Closing a file dialog is not one.
function guard(action) {
  return async (...args) => {
    try { await action(...args); } catch (error) { if (error.name !== "AbortError") toast(error.message, 8); }
  };
}

// ---- Buttons and keys ----

const duplicate = () => { if (copySelection()) paste(); };
const actions = {
  "new": () => { if (mayDiscard()) show(emptyDocument(), null); },
  open: guard(open), save: guard(save), "save-as": guard(saveAs), run: guard(() => run()), continue: guard(() => run(true)), pause: guard(pause), stop: guard(() => call("stop")),
  analyse: guard(async () => { await finishTyping(); openAnalysis(problems => { setRunProblems(problems); app.onChange(); }); }),
  signals: () => openPlots(),
  "c-code": guard(async () => { await finishTyping(); await openCode(problems => { setRunProblems(problems); app.onChange(); }, answer => {
    setResults(answer.scopes, answer.runs);
    modelOfRun = essentials();
    app.onChange();
  }); }),
  undo, redo, flip: flipSelection, group, delete: deleteSelection, fit, "zoom-in": () => zoom(1.25), "zoom-out": () => zoom(0.8),
};
for (const [id, action] of Object.entries(actions)) byId(id).addEventListener("click", () => action());

byId("examples").addEventListener("change", guard(async event => {
  const name = event.target.value;
  event.target.value = "";
  if (name && mayDiscard()) show((await call("example", { name })).document, null, "example");
}));

byId("stop-time").addEventListener("change", event => {
  const stop = Number(event.target.value);
  if (stop > 0 && Number.isFinite(stop)) edit((_, doc) => { doc.simulation.stop = stop; });
  else { toast("The stop time must be a positive number of seconds."); event.target.value = app.root.simulation.stop; }
});
byId("solver").addEventListener("change", event => edit((_, doc) => {
  const solver = event.target.value;
  if (solver === "variable") delete doc.simulation.solver; else doc.simulation.solver = solver;
  if (isFixed(solver)) doc.simulation.step ??= 0.001; else delete doc.simulation.step;
}));
byId("real-time").addEventListener("change", event => edit((_, doc) => {
  if (event.target.checked) doc.simulation.pace = 1; else delete doc.simulation.pace;
}));
byId("step").addEventListener("change", event => {
  const step = Number(event.target.value);
  if (step > 0 && Number.isFinite(step)) edit((_, doc) => { doc.simulation.step = step; });
  else { toast("The step must be a positive number of seconds."); event.target.value = app.root.simulation.step; }
});
byId("search").addEventListener("input", drawLibrary);

document.addEventListener("keydown", event => {
  if (byId("dialog").open || plotsOnly) return;
  if (event.target.closest(".scope-window") && !(event.ctrlKey || event.metaKey)) return;
  const typing = event.target.matches("input, select"), key = event.key.toLowerCase();
  const does = action => { event.preventDefault(); action(); };
  if (event.ctrlKey || event.metaKey) {
    if (key === "s") return does(event.shiftKey ? actions["save-as"] : actions.save);
    if (key === "o") return does(actions.open);
    if (key === "enter") return does(actions.run);
    if (typing) return;
    if (key === "z") return does(event.shiftKey ? redo : undo);
    if (key === "y") return does(redo);
    if (key === "c") return does(copySelection);
    if (key === "x") return does(() => { if (copySelection()) deleteSelection(); });
    if (key === "v") return does(paste);
    if (key === "d") return does(duplicate);
    if (key === "g") return does(group);
    if (key === "a") return does(() => { app.selection = new Set(app.doc.blocks.map(b => b.name)); app.wire = null; app.onChange(); });
    return;
  }
  if (typing) return;
  if (key === "delete" || key === "backspace") return does(deleteSelection);
  if (key === "escape") return does(() => {
    if (!cancelGesture() && app.selection.size === 0 && !app.wire && app.path.length) return goTo(app.path.slice(0, -1));
    app.selection.clear(); app.wire = null; app.onChange();
  });
  if (event.target.matches("button")) return;       // Space presses the button
  if (key === "f") return does(flipSelection);
  if (key === " ") return does(fit);
  const step = { arrowleft: [-10, 0], arrowright: [10, 0], arrowup: [0, -10], arrowdown: [0, 10] }[key];
  if (step && app.selection.size) does(() => moveSelection(...step));
});

// Hide a side panel, or bring it back.
for (const button of document.querySelectorAll(".fold")) {
  button.addEventListener("click", event => {
    const panel = byId(button.getAttribute("aria-controls")), open = panel.hidden;
    panel.hidden = !open;
    button.setAttribute("aria-expanded", open);
    button.title = `${open ? "Hide" : "Show"} the ${button.textContent.toLowerCase()}`;
    if (event.detail) byId("canvas").focus();     // after a click, Space fits the model rather than press this again
  });
}

window.addEventListener("beforeunload", event => { if (!plotsOnly && wouldLose()) event.preventDefault(); });
window.addEventListener("pagehide", sayGoodbye);
window.addEventListener("focus", () => { if (!running && !plotsOnly) check(); });     // back from the Julia prompt

// A model of the workspace may be changed at the Julia prompt at any time.
async function watchWorkspace() {
  const busy = running || document.hidden || busyWithMouse() || document.querySelector("dialog[open]") || (document.hasFocus() && document.activeElement?.matches("input, textarea"));
  if (app.linked && !busy) {
    try { await fetchChanges(); } catch { /* the next check reports it */ }
  }
  setTimeout(watchWorkspace, 1000);
}

// ---- Start ----

// Fill the screen when first opened, but leave the size alone on a reload. Browsers allow this only for
// a window of its own, not for a tab.
if (!sessionStorage.getItem("opened")) {
  sessionStorage.setItem("opened", "yes");
  if (outerWidth < screen.availWidth || outerHeight < screen.availHeight) {
    moveTo(screen.availLeft ?? 0, screen.availTop ?? 0);
    resizeTo(screen.availWidth, screen.availHeight);
  }
}

try {
  const start = await call("start");
  if (start.plots) {
    plotsOnly = true;
    document.body.classList.add("plots-only");
    document.title = "Signals – Embody";
    setResults([], start.runs);
    openPlots({ ...start.plots, compare: "all" });
  } else {
    for (const type of start.library) app.library.set(type.name, type);
    for (const name of start.examples) byId("examples").append(html("option", { value: name }, name.replaceAll("_", " ")));
    drawLibrary();
    const linked = start.in_workspace;
    if (linked) app.drawing = start.drawing;
    show(start.document ?? emptyDocument(), start.path ? { path: start.path } : null, undefined, linked);
    if (start.unsaved) markSaved("");
    if (linked) watchWorkspace();
  }
} catch (error) {
  toast(error.message, 60);
}
