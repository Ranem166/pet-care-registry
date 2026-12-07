const appRoot = document.querySelector("#app");
const toastRegion = document.querySelector("#toast-region");

const state = {
  user: null,
  role: null,
  resources: [],
  resourceMap: new Map(),
  lookups: {},
  active: "overview",
  rows: [],
  filters: {},
  connection: "checking",
  mobileNavOpen: false,
};

const navMeta = {
  overview: ["Overview", "⌂", "Home"],
  owners: ["Owners", "♧", "Registry"],
  pets: ["Pets", "✦", "Registry"],
  appointments: ["Appointments", "◷", "Care"],
  vaccinations: ["Vaccinations", "✚", "Care"],
  medical_records: ["Medical records", "▤", "Care"],
  adoption_listings: ["Adoption listings", "♡", "Adoption"],
  adoption_applications: ["Applications", "⇢", "Adoption"],
  reports: ["Reports", "▥", "Insights"],
};

const pageCopy = {
  overview: ["Registry overview", "A clear view of the care and adoption records in this workspace."],
  owners: ["Owners", "Keep contact details and account links with each registered owner."],
  pets: ["Pet registry", "Find a pet by name, species, breed, health or adoption status."],
  appointments: ["Appointments", "Schedule and review visits with clinic staff and veterinarians."],
  vaccinations: ["Vaccinations", "Track each dose and the next date a pet is due."],
  medical_records: ["Medical records", "Review diagnoses, treatment and notes for each visit."],
  adoption_listings: ["Adoption listings", "Manage pets currently looking for a home."],
  adoption_applications: ["Applications", "Review adoption requests and record a decision."],
  reports: ["Care reports", "Upcoming vaccinations, clinic appointments and completed adoptions."],
};

async function api(path, options = {}) {
  const response = await fetch(path, {
    credentials: "same-origin",
    headers: { "Content-Type": "application/json", ...(options.headers || {}) },
    ...options,
  });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) {
    const error = new Error(body.error || `Request failed (${response.status}).`);
    error.status = response.status;
    throw error;
  }
  return body;
}

function escapeHtml(value) {
  return String(value ?? "").replace(/[&<>"']/g, (char) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
  })[char]);
}

function initials(name = "") {
  return name.split(/\s+/).filter(Boolean).slice(0, 2).map((part) => part[0]).join("").toUpperCase() || "P";
}

function showToast(message, type = "success") {
  const toast = document.createElement("div");
  toast.className = `toast ${type === "error" ? "error" : ""}`;
  toast.setAttribute("role", type === "error" ? "alert" : "status");
  toast.textContent = message;
  toastRegion.append(toast);
  window.setTimeout(() => toast.remove(), 4600);
}

function titleCase(value = "") {
  return String(value).replaceAll("_", " ").replace(/\b\w/g, (letter) => letter.toUpperCase());
}

function formatValue(key, value) {
  if (value === null || value === undefined || value === "") return "—";
  if (key === "status" || key === "adoption_status" || key === "health_status" || key === "due_state") {
    const cls = String(value).toLowerCase().replace(/\s+/g, "-");
    return `<span class="status ${escapeHtml(cls)}">${escapeHtml(titleCase(value))}</span>`;
  }
  if (key === "start_time" || key === "end_time") return escapeHtml(String(value).slice(0, 5));
  if (key.endsWith("_date") || key === "appt_date") return escapeHtml(String(value).slice(0, 10));
  return escapeHtml(value);
}

function renderLogin(errorMessage = "") {
  state.user = null;
  appRoot.innerHTML = `
    <section class="login-screen">
      <div class="login-visual">
        <div class="visual-head"><span class="brand-mark" aria-hidden="true">✦</span><span>Pet Care Registry</span></div>
        <div class="visual-copy">
          <span class="eyebrow">Care, clearly connected</span>
          <h1>Every pet’s story, in one place.</h1>
          <p>Clinic visits, vaccination dates and adoption journeys stay linked to the pets they belong to.</p>
        </div>
        <div class="visual-foot">CS351 · Pet Care &amp; Adoption Registry</div>
      </div>
      <div class="login-panel">
        <div class="login-card">
          <p class="eyebrow">Welcome back</p>
          <h2>Sign in to your registry</h2>
          <p>Use your project account to manage the records available to your role.</p>
          <form class="login-form" id="login-form">
            <div class="field"><label for="username">Username</label><input id="username" name="username" autocomplete="username" required placeholder="Your username" /></div>
            <div class="field"><label for="password">Password</label><input id="password" name="password" type="password" autocomplete="current-password" required placeholder="Your password" /></div>
            <button class="button login-submit" type="submit">Sign in</button>
            ${errorMessage ? `<p class="hint" role="alert">${escapeHtml(errorMessage)}</p>` : ""}
          </form>
          <div class="demo-account"><strong>Sample administrator</strong><br />Username: <code>admin_sara</code> · Password: <code>Sara@2026</code><br /><span>Available after loading the supplied sample SQL.</span></div>
        </div>
      </div>
    </section>`;
  document.querySelector("#login-form").addEventListener("submit", onLogin);
}

async function onLogin(event) {
  event.preventDefault();
  const form = new FormData(event.currentTarget);
  const button = event.currentTarget.querySelector("button[type=submit]");
  button.disabled = true;
  button.textContent = "Signing in…";
  try {
    await api("/api/login", { method: "POST", body: JSON.stringify({ username: form.get("username"), password: form.get("password") }) });
    await loadSession();
  } catch (error) {
    renderLogin(error.message);
  }
}

async function loadSession() {
  try {
    const { user } = await api("/api/me");
    if (!user) return renderLogin();
    state.user = user;
    state.role = user.role;
    const [resourceResponse, lookups] = await Promise.all([api("/api/resources"), api("/api/lookups")]);
    state.resources = resourceResponse.resources;
    state.resourceMap = new Map(state.resources.map((item) => [item.key, item]));
    state.lookups = lookups;
    await checkConnection();
    renderShell();
    await renderPage(state.active);
  } catch (error) {
    if (error.status === 401) return renderLogin();
    renderLogin(error.message);
  }
}

async function checkConnection() {
  try {
    await api("/api/health");
    state.connection = "connected";
  } catch { state.connection = "offline"; }
}

function renderShell() {
  const resourceKeys = new Set(state.resources.map((item) => item.key));
  const visibleNav = ["overview", ...Object.keys(navMeta).filter((key) => resourceKeys.has(key)), ...(isStaff() ? ["reports"] : [])];
  let previousGroup = "";
  const nav = visibleNav.map((key) => {
    const [label, icon, group] = navMeta[key];
    const section = group !== previousGroup ? `<li class="nav-section">${escapeHtml(group)}</li>` : "";
    previousGroup = group;
    return `${section}<li><button class="nav-link ${state.active === key ? "active" : ""}" data-route="${key}"><span class="nav-icon" aria-hidden="true">${icon}</span>${escapeHtml(label)}</button></li>`;
  }).join("");
  appRoot.innerHTML = `
    <div class="shell">
      <aside class="sidebar ${state.mobileNavOpen ? "open" : ""}" id="sidebar">
        <div class="brand-lockup"><span class="brand-mark" aria-hidden="true">✦</span><span class="brand-name">Pet Care Registry<span class="brand-caption">Clinic + adoption records</span></span></div>
        <ul class="nav-list">${nav}</ul>
        <div class="sidebar-spacer"></div>
        <div class="side-note"><strong>Records stay connected</strong>Visits, vaccines and adoption requests link back to each pet profile.</div>
        <div class="user-panel"><span class="avatar">${escapeHtml(initials(state.user.full_name))}</span><div class="user-info"><div class="user-name">${escapeHtml(state.user.full_name || state.user.username)}</div><div class="user-role">${escapeHtml(titleCase(state.role))}</div></div><button class="signout" id="signout" aria-label="Sign out">Exit</button></div>
      </aside>
      <section class="workspace">
        <header class="topbar">
          <div><button class="mobile-menu" id="mobile-menu" aria-expanded="${state.mobileNavOpen}"><span aria-hidden="true">☰</span> Menu</button><div class="page-kicker">Pet Care &amp; Adoption Registry</div><h1 class="page-title" id="page-title">Overview</h1><p class="page-subtitle" id="page-subtitle"></p></div>
          <div class="topbar-actions"><span class="connection-pill ${state.connection === "offline" ? "offline" : ""}"><span class="connection-dot"></span>${state.connection === "connected" ? "MySQL connected" : "Database status"}</span></div>
        </header>
        <div id="page-content"></div>
      </section>
    </div>`;
  document.querySelectorAll("[data-route]").forEach((button) => button.addEventListener("click", () => navigate(button.dataset.route)));
  document.querySelector("#signout").addEventListener("click", signOut);
  document.querySelector("#mobile-menu").addEventListener("click", () => {
    state.mobileNavOpen = !state.mobileNavOpen;
    document.querySelector("#sidebar").classList.toggle("open", state.mobileNavOpen);
    document.querySelector("#mobile-menu").setAttribute("aria-expanded", String(state.mobileNavOpen));
  });
}

function isStaff() { return ["administrator", "clinic_staff", "veterinarian", "shelter_staff"].includes(state.role); }

async function navigate(route) {
  state.active = route;
  state.mobileNavOpen = false;
  renderShell();
  await renderPage(route);
}

async function signOut() {
  try { await api("/api/logout", { method: "POST", body: "{}" }); } catch {}
  state.active = "overview";
  state.resources = [];
  renderLogin();
}

async function renderPage(route) {
  const [title, subtitle] = pageCopy[route] || pageCopy.overview;
  const titleNode = document.querySelector("#page-title");
  if (!titleNode) return;
  titleNode.textContent = title;
  document.querySelector("#page-subtitle").textContent = subtitle;
  const target = document.querySelector("#page-content");
  target.innerHTML = `<div class="panel"><div class="loading-state">Loading ${escapeHtml(title.toLowerCase())}…</div></div>`;
  if (route === "overview") return renderOverview(target);
  if (route === "reports") return renderReports(target);
  if (!state.resourceMap.has(route)) {
    target.innerHTML = `<div class="panel"><div class="empty-state"><strong>Page not available</strong>Your role does not have access to this record group.</div></div>`;
    return;
  }
  return renderResource(route, target);
}

async function renderOverview(target) {
  try {
    const stats = await api("/api/summary");
    const cards = [
      ["Registered pets", stats.pets, "✦"], ["Owners", stats.owners, "♧"],
      ["Visits today", stats.appointmentsToday, "◷"], ["Overdue vaccines", stats.overdueVaccinations, "✚"],
    ];
    const quick = [
      ["pets", "Search pet profiles", "Filter by age, health and adoption status"],
      ["appointments", "Manage appointments", "Create a visit or review today’s schedule"],
      ["vaccinations", "Update vaccine dates", "Keep due and overdue dates visible"],
      ["adoption_listings", "Open adoption listings", "Check current availability and applications"],
    ].filter(([key]) => state.resourceMap.has(key));
    target.innerHTML = `
      <div class="dashboard-grid">${cards.map(([label, value, mark]) => `<article class="metric"><span class="metric-mark">${mark}</span><div class="metric-label">${escapeHtml(label)}</div><div class="metric-value">${escapeHtml(value)}</div></article>`).join("")}</div>
      <div class="dashboard-columns">
        <section class="panel"><div class="panel-head"><div><h2>Go to a record</h2><p>Common tasks for clinic and shelter teams</p></div></div><div class="panel-body"><div class="quick-actions">${quick.map(([route, label, desc]) => `<button class="quick-action" data-quick-route="${route}"><strong>${escapeHtml(label)}</strong><span>${escapeHtml(desc)}</span></button>`).join("")}</div><div class="welcome-note">The registry connects owners, pets, clinics and adoption records through the same MySQL data. Deleting a linked record is blocked by the database.</div></div></section>
        <section class="panel"><div class="panel-head"><div><h2>Today’s attention</h2><p>Records that may need a follow-up</p></div></div><div class="panel-body"><div class="report-highlight"><div><div class="report-note">Overdue vaccinations</div><strong>${escapeHtml(stats.overdueVaccinations)}</strong></div><span class="status ${stats.overdueVaccinations ? "overdue" : "healthy"}">${stats.overdueVaccinations ? "Review due dates" : "Up to date"}</span></div><div class="report-highlight"><div><div class="report-note">Active adoption listings</div><strong>${escapeHtml(stats.activeListings)}</strong></div><span class="status available">Available</span></div></div></section>
      </div>`;
    target.querySelectorAll("[data-quick-route]").forEach((button) => button.addEventListener("click", () => navigate(button.dataset.quickRoute)));
  } catch (error) { target.innerHTML = errorPanel(error.message); }
}

function errorPanel(message) {
  return `<div class="panel"><div class="empty-state"><strong>Couldn’t load this view</strong>${escapeHtml(message)}</div></div>`;
}

async function renderResource(key, target) {
  const resource = state.resourceMap.get(key);
  const title = resource.title;
  const createButton = resource.permissions.create ? `<button class="button" id="add-record">＋ Add ${escapeHtml(title.replace(/s$/, ""))}</button>` : "";
  const isPets = key === "pets";
  target.innerHTML = `
    <div class="toolbar"><div class="filters">
      <label class="filter-control search"><span class="filter-label">Search ${escapeHtml(title.toLowerCase())}</span><input id="filter-search" type="search" placeholder="Name, breed, status…" /></label>
      ${isPets ? `<label class="filter-control"><span class="filter-label">Species</span><select id="filter-species"><option value="">All species</option>${(state.lookups.species || []).map((v) => `<option>${escapeHtml(v)}</option>`).join("")}</select></label>
      <label class="filter-control"><span class="filter-label">Health</span><select id="filter-health"><option value="">Any health status</option>${(state.lookups.healthStatuses || []).map((v) => `<option>${escapeHtml(v)}</option>`).join("")}</select></label>
      <label class="filter-control"><span class="filter-label">Adoption</span><select id="filter-adoption"><option value="">Any status</option>${(state.lookups.adoptionStatuses || []).map((v) => `<option>${escapeHtml(v)}</option>`).join("")}</select></label>
      <label class="filter-control age-filter"><span class="filter-label">Age from</span><input id="filter-age-min" type="number" min="0" max="80" placeholder="Years" /></label>
      <label class="filter-control age-filter"><span class="filter-label">Age to</span><input id="filter-age-max" type="number" min="0" max="80" placeholder="Years" /></label>` : ""}
      </div>${createButton}</div>
    <section class="panel"><div class="panel-head"><div><h2>${escapeHtml(title)}</h2><p>${isPets ? "Search and filter without losing the link to each owner or adoption listing." : "Records are read from the connected database; changes are saved directly to MySQL."}</p></div><span class="connection-pill"><span class="connection-dot"></span>Live records</span></div><div class="table-wrap" id="table-wrap"><div class="loading-state">Loading records…</div></div></section>
    <p class="results-count" id="results-count"></p>`;
  const reload = debounce(() => loadRows(key), 260);
  document.querySelector("#filter-search").addEventListener("input", reload);
  for (const id of ["filter-species", "filter-health", "filter-adoption", "filter-age-min", "filter-age-max"]) {
    document.querySelector(`#${id}`)?.addEventListener("input", reload);
    document.querySelector(`#${id}`)?.addEventListener("change", reload);
  }
  document.querySelector("#add-record")?.addEventListener("click", () => openForm(key, "create"));
  await loadRows(key);
}

function debounce(fn, delay) {
  let timer;
  return (...args) => { window.clearTimeout(timer); timer = window.setTimeout(() => fn(...args), delay); };
}

async function loadRows(key) {
  const wrap = document.querySelector("#table-wrap");
  if (!wrap) return;
  const params = new URLSearchParams();
  const q = document.querySelector("#filter-search")?.value.trim();
  if (q) params.set("q", q);
  const fields = { species: "#filter-species", health_status: "#filter-health", adoption_status: "#filter-adoption", age_min: "#filter-age-min", age_max: "#filter-age-max" };
  for (const [param, selector] of Object.entries(fields)) {
    const value = document.querySelector(selector)?.value;
    if (value) params.set(param, value);
  }
  wrap.innerHTML = `<div class="loading-state">Loading records…</div>`;
  try {
    const result = await api(`/api/${key}?${params.toString()}`);
    state.rows = result.rows;
    renderTable(key, result.rows);
    document.querySelector("#results-count").textContent = `${result.rows.length} ${result.rows.length === 1 ? "record" : "records"} shown (maximum 250).`;
  } catch (error) { wrap.innerHTML = `<div class="empty-state"><strong>Couldn’t load records</strong>${escapeHtml(error.message)}</div>`; }
}

function renderTable(key, rows) {
  const resource = state.resourceMap.get(key);
  const wrap = document.querySelector("#table-wrap");
  if (!wrap) return;
  if (!rows.length) {
    wrap.innerHTML = `<div class="empty-state"><strong>No ${escapeHtml(resource.title.toLowerCase())} found</strong>Clear a filter or add the first record.</div>`;
    return;
  }
  const headings = resource.columns.map((column) => `<th scope="col">${escapeHtml(titleCase(column))}</th>`).join("");
  const actions = resource.permissions.update || resource.permissions.delete;
  wrap.innerHTML = `<table><thead><tr>${headings}${actions ? "<th scope=\"col\">Actions</th>" : ""}</tr></thead><tbody>${rows.map((row) => `
    <tr>${resource.columns.map((column) => `<td>${formatValue(column, row[column])}</td>`).join("")}${actions ? `<td><div class="row-actions">${resource.permissions.update ? `<button class="button secondary compact" data-edit="${escapeHtml(row[resource.id])}">Edit</button>` : ""}${resource.permissions.delete ? `<button class="button danger compact" data-delete="${escapeHtml(row[resource.id])}">Delete</button>` : ""}</div></td>` : ""}</tr>`).join("")}</tbody></table>`;
  wrap.querySelectorAll("[data-edit]").forEach((button) => button.addEventListener("click", () => {
    const row = rows.find((item) => Number(item[resource.id]) === Number(button.dataset.edit));
    openForm(key, "update", row);
  }));
  wrap.querySelectorAll("[data-delete]").forEach((button) => button.addEventListener("click", () => deleteRow(key, button.dataset.delete)));
}

async function deleteRow(key, id) {
  const resource = state.resourceMap.get(key);
  if (!window.confirm(`Delete this ${resource.title.replace(/s$/, "").toLowerCase()}? MySQL will block the deletion if another record depends on it.`)) return;
  try {
    await api(`/api/${key}/${id}`, { method: "DELETE" });
    showToast("Record deleted.");
    await loadRows(key);
  } catch (error) { showToast(error.message, "error"); }
}

function optionsFor(field) {
  if (field.options) return field.options.map((value) => ({ id: value, label: titleCase(value) }));
  return state.lookups[field.source] || [];
}

function fieldHtml(field, currentValue, index) {
  const id = `field-${index}-${field.name}`;
  const value = currentValue ?? field.default ?? "";
  const required = field.required ? "required" : "";
  const full = field.type === "textarea" ? "full" : "";
  const hint = field.name === "next_due_date" ? `<span class="hint">Leave blank if no follow-up date is scheduled.</span>` : "";
  if (field.type === "select") {
    const opts = optionsFor(field).map((option) => {
      const selected = String(option.id) === String(value) ? "selected" : "";
      return `<option value="${escapeHtml(option.id)}" ${selected}>${escapeHtml(option.label)}</option>`;
    }).join("");
    return `<div class="field ${full}"><label for="${id}">${escapeHtml(field.label)}</label><select id="${id}" name="${escapeHtml(field.name)}" ${required}><option value="">${field.required ? "Choose one" : "None"}</option>${opts}</select>${hint}</div>`;
  }
  if (field.type === "textarea") return `<div class="field ${full}"><label for="${id}">${escapeHtml(field.label)}</label><textarea id="${id}" name="${escapeHtml(field.name)}" ${required}>${escapeHtml(value)}</textarea>${hint}</div>`;
  return `<div class="field ${full}"><label for="${id}">${escapeHtml(field.label)}</label><input id="${id}" name="${escapeHtml(field.name)}" type="${escapeHtml(field.type || "text")}" value="${escapeHtml(value)}" ${required} />${hint}</div>`;
}

function openForm(key, mode, row = {}) {
  const resource = state.resourceMap.get(key);
  const fields = resource.fields[mode];
  if (!fields?.length) return showToast("Your role can view this record, but cannot change it.", "error");
  const modal = document.createElement("div");
  modal.className = "modal-backdrop";
  modal.id = "modal-backdrop";
  modal.innerHTML = `<section class="modal" role="dialog" aria-modal="true" aria-labelledby="modal-title"><header class="modal-head"><div><span class="eyebrow">${mode === "create" ? "New record" : "Update record"}</span><h2 id="modal-title">${mode === "create" ? "Add " : "Edit "}${escapeHtml(resource.title.replace(/s$/, "").toLowerCase())}</h2><p>Required links are checked by the database before this record is saved.</p></div><button class="modal-close" type="button" aria-label="Close dialog">×</button></header><form class="modal-form" id="record-form">${fields.map((field, index) => fieldHtml(field, row[field.name], index)).join("")}</form><footer class="modal-foot"><button class="button ghost" type="button" id="cancel-form">Cancel</button><button class="button" type="submit" form="record-form">${mode === "create" ? "Save record" : "Save changes"}</button></footer></section>`;
  document.body.append(modal);
  const close = () => modal.remove();
  modal.querySelector(".modal-close").addEventListener("click", close);
  modal.querySelector("#cancel-form").addEventListener("click", close);
  modal.addEventListener("click", (event) => { if (event.target === modal) close(); });
  modal.querySelector("#record-form").addEventListener("submit", async (event) => {
    event.preventDefault();
    const button = modal.querySelector("button[type=submit]");
    button.disabled = true;
    button.textContent = "Saving…";
    const values = Object.fromEntries(new FormData(event.currentTarget).entries());
    try {
      if (mode === "create") await api(`/api/${key}`, { method: "POST", body: JSON.stringify(values) });
      else await api(`/api/${key}/${row[resource.id]}`, { method: "PUT", body: JSON.stringify(values) });
      close();
      showToast(mode === "create" ? "Record added." : "Changes saved.");
      await loadRows(key);
    } catch (error) {
      showToast(error.message, "error");
      button.disabled = false;
      button.textContent = mode === "create" ? "Save record" : "Save changes";
    }
  });
  modal.querySelector("input,select,textarea")?.focus();
  const esc = (event) => { if (event.key === "Escape") { close(); document.removeEventListener("keydown", esc); } };
  document.addEventListener("keydown", esc);
}

async function renderReports(target) {
  if (!isStaff()) return target.innerHTML = errorPanel("Reports are only available to clinic and shelter staff.");
  try {
    const data = await api("/api/reports");
    target.innerHTML = `<div class="report-grid">
      <section class="panel"><div class="panel-head"><div><h2>Vaccinations due</h2><p>Overdue and due within the next 30 days</p></div></div><div class="table-wrap">${simpleTable(data.vaccinations, ["pet_name", "vaccine_type", "next_due_date", "due_state"], ["Pet", "Vaccine", "Next due", "Follow-up"])}</div></section>
      <section class="panel"><div class="panel-head"><div><h2>Appointments by clinic</h2><p>Count grouped by clinic and visit status</p></div></div><div class="table-wrap">${simpleTable(data.appointmentsByClinic, ["clinic_name", "status", "appointment_count"], ["Clinic", "Status", "Appointments"])}</div></section>
      <section class="panel"><div class="panel-head"><div><h2>Completed adoptions</h2><p>Pets with an adopted listing status</p></div></div><div class="report-highlight"><div class="report-note">Completed adoptions</div><strong>${escapeHtml(data.completedAdoptions)}</strong></div></section>
    </div>`;
  } catch (error) { target.innerHTML = errorPanel(error.message); }
}

function simpleTable(rows, keys, labels) {
  if (!rows.length) return `<div class="empty-state"><strong>No records in this report</strong>There is nothing to show for the selected date range.</div>`;
  return `<table><thead><tr>${labels.map((label) => `<th scope="col">${escapeHtml(label)}</th>`).join("")}</tr></thead><tbody>${rows.map((row) => `<tr>${keys.map((key) => `<td>${formatValue(key, row[key])}</td>`).join("")}</tr>`).join("")}</tbody></table>`;
}

document.addEventListener("keydown", (event) => {
  if (event.key === "Escape") document.querySelector("#modal-backdrop")?.remove();
});

loadSession();
