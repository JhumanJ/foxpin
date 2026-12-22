(async (inspect,dev,major) => {
  const tests = [];
  function pass(value,title,details) {
    if (!value) throw Error(title+" · "+JSON.stringify(details)?.slice(0,1000));
    tests.push(title);
  }
  const $ = sel => document.querySelector(sel);
  function point(sel,options={}) {
    const b=$(sel).getBoundingClientRect();
    const req={origin:location.origin,path:location.pathname,nonce:"77777777-7777-4777-8777-777777777777",
      u:(b.left+b.width/2)/innerWidth,v:(b.top+b.height/2)/innerHeight,...options};
    return JSON.parse(inspect(req));
  }
  try {
    pass(Number(window.fixtureVersion?.split(".")[0])===major,"React "+major+" monté",window.fixtureVersion);
    const result=point("path"), w=result.web, nested=point('[data-testid="second"]');
    pass(w?.framework==="react" && w.dom.leaf==="path" && w.dom.tag==="button" &&
      w.dom.label==="Publier","React · SVG vers bouton",result);
    pass(w.components?.at(-1)?.name==="PublishButton","Nom explicite",w.components);
    pass(w.dom.unique && w.dom.selector==='[data-testid="publish"]' && nested.web.dom.unique &&
         nested.web.dom.selector==='[data-testid="second"]',"Deux instances",nested);
    pass(w.css.borderRadius==="10px" && w.css.fontWeight==="600","Styles conservés",w.css);
    pass(!JSON.stringify(result).includes("SECRET_SHOULD_STAY_PRIVATE") && point("input").reason==="sensitive","Champs protégés");
    pass(!point("#plain").web?.framework && !point("#plain").web?.components,"HTML hors de la racine");
    pass(point("#dialog").web?.framework==="react","Portail");
    if (dev) {
      pass(w.components.map(c=>c.name).join("/")==="ReactEditor/PublishToolbar/PublishButton","Parents réels",w.components);
      pass(w.leafComponent?.name==="PublishGlyph","Icône distincte",w.leafComponent);
      const save=point('[data-testid="save"]').web;
      pass(save.components?.at(-1)?.name==="SaveButton" && save.components.filter(c=>c.name==="SaveButton").length===1,
        "memo et forwardRef",save.components);
      if (major===18) {
        pass(w.usage?.file==="components/PublishToolbar.tsx" && w.usage.line===8 && nested.web.usage?.line===9,
          "Deux appels JSX distincts",[w.usage,nested.web.usage,w.components]);
        pass(w.template?.file==="components/PublishButton.tsx" && w.template.line===4 &&
          !w.components.at(-1).definition,"JSX du bouton séparé de son appel",w.template);
      }
    }
    if (!dev || major===19) pass(!w.usage && !w.template,"Aucune source supposée");
    if (!dev) pass(w.components.length===1 && !w.leafComponent,"Noms minifiés écartés",w.components);
    pass(!JSON.stringify(result).includes("/Users/") && !JSON.stringify(result).includes("node_modules"),"Aucun chemin système");
    pass($("#count").textContent==="0","Aucune activation");
    {
      const button=$('[data-testid="publish"]');
      const diag=point("#plain",{diagnostic:true});
      pass(diag.diagnostic?.react==="runtime" && !diag.web && !JSON.stringify(diag).includes("Publish"),
        "Racine React vérifiée dans la page",diag);
      button.setAttribute("data-sentry-source-file","OtherPanel.tsx");
      button.setAttribute("data-sentry-component","OtherPanel");
      const live=point("path").web;
      pass(live.components?.at(-1)?.name==="PublishButton" && !live.template?.file.includes("OtherPanel"),
        "La preuve Fiber prime sur une annotation contradictoire",live);
      button.removeAttribute("data-sentry-source-file");button.removeAttribute("data-sentry-component");
    }
    $('[data-testid="publish"]').click();
    await new Promise(resolve=>setTimeout(resolve,0));
    const updated=point("path").web;
    pass($("#count").textContent==="1" && updated.components?.at(-1)?.name==="PublishButton","Après rendu React",updated);
    if (dev) pass(point('[data-testid="save"]').web.components?.at(-1)?.name==="SaveButton",
      "Le bouton mémoïsé conserve son identité après le rendu de son voisin");
    const plain=$("#plain");
    let touched=0;
    Object.defineProperty(plain,"__reactFiber$getter",{configurable:true,get(){touched++; throw Error("getter")}});
    pass(!point("#plain").web?.framework && touched===0,"Getter ignoré");
    delete plain.__reactFiber$getter;
    const fake={stateNode:plain,type:"button",tag:5};
    fake.return=fake;
    plain.__reactFiber$fake=fake;
    pass(!point("#plain").web?.framework,"Cycle ignoré");
    plain.__reactFiber$fake=Object.getOwnPropertyNames($("path")).filter(k=>k.startsWith("__reactFiber$")).map(k=>$("path")[k])[0];
    pass(!point("#plain").web?.framework,"Autre cible ignorée");
    function nestedFiber(depth,containerInfo=document.body) {
      const root={tag:3,stateNode:{containerInfo}};
      root.stateNode.current=root;
      let branch=root;
      for (let i=0;i<depth;i++) {
        branch.child={tag:7,return:branch};
        branch=branch.child;
      }
      const component={tag:0,type:{displayName:"DeepAction"},return:branch};
      branch.child=component;
      component.child={tag:5,stateNode:plain,type:"button",return:component};
      return component.child;
    }
    plain.__reactFiber$fake=nestedFiber(126);
    pass(point("#plain").web?.components?.at(-1)?.name==="DeepAction","Bouton React à 128 niveaux");
    plain.__reactFiber$fake=nestedFiber(192);
    pass(!point("#plain").web?.framework,"Profondeur React bornée");
    const host=plain.__reactFiber$fake=nestedFiber(1);
    const inner=host.return, outer=inner.return;
    outer.tag=0;outer.type={displayName:"ParentPanel"};
    host._debugOwner=outer;
    pass(point("#plain").web.components?.at(-1)?.name==="ParentPanel",
      "Le créateur JSX d’un enfant transmis est distingué du conteneur");
    delete host._debugOwner;
    inner.type={name:"x"};
    const anonymous=point("#plain").web;
    pass(!anonymous.components && !anonymous.usage && anonymous.reactAncestor?.name==="ParentPanel" &&
      anonymous.reactAncestor.ownerCandidate,"Un enfant minifié ne prend pas le nom de son parent",anonymous);
    inner.type={displayName:"Styled(button)"};
    const styled=point("#plain").web;
    pass(styled.components?.at(-1)?.name==="Styled(button)" && !styled.reactAncestor && !styled.usage,
      "Nom explicite de la bibliothèque de styles",styled);
    inner.type={displayName:"DeepAction"};
    inner.child={...host,stateNode:$("#dialog")};
    pass(!point("#plain").web.framework,"Fiber détaché même si son ancien chemin pointe sur la racine courante");
    inner.child=host;
    plain.setAttribute("data-sentry-source-file","OtherPanel.tsx");
    plain.setAttribute("data-sentry-component","OtherPanel");
    const conflict=point("#plain").web;
    pass(conflict.components?.at(-1)?.name==="DeepAction" && !conflict.template && !conflict.usage,
      "Un attribut Sentry incompatible ne fournit pas le fichier d’un Fiber vérifié");
    plain.removeAttribute("data-sentry-source-file");plain.removeAttribute("data-sentry-component");
    delete plain.__reactFiber$fake;
    const diagnostic = () => point("#plain",{diagnostic:true});
    const runtime=diagnostic();
    pass(runtime.diagnostic?.react==="runtime" && runtime.diagnostic.vue==="unseen","Racine React vérifiée",runtime);
    const button=$('[data-testid="publish"]');
    button.style="position:fixed;left:45%;top:45%;width:10%;height:10%;z-index:10";
    const center=diagnostic();
    pass(center.diagnostic?.react==="center" && !center.web && !JSON.stringify(center).includes("Publish"),
      "Diagnostic React sans contenu",center);
    button.style.left="20%";button.style.top="20%";
    const nearby=diagnostic();
    pass(nearby.diagnostic?.react==="nearby" && !point("#plain").web?.framework,"Diagnostic indépendant des gestes",nearby);
    plain.style.cssText="position:fixed;left:45%;top:45%;width:10%;height:10%;z-index:10";
    plain.setAttribute("data-inspector-relative-path","components/PlainControl.tsx");
    plain.setAttribute("data-inspector-line","12");
    plain.setAttribute("data-inspector-column","3");
    pass(diagnostic().diagnostic?.react==="nearby" && point("#plain").web.template?.line===12 &&
      !point("#plain").web.components,"Fiber voisin préféré à la position JSX centrale");
    plain.setAttribute("data-sentry-source-file","PlainControl.tsx");
    plain.setAttribute("data-sentry-component","PlainControl");
    pass(diagnostic().diagnostic?.react==="nearby" && point("#plain").web.components.at(-1).via==="react-sentry",
      "Le nom Sentry central ne masque pas un Fiber vérifié ailleurs");

    // Keep React's actual host nodes, current tree and (when present) JSX
    // positions. Only the DevTools registries are simulated.
    const root=$("#root");
    const link=Object.getOwnPropertyNames(root).find(k=>k.startsWith("__reactContainer$"));
    const fiberRoot=root[link]?.stateNode;
    pass(fiberRoot?.current?.stateNode===fiberRoot && fiberRoot.containerInfo===root,"Racine active du rendu réel");
    const renderer={rendererPackageName:"react-dom",version:window.fixtureVersion};
    let invoked=0;
    const forbidden=()=>{invoked++; throw Error("API ou donnée privée consultée");};
    renderer.findFiberByHostInstance=forbidden;
    const hook=window.__REACT_DEVTOOLS_GLOBAL_HOOK__={
      renderers:new Map([[1,renderer]]),_fiberRoots:new Map(),getFiberRoots:forbidden
    };
    try {
      pass(diagnostic().diagnostic?.react==="nearby" && point("path").web.components.at(-1).via==="react-fiber",
        "Hook vide, provenance Fiber conservée");
      hook._fiberRoots.set(1,new Set([{current:fiberRoot.current,containerInfo:root}]));
      pass(diagnostic().diagnostic?.react==="nearby","Racine étrangère pointant sur le bon arbre rejetée");
      hook._fiberRoots.set(1,new Set([fiberRoot]));
      renderer.rendererPackageName="react-native";
      pass(diagnostic().diagnostic?.react==="nearby","Moteur non DOM ignoré");
      renderer.rendererPackageName="react-dom";
      const withTools=diagnostic(), registered=point("path").web;
      pass(withTools.diagnostic?.react==="nearbyDevtools" && !withTools.web &&
        !/Publish|PlainControl|\.tsx|SECRET/.test(JSON.stringify(withTools)) &&
        point("#plain").web.components.at(-1).name==="PlainControl",
        "DevTools ailleurs, aucun détail dans le diagnostic ni transfert au centre",withTools);
      pass(registered.components.at(-1).via==="react-devtools" &&
        registered.components.map(c=>c.name).join("/")===updated.components.map(c=>c.name).join("/") &&
        JSON.stringify(registered.usage)===JSON.stringify(updated.usage) &&
        JSON.stringify(registered.template)===JSON.stringify(updated.template),
        "DevTools conserve la hiérarchie et les preuves JSX natives",registered.components);
      const peer=document.createElement("aside"), anotherRoot={containerInfo:peer};
      document.body.appendChild(peer);
      anotherRoot.current={tag:3,stateNode:anotherRoot};
      for (const key of ["ownerDocument","getRootNode"]) Object.defineProperty(peer,key,{get:forbidden});
      hook._fiberRoots.set(1,new Set([anotherRoot,fiberRoot]));
      pass(diagnostic().diagnostic?.react==="nearbyDevtools" && invoked===0,
        "Plusieurs racines, aucun getter DOM de l’autre application évalué");
      peer.remove();
      hook._fiberRoots.set(1,new Set([fiberRoot,...Array.from({length:33},()=>({}))]));
      pass(diagnostic().diagnostic?.react==="nearby","Registre React démesuré ignoré, preuve native conservée");
      hook._fiberRoots.set(1,new Set([fiberRoot]));
      const key=Object.getOwnPropertyNames(button).find(k=>k.startsWith("__reactFiber$"));
      const descriptor=Object.getOwnPropertyDescriptor(button,key);
      try {
        delete button[key];
        const fromRoot=point("path").web;
        pass(fromRoot.components?.at(-1)?.via==="react-devtools" &&
          fromRoot.components.at(-1).name==="PublishButton","Parcours DevTools sans lien Fiber direct",fromRoot);
        const clone=button.cloneNode(true);
        clone.style.zIndex="20";button.after(clone);
        try {
          pass(!point("path").web?.components,"Un clone au même endroit ne peut pas emprunter la racine React");
        } finally { clone.remove(); }
      } finally { Object.defineProperty(button,key,descriptor); }
      button.style.left="45%";button.style.top="45%";plain.style.visibility="hidden";
      pass(diagnostic().diagnostic?.react==="devtools","Composant central confirmé par React DevTools");
      button.style.left="20%";button.style.top="20%";plain.style.visibility="";
      hook._renderers={2:renderer};hook._fiberRoots={2:new Set([fiberRoot])};delete hook.renderers;
      pass(diagnostic().diagnostic?.react==="nearbyDevtools","Registre historique avec racines par identifiant");
      Object.defineProperty(hook._fiberRoots,"2",{configurable:true,get:forbidden});
      pass(diagnostic().diagnostic?.react==="nearby" && invoked===0,
        "Aucune méthode ni aucun getter de React DevTools appelé");
      hook._fiberRoots={2:new Set([fiberRoot])};
      button.setAttribute("data-foxpin-private","true");
      pass(diagnostic().diagnostic?.react==="template" && point("path").reason==="sensitive",
        "Un Fiber protégé n’enrichit pas les annotations publiques");
      button.removeAttribute("data-foxpin-private");
    } finally {
      delete window.__REACT_DEVTOOLS_GLOBAL_HOOK__;
      for (const key of ["style","data-inspector-relative-path","data-inspector-line","data-inspector-column",
        "data-sentry-source-file","data-sentry-component"]) plain.removeAttribute(key);
    }
    window.addVueIsland();
    const mixed=diagnostic();
    pass(mixed.diagnostic?.vue==="nearby" && mixed.diagnostic?.react==="nearby","Diagnostic mixte",mixed);
    const v=point("#vue-island").web, r=point("path").web;
    pass(v?.framework==="vue" && v.components?.at(-1)?.name==="VueIsland" && r?.framework==="react" &&
      r.components?.at(-1)?.name==="PublishButton","Deux frameworks, une seule hiérarchie par cible",[v?.components,r?.components]);
    button.setAttribute("data-foxpin-private","true");
    pass(point("path").reason==="sensitive","Cible React privée");
    window.mountRepeated();
    const repeated=[1,2,3,4].map(i=>point("main section:nth-child("+i+") button").web);
    const sections=repeated.map(w=>w.dom.context?.find(c=>c.kind==="section")?.text);
    pass(repeated.every(item=>item.components?.at(-1)?.name==="PublishButton" &&
      item.dom.label==="Publier" && item.dom.identifierMatches?.["data-testid"]===4) &&
      sections[0]==="Brouillons" && sections[1]==="Publications",
      "Même composant, même identifiant et même libellé, sections distinctes",sections);
    pass(!sections[2] && !sections[3] && !repeated[2].dom.unique && !repeated[3].dom.unique &&
      new Set(repeated.map(item=>JSON.stringify(item.dom.nodePath))).size===4,
      "Deux rendus ambigus restent distincts sans leur inventer un titre");
    if (dev && major===18) {
      pass(repeated[0].usage?.file==="pages/ReactEditor.tsx" &&
        repeated.every(item=>item.usage?.line===repeated[0].usage.line),
        "Quatre instances à la même ligne d’appel JSX",repeated.map(item=>item.usage));
    } else pass(repeated.every(item=>!item.usage),"La répétition DOM ne fournit aucune ligne d’appel");
    window.mountTable();
    // The branch is internally consistent, but its alleged host is outside
    // the declared container. It must not pass the page reader's mount check.
    plain.__reactFiber$fake=nestedFiber(1,root);
    window.__REACT_DEVTOOLS_GLOBAL_HOOK__=hook;
    const masked=point("#masked").web, styledControl=point("#styled").web;
    pass(masked.framework==="react" && !masked.components && !masked.usage &&
      masked.reactAncestor?.name==="RowActions" && masked.reactAncestor.via==="react-devtools" &&
      masked.reactAncestor.ownerCandidate,"Parent confirmé par React DevTools, enfant anonyme");
    pass(styledControl.components?.at(-1)?.name==="Styled(button)" && styledControl.components.at(-1).via==="react-devtools" &&
      !styledControl.reactAncestor,"Nom de bibliothèque explicite via React DevTools");
    pass(!point("#plain").web.framework,
      "Le Fiber d’un bouton hors de sa racine ne suffit pas");
    const tableRuntime=point("td p").web;
    pass(tableRuntime.framework==="react" && tableRuntime.components?.at(-1)?.name==="AccountNumber" &&
      ["react-devtools","react-sentry"].includes(tableRuntime.components.at(-1).via) && !tableRuntime.reactAncestor,
      "Annotation conservée quand React ne fournit aucun nom");
    const island=point("#vue-island").web;
    pass(island.framework==="vue" && island.components?.at(-1)?.name==="VueIsland" && !island.reactAncestor,
      "Îlot Vue indépendant au sein d’une page React");
    return JSON.stringify({tests,result,nested});
  } catch(e) { return JSON.stringify({error:e.message,stack:e.stack,tests}); }
})
