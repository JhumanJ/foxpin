((inspect,dev) => {
  const tests=[];
  function pass(value,title) {
    if (!value) throw Error(title);
    tests.push(title);
  }
  const request={origin:location.origin,path:location.pathname,nonce:"do-not-expose-this-request",u:.5,v:.5,pageRuntime:true};
  const read=(opts={})=>JSON.parse(inspect({...request,...opts}));
  const target=document.getElementById("options");
  const scripts=[...document.scripts], before=document.activeElement;
  const observer=new MutationObserver(()=>{});
  observer.observe(document.head,{childList:true});
  const additions=()=>observer.takeRecords().flatMap(r=>[...r.addedNodes]).filter(n=>n.localName==="script");
  try {
    pass(!window.__VUE_DEVTOOLS_GLOBAL_HOOK__ && !window.__vue_tracer__ && !target.__vueParentComponent &&
      !document.getElementById("app").__vue_app__ && !document.getElementById("peer").__vue_app__,
      "Les instances ne sont pas directement accessibles");
    const fallback=read({pageRuntime:false}).web;
    const status=read({diagnostic:true,pageRuntime:undefined});
    pass(fallback.dom?.selector==="#options" && !fallback.components && !fallback.usage && !fallback.template &&
      fallback.vueStyles?.[0]?.file==="src/components/PublishActions.vue" && fallback.vueStyles[0].relation==="element" &&
      status.diagnostic?.vue==="styles" && status.diagnostic.vueStyle==="element" && !status.web &&
      !JSON.stringify(status).includes("PublishActions") && !additions().length,
      "Sans autorisation, seul le style de la cible est accessible");
    const observed=read().web, button=observed?.components?.at(-1);
    pass(button?.name==="PublishActions" && button.via==="vueDevTools" &&
      observed.components.map(c=>c.name).join("/")==="FormEditor/PublishActions" &&
      observed.template?.via==="vue-tracer" && observed.template.line===14 && !observed.usage &&
      (dev ? button.definition?.file==="components/PublishActions.vue" : !button.definition),
      "Composant et trace du bouton exact dans le monde isolé");
    const added=additions();
    pass(added.length===1 && !added[0].isConnected && !added[0].src &&
      !added[0].textContent.includes(request.nonce) && !added[0].textContent.includes(request.origin) &&
      !added[0].textContent.includes("PublishActions") && document.activeElement===before &&
      document.scripts.length===scripts.length && scripts.every((s,i)=>s===document.scripts[i]),
      "Lecteur statique retiré, sans donnée de requête ni déplacement du focus");
    let replies=0;
    added[0].addEventListener("foxpin-result",()=>replies++);
    for (const name of ["foxpin-leaf","foxpin-read"]) {
      added[0].dispatchEvent(new FocusEvent(name,{relatedTarget:target}));
    }
    pass(!replies,"Les écouteurs sont retirés après chaque inspection");
    const report=read({diagnostic:true});
    pass(!window.__NUXT_DEVTOOLS_HOST__ && !fallback.nuxt &&
      (dev ? observed.nuxt?.via==="nuxt-devtools" && observed.nuxt.kind==="page" &&
        observed.nuxt.source.file==="pages/FormEditor.vue" && report.diagnostic?.nuxt==="devtools" :
        !observed.nuxt && !report.diagnostic?.nuxt),
      "Nuxt DevTools exige une définition vue sur la cible ou ses parents");
    pass(report.diagnostic?.vue==="devtools" && !report.web && !/PublishActions|FormEditor|\.vue/.test(JSON.stringify(report)) &&
      additions().length===1,"Un lecteur par document pour le diagnostic, sans contenu");
    const mount=document.getElementById("app"), state=document.createElement("script");
    state.type="application/json";state.id="__NUXT_DATA__";state.setAttribute("data-nuxt-data","nuxt-app");
    state.textContent='["PRIVATE_HYDRATION"]';mount.id="__nuxt";document.body.appendChild(state);
    try {
      const {web}=read(), status=read({diagnostic:true}).diagnostic;
      pass((dev ? web.nuxt?.via==="nuxt-devtools" && status.nuxt==="devtools" :
        web.nuxt?.via==="template" && web.nuxt.source.line===14 && status.nuxt==="template") &&
        !JSON.stringify(web).includes("PRIVATE_HYDRATION"),"Nuxt dans le monde isolé, sans lire l’hydratation");
    } finally { mount.id="app";state.remove();additions(); }
    target.setAttribute("data-foxpin-private","");
    pass(read().reason==="sensitive" && read({diagnostic:true}).reason==="sensitive" && !additions().length,
      "Aucune tentative sur une cible protégée");
    target.removeAttribute("data-foxpin-private");
    const area=read({region:{x:.45,y:.45,width:.1,height:.1}});
    pass(area.web?.regionCssPx && !area.web.components && !additions().length,
      "Une zone ne reçoit pas le composant de son centre");
    pass(read({origin:"https://other.invalid"}).reason==="targetChanged" &&
      read({path:"/other"}).reason==="targetChanged" && !additions().length,
      "Aucune tentative après un changement de page");
    const clone=target.cloneNode(true);
    clone.style.zIndex="11";target.after(clone);
    try {
      const copy=read().web;
      pass(!copy.components && !copy.template && copy.vueStyles?.[0]?.relation==="element",
        "Un clone sans VNode ne reçoit pas les données du bouton derrière lui");
    } finally { clone.remove(); }
    // Interpose only in this test world. A reply is untrusted even if the
    // underlying DOM observation is valid.
    const head=document.head, append=head.appendChild;
    function duringRead(action) {
      head.appendChild=function(script) {
        script.addEventListener("foxpin-read",e=>{
          e.stopImmediatePropagation();
          action(script);
        });
        return append.call(this,script);
      };
      try { return read(); } finally { delete head.appendChild; }
    }
    const malformed=duringRead(script=>{
      const detail=JSON.stringify({framework:"vue",components:[{name:"Wrong",via:"react-devtools"}],
        dom:{label:"DO-NOT-EXPORT"},usage:{file:"components/Wrong.vue",line:5,via:"vue-tracer"}});
      script.dispatchEvent(new CustomEvent("foxpin-result",{detail}));
    });
    pass(malformed.web?.dom.selector==="#options" && !malformed.web.components && !malformed.web.usage &&
      malformed.web.vueStyles?.[0]?.relation==="element" && !/Wrong|DO-NOT-EXPORT/.test(JSON.stringify(malformed)),
      "Réponse incompatible écartée, observation DOM préservée");
    const mixed=duringRead(script=>{
      const detail=JSON.stringify({framework:"react",components:[{name:"Styled(not a name)",via:"react-fiber"}],
        reactAncestor:{name:"OtherParent",via:"vueNode",ownerCandidate:true},
        template:{file:"components/Wrong.vue",line:5,via:"react-host-jsx"}});
      script.dispatchEvent(new CustomEvent("foxpin-result",{detail}));
    });
    pass(mixed.web?.dom.selector==="#options" && !mixed.web.components && !mixed.web.reactAncestor &&
      !mixed.web.template && !/Wrong|OtherParent/.test(JSON.stringify(mixed)),
      "Données React incompatibles écartées sans modifier la cible");
    try {
      const changed=duringRead(()=>target.after(clone));
      pass(changed.reason==="targetChanged" && !changed.web,"Changement de cible pendant la lecture");
    } finally { clone.remove(); }
    try {
      const hidden=duringRead(()=>target.setAttribute("data-foxpin-private",""));
      pass(hidden.reason==="sensitive" && !hidden.web,"Protection apparue en cours de lecture");
    } finally { target.removeAttribute("data-foxpin-private"); }
    const csp=document.createElement("meta");
    csp.httpEquiv="Content-Security-Policy";csp.content="script-src 'none'";
    head.appendChild(csp);
    additions();
    const blocked=read().web;
    pass(blocked?.dom.selector==="#options" && !blocked.components && !blocked.template &&
      blocked.vueStyles?.[0]?.relation==="element" && additions().length<=1 &&
      read({diagnostic:true}).diagnostic?.vue==="styles" && additions().length<=1,
      "Politique de sécurité respectée, repli sur le style sans nouvelle tentative");
    return JSON.stringify({tests});
  } catch(e) { return JSON.stringify({error:e.message,stack:e.stack,tests}); }
  finally { observer.disconnect(); }
})
