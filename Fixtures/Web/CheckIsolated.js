(inspect => {
  const tests=[];
  function pass(value,title) {
    if (!value) throw Error(title);
    tests.push(title);
  }
  const $=sel=>document.querySelector(sel);
  function point(el,options={}) {
    const b=el.getBoundingClientRect();
    const req={origin:location.origin,path:location.pathname,nonce:"77777777-7777-4777-8777-777777777777",
      u:(b.left+b.width/2)/innerWidth,v:(b.top+b.height/2)/innerHeight,...options};
    return JSON.parse(inspect(req));
  }
  try {
    const first=$("td p"), second=$("td span");
    pass(!window.mountTable && !window.__REACT_DEVTOOLS_GLOBAL_HOOK__ &&
      !Object.getOwnPropertyNames(first).some(k=>k.startsWith("__reactFiber")),
      "Contexte JavaScript isolé");
    const a=point(first).web, b=point(second).web;
    const masked=point($("#masked"),{pageRuntime:true}).web, styled=point($("#styled"),{pageRuntime:true}).web;
    pass(masked.framework==="react" && !masked.components && !masked.usage &&
      masked.reactAncestor?.name==="RowActions" && masked.reactAncestor.via==="react-devtools" &&
      masked.reactAncestor.ownerCandidate,"Parent confirmé par React DevTools, enfant anonyme");
    pass(styled.components?.at(-1)?.name==="Styled(button)" && styled.components.at(-1).via==="react-devtools" &&
      !styled.reactAncestor,"Nom de bibliothèque explicite via React DevTools");
    pass(!point($("#plain"),{pageRuntime:true}).web.framework,
      "Le Fiber d’un bouton hors de sa racine ne suffit pas");
    const runtime=point(first,{pageRuntime:true}).web;
    pass(runtime.framework==="react" && runtime.components?.at(-1)?.name==="AccountNumber" &&
      ["react-devtools","react-sentry"].includes(runtime.components.at(-1).via) && !runtime.reactAncestor,
      "Annotation conservée quand React ne fournit aucun nom");
    const island=point($("#vue-island"),{pageRuntime:true}).web;
    pass(island.framework==="vue" && island.components?.at(-1)?.name==="VueIsland" && !island.reactAncestor,
      "Îlot Vue indépendant au sein d’une page React");
    pass(a?.framework==="react" && a.components.at(-1)?.name==="AccountNumber" &&
      a.template?.file==="AccountNumber.tsx" && !a.usage && !a.template.line,"Annotation de composant");
    pass(b?.framework==="react" && !b.components && b.template?.file==="components/BankCell.tsx" &&
      b.template?.line===3 && b.template.column===5 && !b.usage,"Position JSX sans appel supposé");
    pass(a.dom.tableCell?.row===1 && a.dom.tableCell.column===1 && a.dom.tableCell.header==="Référence" &&
      b.dom.tableCell?.column===2 && b.dom.tableCell.header==="Code" && !b.dom.unique && !a.dom.unique,
      "Deux sélecteurs ambigus, deux colonnes");
    pass(a.css.color!==b.css.color && a.css.fontSize===b.css.fontSize && a.css.fontWeight===b.css.fontWeight &&
      b.dom.textClasses.join(" ")==="font-mono text-xs text-muted-foreground" &&
      !JSON.stringify(a).includes("PRIVATE") && !JSON.stringify(a).includes("Alpha"),"Typographie et données minimales");
    first.setAttribute("data-sentry-source-file","../../Hidden.tsx");
    second.setAttribute("data-inspector-relative-path","src/../../Hidden.tsx");
    const plain=point(second).web;
    pass(!plain.framework && !point(first).web.framework && plain.dom.tableCell.header==="Code" && plain.css.color===b.css.color,
      "DOM conservé sans attributs valides");
    first.parentElement.rowSpan=2;
    pass(!point(second).web.dom.tableCell,"Position ambiguë avec cellules fusionnées");
    first.parentElement.rowSpan=1;
    const row=first.closest("tr");
    row.setAttribute("data-sentry-source-file","DataRow.tsx");
    row.setAttribute("data-sentry-component","DataRow");
    const parent=point(first).web;
    pass(parent.framework==="react" && parent.ancestorAnnotation?.depth===2 &&
      parent.ancestorAnnotation.name==="DataRow" && !parent.components && !parent.template && !parent.usage,
      "Parent annoté distinct du composant pointé");
    row.removeAttribute("data-sentry-source-file");
    row.setAttribute("data-v-inspector","components/DataRow.vue:10:9");
    const wrapper=point(first).web;
    pass(wrapper.framework==="vue" && wrapper.ancestorAnnotation?.source.line===10 &&
      !wrapper.components && !wrapper.usage && !wrapper.template,"Parent Vue sans fausse attribution");
    const th=$("th");
    th.setAttribute("data-foxpin-private","true");
    pass(!point(first).web.dom.tableCell.header,"En-tête privé ignoré");
    th.removeAttribute("data-foxpin-private");
    th.colSpan=2;
    pass(!point(second).web.dom.tableCell?.header,"En-tête fusionné ignoré");
    second.setAttribute("data-foxpin-private","true");
    pass(point(second).reason==="sensitive" && !point(second).web,"Cellule protégée");
    first.setAttribute("data-v-inspector","components/InvoiceRow.vue:17:7");
    const vue=point(first).web;
    pass(vue.framework==="vue" && vue.template?.file==="components/InvoiceRow.vue" && !vue.usage,"Template Vue isolé");
    // In the isolated world a panel, the mount ID or a .vue path alone
    // cannot identify Nuxt. Never consult the hydration payload itself.
    const mount=document.createElement("main");
    mount.id="__nuxt";
    mount.style.cssText="position:fixed;inset:0;margin:0;z-index:100;background:white";
    mount.innerHTML='<div id="nuxt-devtools-container"></div><button>Lire</button>';
    document.body.appendChild(mount);
    const target=mount.querySelector("button");
    target.style.cssText="position:absolute;left:45%;top:45%;width:10%;height:10%";
    const diagnostic=()=>point(target,{diagnostic:true});
    pass(!diagnostic().diagnostic?.nuxt && !point(target).web.nuxt,
      "Identifiant et panneau Nuxt insuffisants");
    target.setAttribute("data-v-inspector","app/pages/Editor.vue:27:6");
    pass(diagnostic().diagnostic?.vue==="template" && !diagnostic().diagnostic.nuxt && !point(target).web.nuxt,
      "Un template sous pages ne suffit pas à identifier Nuxt");
    const payload=document.createElement("script");
    payload.id="__NUXT_DATA__";payload.type="application/json";payload.setAttribute("data-nuxt-data","nuxt-app");
    payload.textContent='["PRIVATE_HYDRATION"]';document.body.appendChild(payload);
    let reads=0;
    for (const key of ["textContent","innerHTML","text"]) Object.defineProperty(payload,key,{
      get(){reads++;throw Error("Lecture des données d’hydratation");}
    });
    const center=point(target).web, status=diagnostic();
    pass(center.framework==="vue" && center.nuxt?.via==="template" && center.nuxt.kind==="page" &&
      center.nuxt.source.file==="app/pages/Editor.vue" && center.nuxt.source.line===27 &&
      !center.components && !center.usage && status.diagnostic?.nuxt==="template" &&
      !status.web && !/Editor|Lire|PRIVATE_HYDRATION|\.vue/.test(JSON.stringify(status)),
      "Nuxt isolé · position du template sans revendiquer DevTools");
    target.style.left="80%";
    const away=diagnostic();
    pass(away.diagnostic?.nuxt==="nearbyTemplate" && away.diagnostic.vue==="nearbyTemplate" &&
      !point(mount).web.nuxt && !point(mount).web.template,"Template Nuxt voisin réservé au diagnostic");
    target.setAttribute("data-foxpin-private","true");
    pass(!diagnostic().diagnostic?.nuxt && point(target).reason==="sensitive","Template Nuxt privé écarté");
    target.removeAttribute("data-foxpin-private");
    target.setAttribute("data-v-inspector","/Users/demo/client/node_modules/plugin/components/Private.vue:3:7");
    pass(!point(target).web.nuxt && !diagnostic().diagnostic?.nuxt,
      "Une dépendance tierce ne devient pas un composant métier Nuxt");
    target.setAttribute("data-v-inspector","../../PRIVATE_HYDRATION.vue:9:1");
    pass(!diagnostic().diagnostic?.nuxt && !point(target).web.nuxt && reads===0,
      "Aucun chemin dangereux ni lecture des données d’hydratation");
    target.removeAttribute("data-v-inspector");
    const sheet=document.createElement("style");
    sheet.setAttribute("data-vite-dev-id","/Users/demo/client/app/pages/Editor.vue?vue&type=style&scoped=aabbcc01");
    document.head.appendChild(sheet);target.setAttribute("data-v-aabbcc01","");
    const styles=diagnostic().diagnostic;
    pass(styles.vue==="nearbyStyles" && styles.vueStyle==="element" && !styles.nuxt && !point(target).web.nuxt,
      "Style de page seul, aucun composant Nuxt attesté");
    target.setAttribute("data-sentry-source-file","OtherControl.tsx");
    target.setAttribute("data-sentry-component","OtherControl");
    const jsx=diagnostic();
    pass(jsx.diagnostic?.react==="nearbyTemplate" && !jsx.diagnostic.nuxt && !point(mount).web.components &&
      !/OtherControl|PRIVATE_HYDRATION/.test(JSON.stringify(jsx)) && reads===0,
      "Annotation React voisine sans Fiber ni DevTools accessibles");
    mount.remove();payload.remove();sheet.remove();
    const csp=document.createElement("meta");
    csp.httpEquiv="Content-Security-Policy";csp.content="script-src 'none'";
    document.head.appendChild(csp);
    const blocked=point($("#styled"),{pageRuntime:true}).web;
    pass(!blocked.framework && !blocked.components && blocked.dom?.tag==="button" && blocked.css?.borderRadius==="10px",
      "Le refus du script laisse le bouton et ses styles accessibles");
    const annotated=$("#styled");
    annotated.setAttribute("data-sentry-source-file","PublicAction.tsx");
    annotated.setAttribute("data-sentry-component","PublicAction");
    const fallback=point(annotated,{pageRuntime:true}).web;
    pass(fallback.components?.at(-1)?.via==="react-sentry" && fallback.template?.file==="PublicAction.tsx" &&
      !fallback.usage && !fallback.reactAncestor,"Sans lecteur, provenance Sentry conservée sans appel JSX");
    return JSON.stringify({tests});
  } catch(e) { return JSON.stringify({error:e.message,stack:e.stack,tests}); }
})
