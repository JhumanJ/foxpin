(inspect => {
  const tests=[];
  function pass(value,title) {
    if (!value) throw Error(title);
    tests.push(title);
  }
  function point(el,options={}) {
    const b=el.getBoundingClientRect(), frame=el.ownerDocument.defaultView.frameElement;
    const rect=frame?.getBoundingClientRect();
    const u=((rect ? rect.left+frame.clientLeft : 0)+b.left+b.width/2)/innerWidth;
    const v=((rect ? rect.top+frame.clientTop : 0)+b.top+b.height/2)/innerHeight;
    const result=inspect({origin:location.origin,path:location.pathname,nonce:"fixture",u,v,...options});
    if (new TextEncoder().encode(result).length>32768) throw Error("Taille de la réponse");
    return JSON.parse(result);
  }
  const dom=el=>point(el).web.dom;
  const $=sel=>document.querySelector(sel);
  try {
    document.head.innerHTML="<style>button { padding:8px } h2 { font-size:16px }</style>";
    // Four identical rendered buttons. Two sections disambiguate their actions,
    // a third contains two alternatives with the same semantic evidence.
    const action='<button data-testid="open-item"><span>Ouvrir</span></button>';
    const section=(name,id,count)=>'<section data-testid="'+id+'"><header><h2>'+name+
      '</h2><div>'+action.repeat(count)+'</div></header></section>';
    document.body.innerHTML=section("Projets","projects-list",1)+section("Espaces","spaces-list",1)+
      section("Doublons","other-list",2);
    const buttons=Array.from(document.querySelectorAll("button"));
    const records=buttons.map(dom);
    pass(records.every(d=>d.label==="Ouvrir" && d.identifiers["data-testid"]==="open-item" &&
      d.identifierMatches["data-testid"]===4 && d.ancestorTestIDMatches.join()==="1"),
      "Un identifiant répété sur un bouton et des parents uniques");
    pass(records.map(d=>d.context[0].text).join("/")==="Projets/Espaces/Doublons/Doublons" &&
      records.map(d=>d.ancestorTestIDs[0]).join("/")==="projects-list/spaces-list/other-list/other-list" &&
      records.map(d=>Number(d.unique)).join("")==="1100",
      "Deux boutons séparés et deux autres ambigus sous un même titre");
    pass(new Set(records.map(d=>d.nodePath.join("."))).size===4 &&
      buttons.every((el,i)=>JSON.stringify(dom(el))===JSON.stringify(records[i]) && !point(el).web.components),
      "Positions DOM distinctes et reproductibles sans inventer de composant");
    pass(buttons.every(el=>point(el,{path:"/other"}).reason==="targetChanged" &&
      point(el,{origin:"https://other.invalid"}).reason==="targetChanged"),"Autre page ou origine rejetée");
    buttons[2].id="plain";
    buttons[3].id="plain";
    buttons[2].setAttribute("data-qa","choice:alpha");
    const more=dom(buttons[2]);
    pass(more.unique && more.identifierMatches.id===2 && more.identifierMatches["data-qa"]===1 &&
      more.identifierMatches["data-testid"]===4,"Unicité par attribut, distincte du sélecteur choisi");

    // Same-origin story embedded in a shell that reuses the same test IDs.
    const table=(title,column,rows)=>'<table data-testid="data-grid"><caption>'+title+'</caption>'+
      '<thead><tr><th data-testid="header-name">'+column+'<button data-testid="resize-name" aria-label="Redimensionner '+
      column+'">↔</button></th><th>Actions</th></tr></thead><tbody>'+
      '<tr data-testid="grid-row"><td><button data-testid="edit">Modifier</button></td><td>OTHER-VALUE</td></tr>'.repeat(rows)+
      '</tbody></table>';
    document.body.innerHTML='<button data-testid="edit">Modifier</button><div data-testid="grid-row"></div>'+
      '<iframe id="preview" width="650" height="450"></iframe>';
    const frame=$("#preview").contentDocument;
    frame.body.innerHTML=table("Commandes","Commande",3)+table("Articles","Article",2);
    const grips=Array.from(frame.querySelectorAll("[data-testid=resize-name]")).map(dom);
    pass(grips.map(d=>d.identifiers["aria-label"]).join("/")==="Redimensionner Commande/Redimensionner Article" &&
      grips.every(d=>d.identifierMatches["data-testid"]===2 && d.ancestorTestIDMatches.join()==="2,2"),
      "Deux poignées identifiées par leur nom ARIA malgré des identifiants communs");
    const rows=Array.from(frame.querySelectorAll("tbody button")).map(dom);
    pass(rows.map(d=>d.tableCell.row).join()==="1,2,3,1,2" &&
      rows.map(d=>d.context.find(c=>c.kind==="table").text).join()==="Commandes,Commandes,Commandes,Articles,Articles" &&
      rows.every(d=>d.tableCell.column===1 && !d.tableRow && !d.nodePath && d.scope.length===1 && !d.unique &&
        d.identifierMatches["data-testid"]===5 && d.ancestorTestIDs.join()==="data-grid,grid-row" &&
        d.ancestorTestIDMatches.join()==="2,5" && !JSON.stringify(d).includes("OTHER-VALUE")),
      "Cinq lignes, deux tableaux, aucune confusion avec les identifiants hors iframe");
    const row=frame.querySelectorAll("tbody tr")[1];
    row.setAttribute("role","button");
    const direct=dom(row.cells[1]);
    pass(direct.tag==="tr" && direct.tableRow===2 && !direct.tableCell && !direct.label &&
      !JSON.stringify(direct).includes("OTHER-VALUE"),"Ligne interactive sans contenu des cellules");
    row.closest("table").createTBody();
    pass(!dom(row.cells[1]).tableRow,"Position de ligne ambiguë ignorée");

    document.body.innerHTML=action+'<div id="shadow"></div>';
    const shadow=$("#shadow").attachShadow({mode:"open"});
    shadow.innerHTML=section("Menu","items",1);
    const hidden=dom(shadow.querySelector("button"));
    pass(hidden.scope.length===1 && !hidden.nodePath && hidden.identifierMatches["data-testid"]===1 &&
      hidden.ancestorTestIDMatches.join()==="1" && hidden.unique,"Unicité locale au ShadowRoot");

    const parentID="workspace-update-product-preferences-panel";
    document.body.innerHTML='<main data-testid="'+parentID+'"><section data-testid="api-key-private">'+action+
      '<input type="password" value="PRIVATE-FIELD"></section></main>';
    const button=$("button"), first=dom(button);
    pass(first.ancestorTestIDs.join()===parentID && first.ancestorTestIDMatches.join()==="1" &&
      !JSON.stringify(first).includes("api-key-private") && point($("input")).reason==="sensitive",
      "Parent descriptif long et exclusion des identifiants sensibles");
    button.setAttribute("data-testid","session-secret");
    pass(!JSON.stringify(point(button)).includes("session-secret") && !dom(button).identifierMatches,
      "Aucun décompte ni sélecteur d’identifiant sensible");
    button.setAttribute("data-foxpin-private","");
    pass(point(button).reason==="sensitive" && !point(button).web,"Cible protégée sans contexte");
    document.body.innerHTML='<table data-testid="details"><thead><tr><th>IBAN</th></tr></thead>'+
      '<tbody><tr data-testid="grid-row"><td><span data-testid="number">OTHER-VALUE</span></td></tr></tbody></table>';
    const cell=dom($("span"));
    pass(!cell.ancestorTestIDs && !cell.ancestorTestIDMatches && !cell.identifierMatches &&
      !JSON.stringify(cell).includes("OTHER-VALUE"),"Aucun enrichissement d’une colonne sensible");
    document.body.innerHTML='<table><thead><tr><th>Identifiant</th><th>Actions</th></tr></thead>'+
      '<tbody><tr aria-labelledby="heading"><th scope="row" id="heading">OTHER-VALUE</th>'+
      '<td><button aria-labelledby="heading">Modifier</button></td></tr></tbody></table>';
    pass(!JSON.stringify(dom($("button"))).includes("OTHER-VALUE") &&
      !JSON.stringify(dom($("tbody th"))).includes("OTHER-VALUE"),
      "Aucune lecture indirecte d’une colonne sensible par un titre de ligne ou un libellé ARIA");
    document.body.innerHTML=action+'<div hidden>'+'<b data-testid="open-item"></b>'.repeat(8192)+'</div>'+action;
    const many=dom($("button"));
    pass(!many.unique && !many.identifierMatches,"Aucun décompte tronqué au-delà du budget");
    const heading="<header><h1><span>Question</span></h1></header>";
    document.body.innerHTML="<main>"+heading+"</main><span>Autre</span>";
    const title=$("main span");
    pass(dom(title).selector==="h1 > span" && dom(title).unique,"Chemin unique le plus court sous le titre");
    document.body.insertAdjacentHTML("beforeend",heading);
    pass(dom(title).selector==="main > header > h1 > span" && dom(title).unique,
      "Chemin structurel vérifié en présence de plusieurs titres");
    $("main").insertAdjacentHTML("beforeend",heading);
    pass(!dom(title).unique && dom(title).selector==="span","Deux chemins identiques restent ambigus");

    document.body.innerHTML='<section aria-label="Résumé"><div style="width:560px;height:55px;display:flex;'+
      'flex-direction:column;align-items:flex-start;font:14px/21px monospace">'+
      '<span>Solde dû</span><strong style="color:red">1 200,00 €</strong></div></section>';
    const group=$("div"), rect=group.getBoundingClientRect();
    const sample=(offset=20)=>point(group,{u:($("strong").getBoundingClientRect().right+offset)/innerWidth,
      v:(rect.top+32)/innerHeight}).web;
    const close=sample();
    pass(close.dom.tag==="div" && !close.dom.label && close.dom.context[0].kind==="nearby" &&
      close.dom.context[0].text==="Solde dû" && close.dom.context[1].kind==="section" &&
      !JSON.stringify(close).includes("200,00"),"Libellé à proximité, sans remplacer le conteneur ni copier la valeur");
    const omitted=web=>!web.dom.context?.some(c=>c.kind==="nearby");
    pass(omitted(sample(220)),"Clic éloigné, aucun rapprochement");
    const label=$("span");
    for (const attr of ["hidden","data-foxpin-private","contenteditable","aria-hidden"]) {
      label.setAttribute(attr,"true");
      pass(omitted(sample()),"Libellé exclu · "+attr);
      label.removeAttribute(attr);
    }
    for (const text of ["IBAN","123,45 €","Password","Courriel","FR1234567890","Compte personnel"]) {
      label.textContent=text;
      pass(omitted(sample()),"Aucun libellé sensible · "+text);
    }
    label.textContent="Solde dû";
    group.insertAdjacentHTML("beforeend","<b>Autre</b>");
    pass(omitted(sample()),"Plusieurs libellés possibles écartés");
    group.lastElementChild.remove();
    group.parentElement.setAttribute("role","form");
    pass(omitted(sample()),"Aucun rapprochement dans un formulaire");
    return JSON.stringify({tests});
  } catch(e) { return JSON.stringify({error:e.message,stack:e.stack,tests}); }
})
