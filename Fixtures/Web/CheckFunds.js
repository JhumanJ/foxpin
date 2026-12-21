(inspect => {
  const tests=[];
  function pass(value,title) {
    if (!value) throw Error(title);
    tests.push(title);
  }
  function point(el) {
    const b=el.getBoundingClientRect();
    const req={origin:location.origin,path:location.pathname,nonce:"77777777-7777-4777-8777-777777777777",
      u:(b.left+b.width/2)/innerWidth,v:(b.top+b.height/2)/innerHeight};
    const text=inspect(req);
    if (new TextEncoder().encode(text).length>32768) throw Error("Taille de la réponse");
    const result=JSON.parse(text);
    if (!result.web?.dom) throw Error("Cible absente "+JSON.stringify(result));
    return result;
  }
  try {
    const $=sel=>document.querySelector(sel);
    // Standalone fixture with ambiguous selectors, like a page observed from
    // an isolated world. No component internals and no real financial data.
    document.head.innerHTML=`
      <style>
        body { margin: 20px; font: 16px system-ui }
        section { margin-bottom:12px }
        h2 { font-size:17px }
        table { border-collapse:collapse; text-align:left }
        th,td { width:125px; padding: 6px; border: 1px solid silver }
        p,span { margin:0; display:block; font:12px monospace }
        .text-neutral-900 { color:rgb(23,23,23) }
        .text-neutral-500 { color:rgb(115,115,115) }
        button { padding:8px }
      </style>
      <style data-vite-dev-id="/Users/demo/app/components/PageShell.vue?vue&amp;type=style&amp;scoped=ccddaa21"></style>
      <style data-vite-dev-id="/Users/demo/app/components/DataTable.vue?vue&amp;type=style&amp;scoped=ccddee45"></style>`;
    const section=title=>`
      <section data-v-ccddaa21><h2>${title}</h2>
      <table data-v-ccddee45>
        <caption>Supports</caption>
        <thead><tr><th><p>Support</p></th><th>A</th><th>B</th><th>C</th><th>Identifiant</th><th>BIC</th></tr></thead>
        <tbody><tr><th scope="row">Support démo</th><td>VALEUR-VOISINE</td><td></td><td></td>
          <td><p class="font-mono text-neutral-900">VALEUR-IDENTIFIANT</p></td>
          <td><span class="font-mono text-neutral-500">VALEUR-BIC</span></td></tr></tbody>
      </table>
      <button>Modifier</button>
      </section>`;
    document.body.innerHTML=section("Placements")+section("Archives");
    const before=document.body.innerHTML;
    const support=$("thead p"), identifiant=$("td p"), bic=$("td span");
    const markers=[support,identifiant,bic,identifiant].map(point);
    const [first,a,b,c]=markers.map(m=>m.web.dom);
    pass(markers.every(m=>m.web.path==="/funds/supports" && !m.web.dom.unique &&
      !m.web.components && !m.web.usage && m.web.vueStyles?.length===2 &&
      m.web.vueStyles.every(s=>s.relation==="ancestor")),"Styles Vue parents sans appel supposé");
    pass(first.label==="Support" && a.tableCell?.row===1 && a.tableCell.column===5 &&
      a.tableCell.header==="Identifiant" && a.tableCell.rowLabel==="Support démo" &&
      b.tableCell.column===6 && b.tableCell.header==="BIC","Titres de colonne et de ligne");
    pass(a.nodePath.join(".")===c.nodePath.join(".") && a.nodePath.join(".")!==b.nodePath.join(".") &&
      a.tableCell.rowPath.join(".")===b.tableCell.rowPath.join(".") &&
      a.nodePath.slice(0,-2).join(".")===a.tableCell.rowPath.join("."),"Chemin complet de l’élément et de la ligne");
    pass(markers[1].web.css.fontSize==="12px" && markers[2].web.css.fontSize==="12px" &&
      markers[1].web.css.color!==markers[2].web.css.color &&
      a.textClasses.includes("text-neutral-900"),"Même typographie, couleurs distinctes");
    pass(a.context.some(h=>h.kind==="table" && h.text==="Supports") &&
      a.context.some(h=>h.kind==="section" && h.text==="Placements") &&
      !JSON.stringify(markers).includes("VALEUR"),"Contexte du tableau sans valeurs financières");
    pass(before===document.body.innerHTML,"Aucune mutation pendant l’inspection");
    identifiant.parentElement.setAttribute("data-testid","customer-jane-doe");
    pass(!JSON.stringify(point(identifiant)).includes("customer-jane-doe"),"Aucun identifiant de parent en colonne sensible");
    identifiant.parentElement.removeAttribute("data-testid");
    const other=point($("section+section td p")).web.dom;
    pass(a.tableCell.rowPath.join(".")!==other.tableCell.rowPath.join(".") &&
      other.context.some(h=>h.kind==="section" && h.text==="Archives"),"Tableaux répétés, lignes distinctes");
    const actions=Array.from(document.querySelectorAll("button")).map(el=>point(el).web.dom);
    pass(actions[0].label===actions[1].label && actions[0].context[0].text!==actions[1].context[0].text,
      "Même contrôle dans deux sections");
    const row=$("tbody tr"),heading=$("tbody th");
    heading.setAttribute("data-foxpin-private","");
    pass(!point(identifiant).web.dom.tableCell.rowLabel,"En-tête de ligne privé ignoré");
    heading.removeAttribute("data-foxpin-private");
    heading.textContent="FR76 1234 5678 9012 3456";
    pass(!point(identifiant).web.dom.tableCell.rowLabel,"IBAN exclu du contexte de ligne");
    heading.textContent="ABCDDEF0XXX";
    pass(!point(identifiant).web.dom.tableCell.rowLabel,"Code BIC exclu du contexte de ligne");
    heading.textContent="VALEUR-LIÉE";
    heading.removeAttribute("scope");
    heading.id="indirect";
    identifiant.setAttribute("aria-labelledby","indirect");
    pass(!JSON.stringify(point(identifiant)).includes("VALEUR-LIÉE"),"Aucun nom indirect d’une cellule sensible");
    heading.replaceWith(document.createElement("td"));
    pass(!point(identifiant).web.dom.tableCell.rowLabel,"Aucun libellé de ligne déduit d’une cellule ordinaire");
    row.setAttribute("aria-label","Groupe actions");
    pass(point(identifiant).web.dom.tableCell.rowLabel==="Groupe actions","Nom explicite de la ligne");
    document.body.innerHTML=`<div role="dialog" aria-labelledby="box"><h2 id="box">Réglages</h2>
      <article><header><h3>Alertes</h3></header>
      <form aria-label="Notifications"><label for="save">Règle par défaut</label>
      <input type="password" value="NE-PAS-COLLECTER">
      <button type="button" id="save" data-testid="save-rule" aria-label="Valider"
        aria-describedby="hint" aria-haspopup="dialog">Valider</button>
      <div id="hint" role="tooltip" hidden>NE-PAS-COLLECTER</div></form></article></div>`;
    const save=$("#save"), dialog=point(save).web.dom;
    pass(dialog.identifiers.id==="save" && dialog.identifiers["data-testid"]==="save-rule" &&
      dialog.identifiers["aria-label"]==="Valider" && dialog.identifiers["aria-describedby"]==="hint" &&
      dialog.identifiers["aria-haspopup"]==="dialog","Identifiants et attributs ARIA utiles");
    pass(dialog.context.map(c=>c.kind).join(",")==="label,form,card,dialog" &&
      dialog.context.map(c=>c.text).join(",")==="Règle par défaut,Notifications,Alertes,Réglages",
      "Libellé, formulaire, carte et dialogue");
    pass(dialog.evidence.tooltip==="role=tooltip" && !JSON.stringify(dialog).includes("NE-PAS-COLLECTER"),
      "Relation explicite sans texte de l’infobulle ni contenu de formulaire");
    let getterCalls=0;
    Object.defineProperty(save,"labels",{get(){getterCalls++;throw Error("Getter called")}});
    pass(point(save).web?.dom?.context?.[0]?.kind==="label" && getterCalls===0,"Aucun getter du composant pour les libellés");
    $("#hint").removeAttribute("role");
    pass(point(save).web.dom.evidence.tooltip==="aria-describedby","Description sans preuve d’infobulle");
    $("#hint").setAttribute("data-foxpin-private","");
    pass(!point(save).web.dom.evidence.tooltip && !point(save).web.dom.identifiers["aria-describedby"],
      "Description protégée ignorée");
    $("#box").hidden=true;
    $("form").setAttribute("aria-label","jules@example.invalid");
    $("header h3").innerHTML='<span data-foxpin-private>Privé</span>';
    pass(point(save).web.dom.context.length===1,"Noms privés, masqués ou sensibles ignorés");
    save.setAttribute("title","NE-PAS-COLLECTER");
    pass(point(save).web.dom.evidence.tooltip==="title" && !JSON.stringify(point(save)).includes("NE-PAS-COLLECTER"),
      "Attribut title indiqué sans sa valeur");
    document.body.innerHTML=`<div><button>Aperçu</button><button>Publier</button></div>
      <div style="width:65px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis"><span style="display:inline">Ceci est un texte tronqué</span></div>
      <p style="width:350px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">Court</p>
      <p style="display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden;width:70px">Une phrase suffisamment longue pour déborder après deux lignes</p>`;
    pass(point($("button")).web.dom.context[0].text==="Publier","Voisin interactif immédiat");
    const span=$("span"), paragraph=$("p");
    // Make the clipped element's hit point lie inside the visible portion.
    span.textContent="Tronqué ici";
    const measured=point(span).web.dom.evidence;
    pass(measured.depth===1 && measured.scrollWidth>measured.clientWidth && measured.overflowX==="hidden" &&
      measured.textOverflow==="ellipsis" && !measured.tooltip,"Débordement mesuré sur le parent immédiat");
    const short=point(paragraph).web.dom.evidence;
    pass(short.depth===0 && short.scrollWidth===short.clientWidth && short.textOverflow==="ellipsis",
      "Ellipsis configuré sans débordement");
    const clamp=point(paragraph.nextElementSibling).web.dom.evidence;
    pass(clamp.lineClamp==="2" && clamp.scrollHeight>clamp.clientHeight,"Clamp et débordement vertical mesuré");
    document.body.innerHTML="<div>".repeat(50)+"<button>Action</button>"+"</div>".repeat(50);
    pass(!point($("button")).web.dom.nodePath,"Aucun chemin incomplet en profondeur excessive");
    const longID="funds-workspace-create-support-button";
    document.body.innerHTML='<main data-testid="funds-workspace-page"><header><button>Créer un support</button></header></main><button>Annuler</button>';
    const action=$("button");
    action.setAttribute("data-testid",longID);
    const html=document.body.innerHTML;
    const identified=point(action).web;
    pass(identified.dom.unique && identified.dom.selector==='[data-testid="'+longID+'"]' &&
      identified.dom.identifiers?.["data-testid"]===longID && document.body.innerHTML===html &&
      !identified.components && !identified.usage,"Identifiant descriptif long et unique en contexte isolé");
    const another=action.cloneNode(true);
    action.after(another);
    pass(!point(action).web.dom.unique,"Identifiant long répété sans unicité supposée");
    another.remove();
    for (const unsafe of ["company-workspace-create-secret-button","company-workspace-create-apikey-button",
      "company-workspace-create-123456-button","company-workspace-create-key-button",
      "company-workspace-create-opaqueXYZ-button","company-workspace-create-abcdefabcdef-button",
      "company-workspace-create-opaquezzzzzzzzzzzzzzzzzzzz-button","company-workspace-new-credential-button",
      "company-workspace-ordinary-support-button","company-workspace-create-support-token"]) {
      action.setAttribute("data-testid",unsafe);
      pass(!JSON.stringify(point(action)).includes(unsafe),"Identifiant opaque ou sensible écarté");
    }
    action.removeAttribute("data-testid");
    action.id=longID;
    action.setAttribute("aria-label",longID);
    pass(!JSON.stringify(point(action)).includes(longID),"Aucune exception sur id ou aria-label");
    document.body.innerHTML='<main data-testid="calendar-page"><div data-testid="agenda-calendar-panel"><section data-testid="agenda-calendar-surface"><button data-testid="calendar-week-view-button">Semaine</button></section></div></main>';
    const week=$("button");
    const calendar=point(week).web;
    pass(calendar.dom.unique && calendar.dom.ancestorTestIDs?.join("/")===
      "calendar-page/agenda-calendar-panel/agenda-calendar-surface" &&
      !calendar.framework && !calendar.usage && !calendar.components,"Chemin DOM du calendrier sans inventer de composant");
    week.setAttribute("data-v-inspector","/Users/demo/Checkout/client/domains/workflows/components/AgendaCalendarToolbar.vue:47:10");
    const annotated=point(week).web;
    pass(annotated.template?.file==="domains/workflows/components/AgendaCalendarToolbar.vue" &&
      annotated.template.line===47 && !annotated.usage,"Chemin métier du template sans préfixe local");
    for (const segment of ["sales-v2","finance_2"]) {
      const file="src/domains/"+segment+"/components/Panel.vue";
      week.setAttribute("data-v-inspector",file+":12:4");
      pass(point(week).web.template?.file===file,"Domaine versionné conservé");
    }
    for (const segment of ["ghp_sample1234","token_Abc123","FR76ABCD1234567","api-key-xyz","cookieJar","API_KEY_x",
      "ABCDDEF0XXX","aef123acdf","ZxY7XwV8WuT9TsR1","YZabcdefGHIjklmnOPQrstuv"]) {
      week.setAttribute("data-v-inspector","src/modules/"+segment+"/components/Panel.vue:12:4");
      pass(point(week).web.template?.file==="components/Panel.vue","Domaine sensible ou opaque écarté");
    }
    week.removeAttribute("data-v-inspector");
    week.parentElement.setAttribute("aria-hidden","true");
    pass(!point(week).web.dom.ancestorTestIDs,"Aucun identifiant de parent masqué");
    week.parentElement.removeAttribute("aria-hidden");
    for (const id of ["api-key-AbCdXyZ","API_KEY-AbCdXyZ","auth.key-xyz"]) {
      week.parentElement.setAttribute("data-testid",id);
      pass(!JSON.stringify(point(week)).includes(id),"Identifiant sensible du parent écarté");
    }
    const parents=Array.from({length:6},(_,i)=>'section-'+i);
    document.body.innerHTML=parents.map(id=>'<div data-testid="'+id+'">').join("")+
      '<button data-testid="calendar-week-view-button">Semaine</button>'+"</div>".repeat(6);
    pass(point($("button")).web.dom.ancestorTestIDs?.join("/")===parents.slice(-4).join("/"),
      "Quatre ancêtres proches au plus, du parent extérieur vers la cible");
    return JSON.stringify({tests,markers});
  } catch(e) { return JSON.stringify({error:e.message,stack:e.stack,tests}); }
})
