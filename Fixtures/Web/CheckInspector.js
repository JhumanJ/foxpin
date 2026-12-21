(inspect => {
  const tests=[];
  function pass(value,title) {
    if (!value) throw Error(title);
    tests.push(title);
  }
  const $=s=>document.querySelector(s);
  try {
    // This runner has no foreground window. Simulate a visible document only
    // inside this disposable fixture. No events or runtime hooks are needed.
    Object.defineProperty(document,"visibilityState",{configurable:true,value:"visible"});
    document.head.innerHTML="";
    document.body.innerHTML='<main id="__nuxt"><section><button data-testid="tab-blue"><span>Choisir</span></button></section></main>'+
      '<div id="nuxt-devtools-container"><nuxt-devtools-frame></nuxt-devtools-frame></div>'+
      '<nuxt-devtools-inspect-panel></nuxt-devtools-inspect-panel>'+
      '<div id="vue-tracer-overlay" style="position:fixed;inset:0;pointer-events:none;opacity:1">'+
      '<svg width="100%" height="100%"><rect rx="4" style="opacity:1"></rect></svg>'+
      '<div style="opacity:1;position:fixed;left:8px;top:8px"><div></div><div></div></div></div>';
    const target=$("button"), section=$("section"), overlay=$("#vue-tracer-overlay"), rect=$("rect");
    const text=overlay.lastElementChild, label=text.firstElementChild, path=text.lastElementChild;
    const frame=$("nuxt-devtools-frame").attachShadow({mode:"open"});
    frame.innerHTML='<button title="Toggle Component Inspector">Inspector</button>';
    const panel=$("nuxt-devtools-inspect-panel").attachShadow({mode:"open"});
    target.style.cssText="position:fixed;left:40%;top:47%;width:20%;height:6%";
    let gestures=0;
    for (const event of ["pointermove","click","keydown","copy","paste"]) {
      document.addEventListener(event,()=>++gestures,true);
    }
    const source="domains/demo/components/Toolbar.vue:14:6";
    const draw=(element,padding=0)=>{
      const box=element.getBoundingClientRect();
      for (const key of ["x","y","width","height"]) {
        rect.setAttribute(key,box[key]+(key==="x"||key==="y" ? -padding : 2*padding));
      }
    };
    const read=(options={})=>JSON.parse(inspect({origin:location.origin,path:location.pathname,nonce:"probe",
      u:.5,v:.5,since:Date.now(),...options}));
    const matches=()=>read().web?.nuxtInspector;
    draw(target);
    path.textContent=source;
    label.textContent="<button>";
    pass(!matches() && !read().web.template && !read().web.components,"Géométrie seule insuffisante même au bon endroit");
    section.setAttribute("data-v-inspector",source);
    pass(!matches() && read().web.ancestorAnnotation?.depth===1,"Un parent annoté ne valide pas le survol");
    section.removeAttribute("data-v-inspector");
    target.setAttribute("data-v-inspector",source);
    const hit=read().web;
    pass(hit.nuxtInspector?.via==="vue-tracer-overlay" && hit.nuxtInspector.source.line===14 &&
      !hit.components && !hit.usage && hit.template?.via==="data-v-inspector","Survol corroboré sur la cible sans inventer d’appel");
    const status=read({diagnostic:true});
    pass(status.diagnostic?.nuxt==="inspector" && status.diagnostic?.vue==="template" &&
      !JSON.stringify(status).includes("Toolbar"),"Diagnostic limité à la provenance sans contenu");
    section.setAttribute("data-v-app","");
    pass(!matches(),"Une application Vue imbriquée ne reprend pas le panneau de la page");
    section.removeAttribute("data-v-app");
    const now=Date.now, since=now();
    let aged;
    try { Date.now=()=>since+501; aged=read({since}); } finally { Date.now=now; }
    pass(aged.web.template.line===14 && !aged.web.nuxtInspector && read({since:performance.timeOrigin-100}).reason==="targetChanged",
      "Requête ancienne ou document remplacé");
    pass(read({path:"/elsewhere"}).reason==="targetChanged" && read({origin:"https://other.invalid"}).reason==="targetChanged",
      "Route ou origine modifiée avant lecture");
    path.textContent="domains/demo/components/Toolbar.vue:18:6";
    pass(!matches() && read().web.template.line===14,"Réouverture avec ancien survol et rectangle identique");
    target.setAttribute("data-v-inspector",path.textContent);
    path.textContent=source;
    pass(!matches(),"Même URL, élément mis à jour");
    target.setAttribute("data-v-inspector",source);
    label.textContent="<section>";
    pass(!matches(),"Nom du conteneur rejeté même si les dimensions sont identiques");
    label.textContent="<button>";
    draw(target.firstElementChild);
    pass(!matches(),"Rectangle du sous-élément rejeté");
    draw(target);
    rect.style.transform="translateX(9px)";
    pass(!matches(),"Décalage visuel du rectangle rejeté");
    rect.style.transform="";
    path.textContent="/Users/private/project/"+source;
    pass(!matches() && !JSON.stringify(read()).includes("private"),"Chemin de machine exclu");
    path.textContent=source;
    overlay.style.opacity="0";
    pass(!matches(),"Calque fermé");
    overlay.style.opacity="1";
    Object.defineProperty(document,"visibilityState",{configurable:true,value:"hidden"});
    pass(!matches(),"Onglet invisible");
    Object.defineProperty(document,"visibilityState",{configurable:true,value:"visible"});
    const clone=overlay.cloneNode(true);
    overlay.after(clone);
    pass(!matches(),"Calques ambigus");
    clone.remove();
    panel.innerHTML='<button title="Close">Close</button><div title="File"></div><span>'+source+
      '</span><div title="Component Tree"></div><span>main &gt; section &gt; button</span>';
    pass(!matches(),"Panneau et survol simultanés non attribués");
    text.style.opacity="0";
    rect.setAttribute("rx","8");
    draw(target,10);
    const fixed=read().web;
    pass(fixed.nuxtInspector?.via==="nuxt-devtools-inspect-panel" && !fixed.components && !fixed.usage,
      "Sélection Nuxt vérifiée avec bordure et panneau visibles");
    panel.querySelector("span").textContent="app/pages/Other.vue:14:6";
    pass(!matches(),"Panneau différent du fichier actif");
    panel.querySelector("span").textContent=source;
    panel.querySelector("span").hidden=true;
    pass(!matches(),"Source du panneau masquée");
    panel.querySelector("span").hidden=false;
    panel.lastElementChild.textContent="main > section";
    pass(!matches(),"Sélection du parent rejetée");
    panel.lastElementChild.textContent="main > section > button";
    target.setAttribute("data-foxpin-private","");
    pass(read().reason==="sensitive" && !read().web && !gestures,"Cible protégée, aucun événement généré");
    return JSON.stringify({tests});
  } catch(e) { return JSON.stringify({error:e.message,stack:e.stack,tests}); }
  finally { delete document.visibilityState; }
})
