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
    $('[data-testid="publish"]').click();
    await new Promise(resolve=>setTimeout(resolve,0));
    const updated=point("path").web;
    pass($("#count").textContent==="1" && updated.components?.at(-1)?.name==="PublishButton","Après rendu React",updated);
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
    function nestedFiber(depth) {
      const root={tag:3,stateNode:{}};
      root.stateNode.current=root;
      let branch=root;
      for(let i=0;i<depth;i++) branch={tag:7,return:branch};
      const component={tag:0,type:{displayName:"DeepAction"},return:branch};
      return {tag:5,stateNode:plain,type:"button",return:component};
    }
    plain.__reactFiber$fake=nestedFiber(126);
    pass(point("#plain").web?.components?.at(-1)?.name==="DeepAction","Bouton React à 128 niveaux");
    plain.__reactFiber$fake=nestedFiber(192);
    pass(!point("#plain").web?.framework,"Profondeur React bornée");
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
    window.addVueIsland();
    const mixed=diagnostic();
    pass(mixed.diagnostic?.vue==="nearby" && mixed.diagnostic?.react==="nearby","Diagnostic mixte",mixed);
    const v=point("#vue-island").web, r=point("path").web;
    pass(v?.framework==="vue" && v.components?.at(-1)?.name==="VueIsland" && r?.framework==="react" &&
      r.components?.at(-1)?.name==="PublishButton","Deux frameworks, une seule hiérarchie par cible",[v?.components,r?.components]);
    button.setAttribute("data-foxpin-private","true");
    pass(point("path").reason==="sensitive","Cible React privée");
    window.mountTable();
    return JSON.stringify({tests,result,nested});
  } catch(e) { return JSON.stringify({error:e.message,stack:e.stack,tests}); }
})
