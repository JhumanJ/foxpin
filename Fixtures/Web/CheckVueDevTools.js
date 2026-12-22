((inspect,dev) => {
  const tests=[];
  function pass(value,title) {
    if (!value) throw Error(title);
    tests.push(title);
  }
  const request={origin:location.origin,path:location.pathname,nonce:"vue-tools",u:.5,v:.5};
  const point=()=>JSON.parse(inspect(request));
  const diagnostic=()=>JSON.parse(inspect({...request,diagnostic:true}));
  const selected=()=>point().web?.components?.at(-1);
  const fallback=()=>!selected() && point().web?.vueStyles?.[0]?.relation==="element" &&
    diagnostic().diagnostic?.vue==="styles";
  try {
    // Both apps are real Vue 3 mounts. Simulate only the DevTools registries.
    const root=document.getElementById("app"), target=document.getElementById("options");
    const app=root.__vue_app__, peer=document.getElementById("peer").__vue_app__;
    const tree=root._vnode, instance=tree.component;
    const screen=document.createElement("div");
    screen.style.cssText="position:fixed;inset:0;z-index:9;background:white";
    document.body.appendChild(screen);
    const native=point().web;
    pass(native?.dom?.selector==="#options" && selected()?.via===(dev ? "vueNode" : "vnode.el") &&
      diagnostic().diagnostic?.vue==="center","Propriétaire natif sans registre DevTools");
    const actions=instance.subTree.children.find(node=>node.component?.subTree?.el===target.parentElement).component;
    const originalType=actions.type;
    const rootType=instance.type;
    // Nuxt DevTools exposes its own host. It cannot establish Vue DevTools
    // provenance, even if both tools refer to the same application.
    let touched=0;
    const forbiddenNuxt=()=>{touched++; throw Error("Accès à un état privé");};
    const nuxt=window.__NUXT_DEVTOOLS_HOST__={nuxt:{vueApp:peer},inspector:{},devtools:{}};
    for (const key of ["payload","$router","$route","state","$config"]) {
      Object.defineProperty(nuxt.nuxt,key,{get:forbiddenNuxt});
    }
    try {
      actions.type={__name:"PublishActions",__file:"/Users/demo/checkout/app/components/PublishActions.vue"};
      instance.type={__name:"FormEditor"};
      pass(!point().web.nuxt && !diagnostic().diagnostic?.nuxt,"Nuxt DevTools limité à la bonne application");
      nuxt.nuxt.vueApp=app;
      const observed=point().web, state=diagnostic();
      pass(observed.nuxt?.via==="nuxt-devtools" && observed.nuxt.kind==="component" &&
        observed.nuxt.source.file==="app/components/PublishActions.vue" && !observed.nuxt.source.line &&
        observed.components.at(-1).via===native.components.at(-1).via &&
        state.diagnostic?.nuxt==="devtools" && state.diagnostic.vue==="center" &&
        !/PublishActions|FormEditor|checkout|\.vue/.test(JSON.stringify(state)),
        "Nuxt DevTools vérifié, provenance Vue native distincte");
      actions.type={__name:"PublishActions"};
      for (const [kind,file] of [["page","app/pages/Editor.vue"],["layout","app/layouts/Default.vue"]]) {
        instance.type={__name:"FormEditor",__file:file};
        const owner=point().web;
        pass(owner.nuxt?.kind===kind && owner.nuxt.source.file===file && owner.nuxt.via==="nuxt-devtools" &&
          owner.components.at(-1).name==="PublishActions" && !owner.usage,
          "Nuxt DevTools · "+kind+" vérifié dans la chaîne sans invention d’appel");
      }
      instance.type={__name:"FormEditor"};
      pass(!point().web.nuxt && !diagnostic().diagnostic?.nuxt && touched===0,
        "Aucun fichier Nuxt inventé, aucun état de l’application lu");
    } finally { actions.type=originalType;instance.type=rootType;delete window.__NUXT_DEVTOOLS_HOST__; }
    const data=document.createElement("script");
    data.type="application/json";data.id="__NUXT_DATA__";data.setAttribute("data-nuxt-data","nuxt-app");
    root.id="__nuxt";document.body.appendChild(data);
    try {
      actions.type={__name:"PublishActions",__file:"app/components/PublishActions.vue"};
      instance.type={__name:"FormEditor",__file:"app/pages/Editor.vue"};
      const observed=point().web, state=diagnostic();
      pass(observed.nuxt?.via==="vue" && observed.nuxt.kind==="page" &&
        observed.nuxt.source.file==="app/pages/Editor.vue" &&
        observed.components.at(-1).definition.file==="app/components/PublishActions.vue" &&
        state.diagnostic?.nuxt==="center" && state.diagnostic.vue==="center",
        "Page Nuxt et composant Vue associés au même clic sans DevTools");
    } finally { root.id="app";data.remove();actions.type=originalType;instance.type=rootType; }
    const hook=window.__VUE_DEVTOOLS_GLOBAL_HOOK__={apps:[{app:peer},{app}]};
    const agreed=point().web;
    pass(agreed.components.at(-1).via==="vueDevTools" && diagnostic().diagnostic?.vue==="devtools" &&
      agreed.components.map(c=>c.name).join("/")===native.components.map(c=>c.name).join("/") &&
      JSON.stringify(agreed.components.at(-1).definition)===JSON.stringify(native.components.at(-1).definition),
      "Registre DevTools concordant préféré sans perdre la preuve native");
    target.style.left="85%";
    screen.__vueParentComponent={type:{__name:"CentralControl"}};
    const island=document.createElement("button");
    island.style.cssText="position:fixed;left:22%;top:22%;width:6%;height:6%;z-index:11";
    const fiber={tag:3,stateNode:{containerInfo:document.body}};
    fiber.stateNode.current=fiber;
    island.__reactFiber$demo={tag:5,stateNode:island,type:"button",
      return:{tag:0,type:{displayName:"IslandButton"},return:fiber}};
    fiber.child=island.__reactFiber$demo.return;
    fiber.child.child=island.__reactFiber$demo;
    document.body.appendChild(island);
    try {
      actions.type={__name:"PublishActions",__file:"app/components/PublishActions.vue"};
      window.__NUXT_DEVTOOLS_HOST__=nuxt;
      const mixed=diagnostic();
      pass(mixed.diagnostic?.vue==="nearbyDevtools" && mixed.diagnostic.react==="nearby" &&
        mixed.diagnostic.nuxt==="nearbyDevtools" && !mixed.web &&
        !/IslandButton|CentralControl|PublishActions|\.vue/.test(JSON.stringify(mixed)),
        "Dernière sonde enrichie malgré deux frameworks déjà identifiés");
      pass(selected()?.name==="CentralControl" && !point().web.nuxt && !point().web.usage,
        "Aucune preuve DevTools voisine sur le repère central");
    } finally {
      actions.type=originalType;delete screen.__vueParentComponent;island.remove();target.style.left="50%";
      delete window.__NUXT_DEVTOOLS_HOST__;
    }
    // Expose the app exclusively through the registry. Keep the actual VNodes,
    // component identities and source locations generated by the Vue compiler.
    delete target.__vueParentComponent;
    delete target.__vnode;
    delete root.__vue_app__;
    if (dev) delete root._vnode;
    const web=point().web, owner=web?.components?.at(-1), status=diagnostic();
    pass(web?.framework==="vue" && owner?.via==="vueDevTools" &&
      web.components.map(c=>c.name).join(",")==="FormEditor,PublishActions" &&
      (dev ? owner.definition?.file==="components/PublishActions.vue" : !owner.definition) && !web.usage,
      dev ? "Plusieurs applications, propriétaire par _instance" : "Plusieurs applications, propriétaire par _container");
    pass(status.diagnostic?.vue==="devtools" && status.diagnostic.dom && !status.web &&
      !/PublishActions|FormEditor|Options|\.vue/.test(JSON.stringify(status)),"Diagnostic DevTools sans contenu");
    const host=actions.subTree.children.find(node=>node.el===target);
    const positions=new WeakMap([[host.props,["components/PublishActions.vue",14,4]]]);
    window.__vue_tracer__={hasData:true,vnodeToPos:positions};
    const originalTree=actions.subTree;
    const originalCall=actions.vnode;
    try {
      actions.type={__name:"PublishActions",__file:"components/PublishActions.vue"};
      instance.type={__name:"FormEditor",__file:"components/FormEditor.vue"};
      const call=actions.vnode={...originalCall,ctx:instance,props:{}};
      const index=instance.subTree.children.indexOf(originalCall);
      instance.subTree.children[index]=call;
      try {
        positions.set(call.props,["components/FormEditor.vue",32,7]);
        const nested=point().web;
        pass(nested.usage?.via==="vue-tracer" && nested.usage.line===32 && nested.template?.line===14,
          "Appel du composant vérifié depuis un bouton intérieur, distinct de sa ligne de template");
        call.el=target.cloneNode(true);
        pass(!point().web.usage,"Appel écarté si la racine du composant n’est plus la bonne");
      } finally { instance.subTree.children[index]=originalCall; }
    } finally { actions.vnode=originalCall; actions.type=originalType; instance.type=rootType; }
    try {
      // Vue fragments can start with an anchor rather than the target. An
      // identical sibling entry in that fragment must not lend its position.
      const sibling={...host,el:target.cloneNode(true),props:{}};
      positions.set(sibling.props,["components/OtherPanel.vue",11,3]);
      actions.subTree={__v_isVNode:true,el:document.createTextNode(""),type:Symbol.for("v-fgt"),
        shapeFlag:16,children:[sibling,originalTree]};
      const traced=point().web;
      pass(traced.components?.at(-1)?.via==="vueDevTools" && traced.template?.via==="vue-tracer" &&
        traced.template.line===14 && !traced.usage,"Position du VNode exact dans un fragment, sans expando sur le bouton");
      actions.type={};
      pass(point().web.template?.line===14 && !selected() && !point().web.usage,
        "Position conservée sans inventer de composant pour un propriétaire anonyme");
      actions.type=originalType;
      actions.subTree.children.pop();
      pass(fallback() && !point().web.template,"Aucune position empruntée à l’autre enfant du fragment");
    } finally {actions.type=originalType;actions.subTree=originalTree;delete window.__vue_tracer__;}
    try {
      actions.type={__file:"/Users/demo/src/components/ActionPanel.vue"};
      const derived=selected();
      pass(derived?.name==="ActionPanel" && derived.via==="vueDevTools.file-name" &&
        derived.definition?.file==="src/components/ActionPanel.vue" && diagnostic().diagnostic?.vue==="devtools",
        "Nom tiré du fichier, provenance DevTools conservée");
      actions.type={};
      pass(fallback(),"Propriétaire anonyme, aucun parent promu");
      actions.type={__name:"Transition"};
      pass(fallback(),"Composant technique filtré, repli sur le style");
    } finally { actions.type=originalType; }
    target.style.left="25%";target.style.top="25%";
    pass(diagnostic().diagnostic?.vue==="nearbyDevtools" && !selected(),"DevTools voisin réservé au diagnostic");
    target.style.left="50%";target.style.top="50%";
    target.setAttribute("data-v-inspector","components/PublishActions.vue:13:5");
    const annotated=point().web;
    pass(annotated?.components?.at(-1)?.via==="vueDevTools" && annotated.template?.line===13 &&
      !annotated.usage,"Template et propriétaire DevTools sans appel supposé");
    target.removeAttribute("data-v-inspector");
    const clone=target.cloneNode(true);
    clone.style.zIndex="11";target.after(clone);
    clone.__vueParentComponent=actions;
    pass(document.elementFromPoint(innerWidth/2,innerHeight/2)===clone && fallback(),
      "Même bouton, texte, style et pointeur parent sans VNode correspondant");
    clone.remove();
    target.setAttribute("data-foxpin-private","true");
    pass(point().reason==="sensitive" && diagnostic().reason==="sensitive","Cible privée malgré DevTools");
    target.removeAttribute("data-foxpin-private");
    hook.apps=[{app:peer}];
    pass(fallback(),"Autre application seule, repli sur le style");
    hook.apps=[];
    pass(fallback(),"Registre vide sans preuve");
    hook.apps=[app];
    pass(selected()?.via==="vueDevTools","Application directement dans apps");
    delete hook.apps;
    hook.appRecords=[{app}];
    pass(selected()?.via==="vueDevTools","Registre appRecords");
    delete hook.appRecords;
    window.__VUE_DEVTOOLS_KIT_APP_RECORDS__=[{app}];
    pass(selected()?.via==="vueDevTools","Registre du kit Vue DevTools");
    const mounted=app._instance, peerRoot=peer._container;
    delete app._instance;delete root._vnode;
    window.__VUE_DEVTOOLS_KIT_APP_RECORDS__=[{app,rootInstance:instance}];
    pass(selected()?.via==="vueDevTools" && selected().name==="PublishActions",
      "Racine du kit sans _instance ni _vnode");
    app._instance=peerRoot._vnode.component;
    pass(fallback(),"Racine du registre incompatible avec l’instance active sans _vnode");
    delete app._instance;
    // A stale record can point to the right DOM container after another app
    // replaced it. The VNode alone does not establish the app's identity.
    peer._container=root;
    window.__VUE_DEVTOOLS_KIT_APP_RECORDS__=[{app:peer,rootInstance:instance}];
    pass(fallback(),"Racine d’une autre application rejetée malgré le même conteneur");
    peer._container=peerRoot;app._instance=mounted;
    if (!dev) root._vnode=tree;
    delete window.__VUE_DEVTOOLS_KIT_APP_RECORDS__;
    hook.apps=[{app}];
    const version=app.version;
    app.version="2.7.16";
    pass(fallback(),"Version incompatible ignorée");
    app.version=version;
    instance.isUnmounted=true;
    pass(fallback(),"Application démontée ignorée");
    instance.isUnmounted=false;
    let reads=0;
    function forbidden() { reads++;throw Error("Accès interdit"); }
    Object.defineProperty(peerRoot,"ownerDocument",{configurable:true,get:forbidden});
    try {
      hook.apps=[{app:peer},{app}];
      pass(selected()?.via==="vueDevTools" && reads===0,"Getter DOM d’un autre conteneur ignoré");
    } finally {
      delete peerRoot.ownerDocument;
      hook.apps=[{app}];
    }
    const saved=[];
    for (const key of ["props","data","setupState","proxy"]) {
      saved.push([key,Object.getOwnPropertyDescriptor(instance,key)]);
      Object.defineProperty(instance,key,{configurable:true,get:forbidden});
    }
    try {
      Object.defineProperty(hook,"appRecords",{configurable:true,get:forbidden});
      Object.defineProperty(hook.apps,"0",{configurable:true,get:forbidden});
      hook.apps.push({app});
      pass(selected()?.via==="vueDevTools" && reads===0,"Aucun getter du registre ou de l’état privé évalué");
    } finally {
      for (const [key,descriptor] of saved) {
        if (descriptor) Object.defineProperty(instance,key,descriptor);
        else delete instance[key];
      }
    }
    delete window.__VUE_DEVTOOLS_GLOBAL_HOOK__;
    pass(fallback(),"Sans DevTools, style de la cible");
    // Leave the passive registries in the page for the no-mutation checks.
    window.__VUE_DEVTOOLS_GLOBAL_HOOK__={apps:[{app}]};
    window.__vue_tracer__={hasData:true,vnodeToPos:positions};
    window.__NUXT_DEVTOOLS_HOST__=nuxt;
    root.__vue_app__=app;root._vnode=tree;
    const live=point().web;
    pass(live?.components?.at(-1)?.via==="vueDevTools" && live.template?.via==="vue-tracer" &&
      live.template.line===14 && diagnostic().diagnostic.vue==="devtools",
      "Registre et position Vue Tracer visibles dans la page avant la vérification sous CSP");
    return JSON.stringify({tests});
  } catch(e) { return JSON.stringify({error:e.message,stack:e.stack,tests}); }
})
