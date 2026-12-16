const $ = (id) => document.getElementById(id);
const msg = $("msg");
const SECTIONS = ["auth", "editor", "list", "detail"];
let token = sessionStorage.getItem("token");
let me = null;
let page = 1;
let feed = false;
let current = null;

async function api(method, path, data) {
  const headers = {};
  if (data) headers["Content-Type"] = "application/json";
  if (token) headers["Authorization"] = "Bearer " + token;
  const res = await fetch("/api" + path, { method, headers, body: data ? JSON.stringify(data) : undefined });
  if (!res.ok) {
    const raw = (await res.text()).trim();
    let err = raw;
    try { err = JSON.parse(raw); } catch (_) { /* plain text answer */ }
    if (res.status === 401 && token) signOut();
    throw new Error(typeof err === "string" && err ? err : err && err.errors ? Object.keys(err.errors).join(", ") + " not accepted" : "error " + res.status);
  }
  if (res.status === 204) return null;
  return (res.headers.get("Content-Type") || "").includes("json") ? res.json() : (await res.text()).trim();
}

function show(name) {
  msg.textContent = "";
  for (const s of SECTIONS) $(s).hidden = s !== name;
}

function nav() {
  $("feedbtn").hidden = !token;
  $("newbtn").hidden = !token;
  $("authbtn").textContent = token ? "Sign out" : "Sign in";
}

function signOut() {
  token = null;
  me = null;
  sessionStorage.removeItem("token");
  nav();
  loadList();
}

function el(tag, text, cls) {
  const e = document.createElement(tag);
  if (text !== undefined) e.textContent = text;
  if (cls) e.className = cls;
  return e;
}

async function loadList() {
  show("list");
  try {
    const tag = $("tagfilter").value.trim();
    const path = feed ? "/articles/feed" : "/articles?page=" + page + (tag ? "&tag=" + encodeURIComponent(tag) : "");
    const { articles } = await api("GET", path);
    $("pageno").textContent = page;
    const box = $("articles");
    box.innerHTML = "";
    if (!articles.length) box.append(el("p", feed ? "Follow someone to fill your feed." : "No articles here."));
    for (const a of articles) {
      const card = el("div", undefined, "card");
      const h = el("a", a.title);
      h.href = "#" + a.slug;
      card.append(h, el("p", a.description), el("small", "♥ " + a.favorites + (a.tag ? "  #" + a.tag : "")));
      box.append(card);
    }
  } catch (e) { msg.textContent = e.message; }
}

async function openArticle(slug) {
  show("detail");
  try {
    const { article } = await api("GET", "/articles/" + slug);
    current = article;
    $("dtitle").textContent = article.title;
    $("ddesc").textContent = article.description;
    $("dtext").textContent = article.text;
    $("favcount").textContent = article.favorites + " favourites";
    $("fav").hidden = !token;
    $("delete").hidden = !(me && String(article.author) === String(me.id));
    $("commentform").hidden = !token;
    const { comments } = await api("GET", "/articles/" + slug + "/comments");
    const list = $("comments");
    list.innerHTML = "";
    for (const c of comments) list.append(el("li", c.text));
  } catch (e) { msg.textContent = e.message; }
}

async function credentials() {
  return { email: $("email").value, password: $("password").value };
}

async function afterLogin() {
  sessionStorage.setItem("token", token);
  me = (await api("GET", "/user")).user;
  nav();
  feed = false;
  loadList();
}

$("authform").onsubmit = async (e) => {
  e.preventDefault();
  try {
    token = await api("POST", "/users/login", await credentials());
    await afterLogin();
  } catch (err) { token = null; msg.textContent = err.message === "is invalid" ? "email or password is wrong" : err.message; }
};

$("signup").onclick = async () => {
  try {
    const c = await credentials();
    if (!$("username").value) throw new Error("pick a username to sign up");
    await api("POST", "/users", { username: $("username").value, email: c.email });
    await api("POST", "/credentials", c);
    token = await api("POST", "/users/login", c);
    await afterLogin();
  } catch (err) { token = null; msg.textContent = err.message === "error 409" ? "that username or email is taken" : err.message; }
};

$("articleform").onsubmit = async (e) => {
  e.preventDefault();
  try {
    const body = { title: $("title").value, description: $("description").value, text: $("text").value };
    if ($("tag").value) body.tag = $("tag").value;
    const { article } = await api("POST", "/articles", body);
    e.target.reset();
    location.hash = article.slug;
  } catch (err) { msg.textContent = err.message; }
};

$("commentform").onsubmit = async (e) => {
  e.preventDefault();
  try {
    await api("POST", "/articles/" + current.slug + "/comments", { text: $("comment").value });
    e.target.reset();
    openArticle(current.slug);
  } catch (err) { msg.textContent = err.message; }
};

$("fav").onclick = async () => { try { await api("POST", "/articles/" + current.slug + "/favorite"); openArticle(current.slug); } catch (e) { msg.textContent = e.message; } };
$("delete").onclick = async () => { try { await api("DELETE", "/articles/" + current.slug); location.hash = ""; loadList(); } catch (e) { msg.textContent = e.message; } };
$("home").onclick = () => { feed = false; page = 1; location.hash = ""; loadList(); };
$("feedbtn").onclick = () => { feed = true; location.hash = ""; loadList(); };
$("newbtn").onclick = () => show("editor");
$("authbtn").onclick = () => (token ? signOut() : show("auth"));
$("prev").onclick = () => { if (page > 1) { page--; loadList(); } };
$("next").onclick = () => { page++; loadList(); };
$("tagfilter").onchange = () => { page = 1; feed = false; loadList(); };
window.onhashchange = () => (location.hash.length > 1 ? openArticle(location.hash.slice(1)) : loadList());

(async () => {
  if (token) { try { me = (await api("GET", "/user")).user; } catch (_) { token = null; } }
  nav();
  if (location.hash.length > 1) openArticle(location.hash.slice(1)); else loadList();
})();
