// The panel on the right: settings of the selected block, or of the model.
import { byId, control, html } from "./dom.js";
import { allBlocks, app, changeSettings, edit, enter, findBlock, fullName, isReference, isSubsystem, nameSignal, problemWithName, rename, setBends, signalName, typeOf, usedFromWorkspace, usesOfVariables } from "./model.js";
import { POINT_TYPES, pointChoice, setPoint } from "./points.js";
import { formatValue, NAME, parseValue, placeholder } from "./values.js";

const panel = byId("inspector");
let shown = "";
let openReference = () => {};       // set by main.js, because it starts another window
export const onOpenReference = action => { openReference = action; };

const SHORTCUTS = [["Drag port to port", "Connect"], ["Double-click", "Parameters, scope or contents"], ["Wheel", "Zoom"],
  ["Right-drag", "Move the view"], ["Drag wire", "Move that part of it"], ["Double-click wire", "Name the signal"], ["Right-click wire", "Name, linear analysis point"], ["Shift+click", "Select several"], ["F", "Flip"], ["Ctrl+G", "Group into a subsystem"], ["Esc", "Leave a subsystem"], ["Delete", "Delete"],
  ["Ctrl+C, V, D", "Copy, paste, duplicate"], ["Ctrl+Z, Y", "Undo, redo"], ["Ctrl+Enter", "Run"], ["Space", "Fit to window"]];

export function drawInspector() {
  const block = app.selection.size === 1 && !app.wire ? findBlock([...app.selection][0]) : null;
  const messages = block ? app.problems.filter(p => p.blocks.includes(fullName(block.name))).map(p => p.message) : [];
  // Rebuild only when something shown here has changed, to keep what is being typed.
  const now = JSON.stringify([block, messages, app.place, app.selection.size, app.wire, app.path, app.root.linear_points, app.wire && app.doc.connections, !block && app.root.variables, !block && app.root.name,
    !block && [app.workspace, app.sharesWorkspace, usedFromWorkspace()]]);
  if (now === shown) return;
  shown = now;
  const focused = panel.contains(document.activeElement) ? document.activeElement.dataset.key : null;
  panel.replaceChildren(...(block ? blockPanel(block, messages) : app.wire ? wirePanel() : app.selection.size > 1
    ? [html("h1", {}, `${app.selection.size} blocks selected`)] : modelPanel()));
  if (focused) panel.querySelector(`[data-key="${CSS.escape(focused)}"]`)?.focus();
}

// A text box that applies its value on Enter or when left. `apply` throws to refuse it.
function textBox(key, value, apply, { options, ...attributes } = {}) {
  const complaint = html("small", { class: "complaint", role: "alert" });
  const input = control(value, options, { "data-key": key, spellcheck: "false", autocomplete: "off", ...attributes });
  const finish = () => {
    if (input.value === value) { complaint.textContent = ""; input.classList.remove("wrong"); return; }
    try {
      apply(input.value.trim());
      value = input.value;
      complaint.textContent = "";
      input.classList.remove("wrong");
    } catch (error) {
      complaint.textContent = error.message;
      input.classList.add("wrong");
    }
  };
  input.addEventListener("change", finish);
  input.addEventListener("keydown", event => {
    if (event.key === "Escape") { input.value = value; finish(); input.blur(); }
  });
  return { input, complaint };
}

function field(label, help, { input, complaint }) {
  input.id = "field-" + input.dataset.key;
  return html("div", { class: "field" }, html("label", { for: input.id }, label), input, help && html("small", {}, help), complaint);
}

function checkName(name, taken) {
  if (!NAME.test(name)) throw new Error("use letters, digits and _, starting with a letter");
  if (taken) throw new Error(`"${name}" is already used`);
}

function blockPanel(block, messages) {
  const type = typeOf(block);
  return [
    html("h1", {}, `Properties: ${type?.name ?? block.type}`),
    html("p", {}, type?.summary ?? "This type of block is not available."),
    ...messages.map(m => html("p", { class: "complaint" }, "⚠ " + m)),
    field("Name", null, textBox("name", block.name, name => {
      checkName(name, name !== block.name && findBlock(name));
      rename(block.name, name);
    })),
    isSubsystem(block) && html("button", { onclick: () => { enter([...app.path, block.name]); app.onChange(); } }, "Open"),
    isReference(block) && block.file && html("button", { onclick: () => openReference(block) }, "Open in its own window"),
    isReference(block) && app.place === "unknown" && html("p", {}, "The folder of this model is not known, so its files are looked for in Julia's "
      + "current folder. To use the folder of the model, open it with open_editor(\"model.toml\")."),
    ...(type?.settings ?? []).map(s => field(s.label, s.help, textBox("set-" + s.name, formatValue(block[s.name] ?? s.default, s.kind),
      text => { changeSettings(block.name, { [s.name]: parseValue(text, s.kind) }); },
      { options: s.options, placeholder: placeholder(s) }))),
  ].filter(Boolean);
}

function wirePanel() {
  const wire = app.doc.connections.find(c => c.to === app.wire);
  if (!wire) return modelPanel();
  return [
    html("h1", {}, "Properties: signal"),
    html("p", {}, `${wire.from} → ${wire.to}`),
    field("Signal name", "Shown on the wire, in scopes and in plots. In Julia, out[\"name\"] is the signal.", textBox("signal-name", signalName(wire.from), name => {
      const problem = problemWithName(wire.from, name);
      if (problem) throw new Error(problem);
      nameSignal(wire.from, name);
    })),
    html("div", { class: "field" }, html("label", { for: "field-point" }, "Linear analysis point"),
      pointChoice(wire.from, { id: "field-point", "data-key": "point" }),
      html("small", {}, "Where a linear model begins or ends. Used by linearise, here and in scripts.")),
    wire.bends && html("button", { onclick: () => edit(() => setBends(wire.to)), title: "Forget where this wire was dragged to" }, "Route automatically"),
  ].filter(Boolean);
}

function pointsPanel() {
  const points = app.root.linear_points ?? [];
  if (points.length === 0) return [];
  return [html("h2", {}, "Linear analysis points"), ...points.map(({ signal, type }) => html("div", { class: "point" },
    html("span", {}, `${signal}: ${(POINT_TYPES[type] ?? type).toLowerCase()}`),
    html("button", { onclick: () => setPoint(signal, ""), title: "Remove", "aria-label": `Remove the point on ${signal}` }, "×")))];
}

function renameIn(value, from, to) {
  if (value.param === from) value.param = to;
  if (value.expr !== undefined) value.expr = value.expr.replace(/(?<![\p{L}\p{N}_])[\p{L}_][\p{L}\p{N}_]*(?!\s*\()/gu, name => name === from ? to : name);
}

function renameVariable(doc, from, to) {
  doc.variables = Object.fromEntries(Object.entries(doc.variables).map(([k, v]) => [k === from ? to : k, v]));
  for (const { block } of allBlocks(doc)) for (const value of usesOfVariables(block)) {
    renameIn(value, from, to);
  }
  for (const list of Object.values(doc.analysis ?? {})) if (Array.isArray(list)) for (const entry of list) {
    if (typeof entry?.value === "object" && entry.value) renameIn(entry.value, from, to);
  }
}

function variableRow(name) {
  const label = textBox("var-name-" + name, name, to => {
    checkName(to, to !== name && to in app.root.variables);
    edit((_, doc) => renameVariable(doc, name, to));
  }, { "aria-label": "Variable name" });
  const value = textBox("var-" + name, formatValue(app.root.variables[name], "number"), text => {
    const parsed = parseValue(text, "number");
    if (parsed === undefined || parsed.param || parsed.expr) throw new Error("a variable needs a number");
    edit((_, doc) => { doc.variables[name] = parsed; });
  }, { "aria-label": `Value of ${name}` });
  const remove = html("button", { title: `Delete ${name}`, "aria-label": `Delete ${name}`,
    onclick: () => edit((_, doc) => { delete doc.variables[name]; }) }, "×");
  return html("div", {}, html("div", { class: "variable" }, label.input, value.input, remove), label.complaint, value.complaint);
}

function addVariable() {
  let k = 1;
  while (`K${k}` in app.root.variables) k++;
  edit((_, doc) => { doc.variables[`K${k}`] = 1; });
  panel.querySelector(`[data-key="var-name-K${k}"]`)?.select();
}

// Variables defined at the Julia prompt. They are changed there, not here.
function workspacePanel() {
  if (!app.sharesWorkspace) return [];
  const used = new Set(usedFromWorkspace().map(v => v.name));
  const note = name => name in app.root.variables ? "model's own value is used" : used.has(name) ? "in use" : "";
  const most = 100, rows = app.workspace.slice(0, most);
  return [
    html("h2", {}, "Julia workspace"),
    html("p", {}, rows.length ? "Blocks can use these too. Change them at the Julia prompt."
      : "Define a variable at the Julia prompt, such as Kp = 3, then type its name in any block."),
    rows.length > 0 && html("table", { class: "workspace" }, html("tbody", {}, rows.map(({ name, value }) =>
      html("tr", {}, html("td", {}, name), html("td", {}, value, note(name) && html("small", {}, note(name))))))),
    app.workspace.length > most && html("p", {}, `and ${app.workspace.length - most} more`),
    html("p", {}, "After a run, the variable out holds every signal."),
  ].filter(Boolean);
}

function modelPanel() {
  return [
    html("h1", {}, "Properties: model"),
    field("Name", null, textBox("model-name", app.root.name, name => {
      if (!name) throw new Error("a model needs a name");
      edit((_, doc) => { doc.name = name; });
    })),
    html("h2", {}, "Model variables"),
    html("p", {}, "Saved with the model. Type a name in any block to use it."),
    ...Object.keys(app.root.variables).map(variableRow),
    html("button", { onclick: addVariable }, "Add variable"),
    ...pointsPanel(),
    ...workspacePanel(),
    html("h2", {}, "Shortcuts"),
    html("table", { class: "shortcuts" }, html("tbody", {}, SHORTCUTS.map(([keys, what]) =>
      html("tr", {}, html("td", {}, keys), html("td", {}, what))))),
  ];
}
