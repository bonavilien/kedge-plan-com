/* Plan de com KEDGE · 2.12 — les messages Teams.
   L'administrateur relie un flux de l'appli Workflows de Teams (Réglages > Suivi) ; la base envoie à 9 h, du lundi au vendredi,
   au plus un message par personne et par jour : le récapitulatif du lundi, puis les nouvelles demandes et la veille d'une échéance.
   Chacun peut couper ses messages dans Mon profil. Sans le script SQL 0041, rien ne s'affiche. */
(() => {
  const KP = window.KP, { h, ic, store } = KP;
  const T = { etat: null, charge: false, edite: false, occupe: false };

  const charge = async () => {
    if (!store.teamsEtat) return;
    T.charge = true;
    const e = await store.teamsEtat().catch(() => null);
    const avant = JSON.stringify(T.etat); T.etat = e;
    if (JSON.stringify(e) !== avant && KP.route.screen === "reglages") KP.render();
  };
  KP.teams = () => T.etat;

  /* Mon profil : la case n'apparaît que si les messages sont en service pour cette personne */
  KP.teamsCase = (chk) => {
    const e = T.etat, u = KP.me();
    if (!e || !e.actif || u.role === "lecteur" || !(e.equipe || u.admin)) return "";
    return chk("teams", "Par un message Teams : le récapitulatif du lundi, mes nouvelles demandes et la veille d'une échéance");
  };

  /* Réglages > Suivi : la partie de l'administrateur */
  KP.teamsVue = () => {
    if (!store.teamsEtat) return "";
    const e = T.etat;
    if (!e || !("adresse" in e)) return ""; /* pas encore chargé, pas de script 0041, ou pas administrateur */
    const champ = !e.adresse || T.edite;
    return `<section class="set tm"><h2>Messages Teams<button type="button" class="btn quiet small" data-act="guide" data-k="teams">${ic("info")}Guide</button></h2>
      <p class="muted tm-rythme">Le lundi à 9 h, chacun reçoit le récapitulatif de sa semaine. Du mardi au vendredi à 9 h, un message part seulement s'il y a une nouvelle demande ou une demande à rendre le lendemain. Une personne reçoit au plus un message par jour.</p>
      ${champ ? `<div class="tm-ligne"><input class="input" id="tm-adresse" type="url" inputmode="url" autocomplete="off" spellcheck="false" placeholder="Adresse du flux, commençant par https://" aria-label="Adresse du flux Teams">
          <button type="button" class="btn primary" data-act="tm-enregistrer"${T.occupe ? " disabled" : ""}>Enregistrer</button>${e.adresse ? `<button type="button" class="btn quiet" data-act="tm-annuler">Annuler</button>` : ""}</div>
          ${e.adresse ? "" : `<p class="muted">Crée d'abord le flux dans Power Automate en suivant le guide, puis colle ici l'adresse qu'il te donne.</p>`}`
        : `<div class="tm-ligne"><span class="tm-ok">${ic("check")}Le flux Teams est relié.</span>
          <button type="button" class="btn quiet small" data-act="tm-essai"${T.occupe ? " disabled" : ""}>M'envoyer un essai</button>
          <button type="button" class="btn quiet small" data-act="tm-changer">Changer l'adresse</button>
          <button type="button" class="link soft" data-act="tm-retirer">Retirer</button></div>
        <div class="checks"><button type="button" class="check" data-act="tm-equipe" aria-pressed="${!!e.equipe}"><span class="box">${ic("check")}</span>Envoyer les messages à toute l'équipe</button></div>
        <p class="muted">${e.equipe ? "Toute l'équipe reçoit les messages, sauf les personnes qui les ont coupés dans leur profil." : "Pour l'instant, toi seul reçois les messages. Coche la case quand le test te convient."}${e.envois ? ` ${e.envois} message${e.envois > 1 ? "s" : ""} envoyé${e.envois > 1 ? "s" : ""} ces 7 derniers jours.` : ""}</p>`}
    </section>`;
  };

  const regler = async (o, ok) => {
    T.occupe = true; KP.render();
    try { T.etat = await store.teamsRegler(o); T.edite = false; if (ok) KP.toast(ok); }
    catch (e) { KP.toast("Non enregistré : " + ((e && e.message) || e)); }
    T.occupe = false; KP.render();
  };
  Object.assign(KP.acts, {
    "tm-enregistrer": () => {
      const v = ((document.getElementById("tm-adresse") || {}).value || "").trim();
      if (!/^https:\/\/\S+$/.test(v)) { KP.toast("L'adresse du flux doit commencer par https://"); return; }
      regler({ adresse: v }, "Adresse du flux enregistrée");
    },
    "tm-changer": () => { T.edite = true; KP.render(); setTimeout(() => { const i = document.getElementById("tm-adresse"); if (i) i.focus(); }, 0); },
    "tm-annuler": () => { T.edite = false; KP.render(); },
    "tm-retirer": () => regler({ adresse: "", equipe: false }, "Messages Teams arrêtés"),
    "tm-equipe": () => regler({ equipe: !(T.etat && T.etat.equipe) }, T.etat && T.etat.equipe ? "Toi seul reçois désormais les messages" : "Toute l'équipe recevra les messages à partir de demain 9 h"),
    "tm-essai": async () => {
      T.occupe = true; KP.render();
      try { await store.teamsEssai(); KP.toast("Essai envoyé : il arrive dans Teams d'ici une minute"); }
      catch (e) { KP.toast("Essai non envoyé : " + ((e && e.message) || e)); }
      T.occupe = false; KP.render();
    },
  });

  /* le guide pour créer le flux */
  if (KP.guides && KP.guideAide) {
    const { ui, etape } = KP.guideAide;
    KP.guides.teams = () => `
      <div class="gd-h">
        <h2>Relier l'appli à Teams</h2>
        <p class="muted">Le flux se crée une seule fois, avec ton compte KEDGE, dans Power Automate. Il reçoit les messages de l'appli et les envoie à chacun dans Teams, sous le nom « Workflows ». Aucun droit d'administrateur n'est nécessaire.</p>
      </div>
      ${etape(1, "Créer le flux", `<ol class="gd-l">
          <li>Ouvre <a href="https://make.powerautomate.com" target="_blank" rel="noopener">make.powerautomate.com</a> et connecte-toi avec ton compte KEDGE.</li>
          <li>Clique sur ${ui("Créer")}, puis sur ${ui("Flux de cloud instantané")}. Donne-lui un nom, par exemple « ${h(KP.marque.app)} », puis clique sur ${ui("Ignorer")} pour arriver à l'éditeur.</li>
          <li>Comme déclencheur, cherche « webhook Teams » et choisis ${ui("Lorsqu'une demande de webhook Teams est reçue")}. Dans ${ui("Qui peut déclencher le flux")}, choisis ${ui("Tout le monde")}.</li>
        </ol>`)}
      ${etape(2, "Envoyer le message à la bonne personne", `<ol class="gd-l">
          <li>Ajoute une action, cherche « Teams » et choisis ${ui("Publier un message dans une conversation ou un canal")}.</li>
          <li>${ui("Publier en tant que")} : <b>Flow bot</b>. ${ui("Publier dans")} : <b>Conversation avec le Flow bot</b>.</li>
          <li>Dans ${ui("Destinataire")}, ouvre l'éditeur d'expression (le bouton <b>fx</b>) et colle : <code>triggerBody()?['destinataire']</code></li>
          <li>Dans ${ui("Message")}, même chose avec : <code>triggerBody()?['message']</code></li>
        </ol>`)}
      ${etape(3, "Copier l'adresse du flux", `<p>Clique sur ${ui("Enregistrer")}. Ouvre de nouveau le déclencheur : une adresse commençant par https:// est apparue (${ui("URL HTTP POST")}). Copie-la et colle-la dans ${ui("Réglages")}, onglet ${ui("Suivi")}, partie ${ui("Messages Teams")}.</p>`)}
      ${etape(4, "Tester", `<p>Clique sur ${ui("M'envoyer un essai")}. Le message arrive dans Teams, dans une conversation avec « Workflows », en moins d'une minute. Pendant la semaine de test, toi seul reçois les messages ; coche ${ui("Envoyer les messages à toute l'équipe")} quand tout te convient.</p>`)}
      <details class="gd-q"><summary>Qui peut voir l'adresse du flux ?</summary><p>Toi seul. Elle n'est plus affichée une fois enregistrée. Si elle est partagée par erreur, supprime le flux dans Power Automate et recrée-le.</p></details>
      <details class="gd-q"><summary>Que se passe-t-il si je quitte KEDGE ?</summary><p>Le flux est lié à ton compte : il s'arrête avec lui. Une autre personne peut recréer le flux en suivant ce guide et coller sa nouvelle adresse.</p></details>
      <details class="gd-q"><summary>Le message n'arrive pas</summary><p>Dans Power Automate, ouvre le flux puis ${ui("Historique des exécutions")} : chaque envoi y apparaît, avec l'étape en erreur s'il y en a une.</p></details>`;
  }

  const apres = KP.apresRendu;
  KP.apresRendu = (main, entre) => {
    if (apres) apres(main, entre);
    if (KP.route.screen === "reglages" && (entre || !T.charge)) charge();
  };
  /* chargé une fois au démarrage, pour la case de Mon profil */
  setTimeout(() => { if (!T.charge) charge(); }, 1500);
})();
