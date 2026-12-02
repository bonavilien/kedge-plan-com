// Messages Teams dans l'appli (2.12) : Réglages > Suivi pour l'administrateur, case de Mon profil, guide (base simulée).
// Usage : (cd site && python3 -m http.server 8812) puis node test/maj/teams-ui.mjs [dossier des captures]
import { createRequire } from "node:module";
const { chromium } = createRequire(import.meta.url)("playwright");
import fs from "node:fs";
const base = process.env.SITE || "http://localhost:8812/index.html";
const shots = process.argv[2] || "";
if (shots) fs.mkdirSync(shots, { recursive: true });
const fake = fs.readFileSync(new URL("../v2/fake-supabase.js", import.meta.url), "utf8");
const b = await chromium.launch(); let bad = 0;
const ok = (c, label) => { console.log((c ? "ok   " : "FAIL ") + label); if (!c) bad++; };

/* o.sql : le script 0041 est collé ; o.etat : l'état des messages au départ */
async function open(email, o = {}, theme = "light", vp = { width: 1440, height: 900 }) {
  const ctx = await b.newContext({ viewport: vp, serviceWorkers: "block", deviceScaleFactor: shots ? 2 : 1, colorScheme: theme });
  const p = await ctx.newPage(); p.errs = [];
  p.on("pageerror", (e) => p.errs.push(e.message));
  await ctx.addInitScript(([sql, etat]) => {
    const E = { adresse: false, equipe: false, envois: 0, ...etat };
    window.__teams = { E, calls: [] };
    const vue = () => { const admin = window.__fake && window.__fake.db.profiles[0].admin && window.__fake.calls && true; return { actif: E.adresse, equipe: E.equipe, ...(window.__moiAdmin ? { adresse: E.adresse, envois: E.envois } : {}) }; };
    if (sql) window.__fakeRpc = {
      teams_etat: () => vue(),
      teams_regler: (a) => { window.__teams.calls.push(["regler", a]); if (a.p_adresse !== null) E.adresse = !!a.p_adresse; if (a.p_equipe !== null) E.equipe = a.p_equipe; return vue(); },
      teams_essai: () => { window.__teams.calls.push(["essai"]); return true; },
    };
    const t = setInterval(() => { if (window.__fake) { window.__fake.db.profiles.forEach((p, i) => { p.admin = i === 0; if (sql) p.teams = true; }); clearInterval(t); } }, 1);
  }, [o.sql !== false, o.etat || {}]);
  await p.route("**/vendor/supabase-*.js", (r) => r.fulfill({ contentType: "text/javascript", body: fake }));
  await p.route("**/config.js", (r) => r.fulfill({ contentType: "text/javascript", body: `window.KPLAN_CONFIG = ${JSON.stringify({ brancher: true, supabaseUrl: "https://faux.supabase.co", supabaseKey: "faux", marque: { app: "Road to 7th" } })};` }));
  await p.goto(base);
  await p.waitForSelector("#login form");
  await p.fill("#login [name=email]", email); await p.fill("#login [name=password]", "test"); await p.click("#login [type=submit]");
  await p.waitForSelector("#login", { state: "detached" });
  await p.evaluate((a) => { window.__moiAdmin = a; }, email === "pilote@example.com");
  await p.waitForTimeout(150);
  return p;
}
const shot = async (p, name, sel = "#main") => { if (shots) await p.locator(sel).screenshot({ path: `${shots}/${name}.png` }); };
const suivi = async (p) => { await p.evaluate(() => KP.go({ screen: "reglages", set: "suivi" })); await p.waitForTimeout(400); };
const profil = async (p) => { await p.evaluate(() => KP.go({ screen: "reglages", set: "profil" })); await p.waitForTimeout(400); };

// ---------- sans le script SQL : rien ne s'affiche ----------
let p = await open("pilote@example.com", { sql: false });
await suivi(p);
ok(await p.locator(".tm").count() === 0, "sans le script 0041 : pas de partie Messages Teams");
await profil(p);
ok(await p.locator('[data-act="set-notif"][data-k="teams"]').count() === 0, "sans le script 0041 : pas de case dans Mon profil");
ok(p.errs.length === 0, "sans le script : aucune erreur (" + p.errs.join(" | ") + ")");
await p.context().close();

// ---------- administrateur : relier, essayer, ouvrir à l'équipe ----------
p = await open("pilote@example.com");
await suivi(p);
ok(await p.locator(".tm h2").count() === 1, "Réglages > Suivi : partie Messages Teams");
ok(await p.locator("#tm-adresse").count() === 1, "pas encore relié : champ pour l'adresse du flux");
await shot(p, "1-suivi-a-relier", ".tm");
await p.fill("#tm-adresse", "http://pas-bon");
await p.click('[data-act="tm-enregistrer"]');
ok(await p.evaluate(() => window.__teams.calls.length) === 0, "une adresse sans https n'est pas envoyée");
await p.fill("#tm-adresse", "https://prod-12.westeurope.logic.azure.com/workflows/abc");
await p.click('[data-act="tm-enregistrer"]');
await p.waitForSelector(".tm-ok");
const c1 = await p.evaluate(() => window.__teams.calls[0]);
ok(c1 && c1[1].p_adresse.startsWith("https://prod-12") && c1[1].p_app === "Road to 7th" && /index\.html$|\/$/.test(c1[1].p_site), "l'adresse part avec le nom et l'adresse de l'appli");
ok(await p.locator('[data-act="tm-equipe"][aria-pressed="false"]').count() === 1, "relié : l'équipe n'est pas encore ouverte");
await shot(p, "2-suivi-relie", ".tm");
await p.click('[data-act="tm-essai"]');
await p.waitForTimeout(200);
ok(await p.evaluate(() => window.__teams.calls.some((c) => c[0] === "essai")), "M'envoyer un essai");
await p.click('[data-act="tm-equipe"]');
await p.waitForSelector('[data-act="tm-equipe"][aria-pressed="true"]');
ok(true, "la case ouvre à toute l'équipe");
await p.click('[data-act="tm-changer"]');
ok(await p.locator("#tm-adresse").count() === 1 && await p.locator('[data-act="tm-annuler"]').count() === 1, "changer l'adresse : le champ revient, avec Annuler");
await p.click('[data-act="tm-annuler"]');
await p.click('[data-act="guide"][data-k="teams"]');
await p.waitForSelector("dialog.gd .gd-s");
ok(await p.locator("dialog.gd .gd-s").count() === 4 && (await p.locator("dialog.gd").innerText()).includes("triggerBody()?['destinataire']"), "le guide : 4 étapes avec les expressions à coller");
await shot(p, "3-guide", "dialog.gd");
await p.click("dialog.gd .foot [data-close]");
await profil(p);
ok(await p.locator('[data-act="set-notif"][data-k="teams"][aria-pressed="true"]').count() === 1, "Mon profil : la case Teams, cochée");
await p.click('[data-act="set-notif"][data-k="teams"]');
await p.waitForTimeout(1500);
const maj = await p.evaluate(() => window.__fake.db.profiles[0].teams);
ok(maj === false, "décocher coupe les messages dans la base");
ok(p.errs.length === 0, "administrateur : aucune erreur (" + p.errs.join(" | ") + ")");
await p.context().close();

// ---------- un service ----------
p = await open("reseaux@example.com", { etat: { adresse: true, equipe: false } });
await suivi(p);
ok(await p.locator(".tm").count() === 0, "un service ne voit pas la partie Messages Teams");
await profil(p);
ok(await p.locator('[data-act="set-notif"][data-k="teams"]').count() === 0, "pendant le test, pas de case pour l'équipe");
await p.context().close();
p = await open("reseaux@example.com", { etat: { adresse: true, equipe: true } });
await profil(p);
ok(await p.locator('[data-act="set-notif"][data-k="teams"]').count() === 1, "ouvert à l'équipe : la case apparaît dans Mon profil");
await shot(p, "4-profil-service", '[data-act="set-notif"][data-k="teams"] >> xpath=../..');
ok(p.errs.length === 0, "service : aucune erreur (" + p.errs.join(" | ") + ")");
await p.context().close();

// ---------- téléphone et sombre ----------
p = await open("pilote@example.com", { etat: { adresse: true, equipe: true, envois: 5 } }, "dark", { width: 390, height: 844 });
await suivi(p);
const large = await p.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1);
ok(large, "téléphone : pas de défilement horizontal");
await shot(p, "5-telephone-sombre", ".tm");
await p.context().close();

await b.close();
console.log(bad ? `${bad} ÉCHEC(S)` : "messages Teams (appli) : tout est bon");
process.exit(bad ? 1 : 0);
