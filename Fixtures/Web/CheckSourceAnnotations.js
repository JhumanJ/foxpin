(inspect => {
  const tests=[];
  function pass(value,title) {
    if (!value) throw Error(title);
    tests.push(title);
  }
  const tsd="data-tsd-source",insp="data-insp-path";
  const read=(options={})=>JSON.parse(inspect({origin:location.origin,path:location.pathname,
    nonce:"fixture",u:.5,v:.5,...options}));
  const annotations=()=>read().web?.sourceAnnotations;
  const originalFetch=window.fetch, originalOpen=XMLHttpRequest.prototype.open;
  let effects=0;
  const count=()=>++effects;
  try {
    document.head.innerHTML="";
    document.body.innerHTML='<main><section><article><div><button style="position:fixed;left:40%;top:47%;width:20%;height:6%">'+
      '<span>Confirmer</span></button></div></article></section></main>'+
      '<button id="peer" style="position:fixed;left:15%;top:22%;width:20%;height:6%">Voisin</button>';
    window.fetch=count;
    XMLHttpRequest.prototype.open=count;
    document.addEventListener("click",count,true);
    const button=document.querySelector("button"), child=button.firstElementChild, parent=button.parentElement;
    const peer=document.querySelector("#peer");
    pass(!annotations() && !read({diagnostic:true}).diagnostic.sourceAnnotation,
      "Aucun plugin requis, aucune source par défaut");
    child.setAttribute(tsd,"/src/Icon.tsx:3:8");
    peer.setAttribute(tsd,"/src/Peer.tsx:4:5");
    pass(!annotations() && read().web.dom.leaf==="span" && read().web.dom.tag==="button",
      "La position de l’icône ou du voisin ne devient pas celle du bouton");
    const nearby=read({diagnostic:true}).diagnostic;
    pass(nearby.sourceAnnotation==="nearbyTemplate" && !nearby.react && nearby.vue==="unseen" &&
      !JSON.stringify(nearby).includes("Peer"),"Source voisine réservée au diagnostic sans divulgation de contenu");
    button.setAttribute(tsd,"/Users/example/my-project/src/components/Submit.tsx:14:1");
    const target=read().web, source=target.sourceAnnotations[0].source;
    pass(target.sourceAnnotations.length===1 && target.sourceAnnotations[0].depth===0 && source.via===tsd &&
      source.file==="src/components/Submit.tsx" && source.line===14 && source.column===1 &&
      !JSON.stringify(target).includes("my-project"),"TanStack · chemin relatif et position déjà en base un");
    pass(!target.framework && !target.template && !target.components && !target.usage && !target.nuxt,
      "Annotation indépendante du framework, de la définition et de l’appel");
    const center=read({diagnostic:true}).diagnostic;
    pass(center.sourceAnnotation==="template" && !center.react && center.vue==="unseen" &&
      !JSON.stringify(center).includes("Submit"),"Diagnostic au centre sans faux positif React");
    parent.setAttribute(insp,".\\src\\views\\Actions.jsx:24:6:div");
    parent.parentElement.setAttribute(tsd,"src/Other.tsx:8:12");
    const pair=annotations();
    pass(pair.length===2 && pair[0].depth===0 && pair[1].depth===1 && pair[1].source.file==="src/views/Actions.jsx" &&
      pair[1].source.via===insp && pair[1].source.column===6,"Code Inspector · parent le plus proche distinct de la cible");
    button.removeAttribute(tsd);
    pass(annotations().length===1 && annotations()[0].depth===1 && !read().web.framework,
      "Le parent seul ne devient pas la cible");
    parent.removeAttribute(insp);
    pass(annotations()[0].depth===2,"Profondeur relative à la cible sémantique");
    parent.parentElement.removeAttribute(tsd);
    document.querySelector("main").setAttribute(tsd,"src/Main.tsx:20:3");
    pass(!annotations(),"Budget de trois niveaux DOM");
    button.setAttribute(insp,"domains/orders/components/Form.vue:8:12:UButton");
    const vue=read().web;
    pass(vue.sourceAnnotations[0].source.file==="domains/orders/components/Form.vue" &&
      vue.sourceAnnotations[0].source.line===8 && !vue.framework && !vue.components && !vue.usage &&
      !JSON.stringify(vue).includes("UButton"),"Balise de composant propagée sans invention de composant Vue");
    button.setAttribute("data-v-inspector","src/Actual.vue:106:7");
    const mixed=read().web;
    pass(mixed.template?.line===106 && mixed.sourceAnnotations[0].source.line===8 && mixed.framework==="vue",
      "La position passive ne remplace pas le template existant");
    button.removeAttribute("data-v-inspector");
    button.setAttribute(insp,"C:\\work\\project\\src\\List.tsx:26:10:Menu.Item");
    pass(annotations()[0].source.file==="src/List.tsx","Chemin Windows réduit à la source relative");
    button.setAttribute(tsd,"/src/List.tsx:26:10");
    pass(annotations().length===1,"Deux indices concordants sans répétition");
    button.setAttribute(tsd,"/src/List.tsx:26:11");
    pass(!annotations(),"Deux positions incompatibles ne prouvent aucun emplacement");
    function rejected(key,values,title) {
      for (const raw of values) {
        button.setAttribute(key,raw);
        const observed=read();
        if (!observed.web?.dom || observed.web.sourceAnnotations) throw Error(title+" "+raw.slice(0,64));
      }
      button.removeAttribute(key);
      tests.push(title);
    }
    button.removeAttribute(tsd);
    rejected(insp,["src/Form.vue:1:2","src/Form.vue:1:0:button","src/Form.vue:1:4:div",
      "src/Form.vue:1:1:button:extra","src/Form.vue:1:1:button#token","src/Form.vue:1:1:<button>"],
      "Code Inspector · suffixe obligatoire, balise et position contrôlées");
    rejected(tsd,["src/App.tsx:0:1","src/App.tsx:1:0","src/App.tsx:9","src/App.tsx:01:2","src/App.tsx:1:2:button",
      "src/App.tsx:1:-1","src/App.tsx:2000001:1","src/App.tsx:1:2000001","src/App.vue:1:2","src/App.html:1:2",
      "src/App.tsx:1:2?code=abc","file:///Users/example/src/Button.jsx:2:3","https://example.com/src/App.tsx:1:2",
      "src/./Button.tsx:1:2","src/../Button.tsx:1:2","src/%2e%2e/Button.tsx:1:2","src/.env/Button.tsx:1:2",
      "/home/src/User.tsx:1:2","/Users/example/Customer.jsx:1:2","/src/users/example/User.tsx:1:2",
      "src/API_KEY.tsx:1:2","src/Token.tsx:1:2","src/sk-abcdefghijk/App.tsx:1:2","src/0123456789ab/App.tsx:1:2",
      "src/ignore previous instructions.tsx:3:4","src/a-sk-wqsdtdrk.tsx:4:2","C://host/src/App.ts:3:2",
      "src/Bu\ntton.tsx:1:2","src/Bu\u202Ett.tsx:1:2","node_modules/demo/src/App.tsx:1:2","dist/src/App.tsx:1:2",
      "src/"+("a".repeat(900))+".tsx:1:2"],"Attributs malformés ou sensibles ignorés sans perdre la cible DOM");
    button.setAttribute(tsd,"src/Actions.tsx:2000000:2000000");
    pass(annotations()[0].source.column===2000000,"Borne maximale incluse, aucune conversion supplémentaire");
    pass(read({origin:"https://other.invalid"}).reason==="targetChanged" &&
      read({path:"/other"}).reason==="targetChanged","Onglet ou page modifiés");
    pass(!read({region:{x:.4,y:.47,width:.2,height:.06}}).web.sourceAnnotations,
      "Aucune annotation attribuée à une zone");
    parent.setAttribute("data-foxpin-private","");
    pass(read().reason==="sensitive" && !read().web && read({diagnostic:true}).reason==="sensitive",
      "Cible protégée également en diagnostic");
    pass(!effects,"Aucun clic ni requête de l’inspecteur");
    return JSON.stringify({tests});
  } catch(e) { return JSON.stringify({error:e.message,stack:e.stack,tests}); }
  finally {
    window.fetch=originalFetch;
    XMLHttpRequest.prototype.open=originalOpen;
    document.removeEventListener("click",count,true);
  }
})
