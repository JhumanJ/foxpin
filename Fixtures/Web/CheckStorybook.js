(inspect => {
  const tests=[],initial=location.href;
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
    if (new TextEncoder().encode(result).length>32768 || /DO-NOT-EXPORT|viewMode=|\?path=|[?&]args=/.test(result))
      throw Error("Fuite de paramètres ou dépassement du budget");
    return JSON.parse(result);
  }
  const story=el=>point(el).web?.storybook;
  const id="tableaux--actions";
  const args="&args=private:DO-NOT-EXPORT&globals=DO-NOT-EXPORT#DO-NOT-EXPORT";
  const manager=(key=id)=>history.replaceState(null,"","/examples/?path=/story/"+key+args);
  const preview=(win,key=id,mode="story")=>win.history.replaceState(null,"",
    location.origin+"/examples/iframe.html?id="+key+"&viewMode="+mode+args);
  const table=(title,column,rows)=>'<table><caption>'+title+'</caption><thead><tr><th>'+column+'</th></tr></thead>'+
    '<tbody>'+('<tr><td><button data-testid="edit" aria-label="Modifier '+column+'">Modifier</button></td></tr>').repeat(rows)+
    '</tbody></table>';
  const canvas='<div id="storybook-root">'+table("Documents","Document",3)+table("Supports","Support",2)+
    '<input value="DO-NOT-EXPORT"></div><div id="storybook-docs" hidden></div><button id="outside">Fermer</button>';
  try {
    // Both documents are local, synthetic WKWebView content. document.open
    // gives the blank iframe the parent's origin and URL without any request.
    manager();
    document.head.innerHTML="";
    document.body.innerHTML='<div id="root"><button id="toolbar">Modifier</button><br>'+
      '<iframe id="storybook-preview-iframe" width="650" height="450" data-is-storybook="true"></iframe></div>';
    const frame=document.querySelector("iframe"),toolbar=document.getElementById("toolbar");
    pass(!story(toolbar),"Aucune attribution par la seule URL et le nom de l’iframe");
    const doc=frame.contentDocument;
    doc.open();
    doc.write('<!doctype html><body class="sb-show-main">'+canvas+'</body>');
    doc.close();
    preview(frame.contentWindow);
    const buttons=Array.from(doc.querySelectorAll("table button")),first=buttons[0];
    const shell=point(toolbar).web;
    pass(shell.storybook?.id===id && shell.storybook.context==="manager" && !shell.dom.scope.length &&
      !shell.dom.tableCell && !shell.components,"Le bouton du gestionnaire ne devient pas un contrôle de la story");
    const hits=buttons.map(button=>point(button).web);
    pass(hits.every(hit=>hit.storybook?.id===id && hit.storybook.context==="iframe" &&
      Object.keys(hit.storybook).length===2 && hit.dom.scope.join()==="iframe #storybook-preview-iframe" &&
      !hit.components && hit.dom.identifierMatches["data-testid"]===5),
      "Identifiant sélectionné et iframe vérifiée sans métadonnées de framework");
    // Vue lives in the preview's page world. Two identical controls belong
    // to different components, and the manager does not use Vue.
    const mount=doc.getElementById("storybook-root");
    mount.setAttribute("data-v-app","");
    const setup=doc.createElement("script");
    setup.textContent=`(()=>{
      const appContext={app:{version:"3.5.0"}},root={appContext,isMounted:true};
      root.root=root;
      const buttons=document.querySelectorAll("table button");
      for (const [i,name] of ["DocumentActions","DocumentOptions"].entries()) {
        const el=buttons[i], type={name,__file:"/Users/demo/checkout/client/workbench/"+name+".vue"};
        const ctx=el.__vueParentComponent={type,root,appContext,isMounted:true};
        el.__vnode={__v_isVNode:true,el,type:"button",ctx};
      }
    })()`;
    doc.head.appendChild(setup);setup.remove();
    const inFrame=el=>point(el,{pageRuntime:true}).web;
    const action=inFrame(first);
    pass(!first.__vueParentComponent && action?.storybook?.context==="iframe" &&
      action.components?.at(-1)?.definition?.file==="client/workbench/DocumentActions.vue" &&
      inFrame(buttons[1]).components?.at(-1)?.name==="DocumentOptions" &&
      !inFrame(buttons[2]).components && !inFrame(toolbar).components,
      "Le lecteur Vue suit la cible exacte dans le cadre, sans attribution au gestionnaire ni aux voisins");
    mount.removeAttribute("data-v-app");
    pass(hits.map(h=>h.dom.tableCell.row).join()==="1,2,3,1,2" &&
      hits.map(h=>h.dom.context.find(c=>c.kind==="table").text).join()==="Documents,Documents,Documents,Supports,Supports" &&
      hits.every(h=>h.dom.label==="Modifier "+h.dom.tableCell.header),
      "Tables répétées distinguées par légende, en-tête, libellé ARIA et ligne");
    pass(!story(doc.getElementById("outside")),"Bouton extérieur au canevas ignoré");
    pass(point(doc.querySelector("input")).reason==="sensitive","Contrôle protégé sans identifiant de story");
    pass(point(first,{origin:"https://other.invalid"}).reason==="targetChanged","Origine non concordante");
    pass(!JSON.stringify(point(first,{diagnostic:true})).includes(id) &&
      !point(first,{region:{x:.8,y:.8,width:.1,height:.1}}).web?.storybook,"Ni diagnostic ni zone attribués à une story");
    manager("tableaux--other");
    pass(!story(first) && !story(toolbar),"Sélection modifiée sans mise à jour du canevas");
    preview(frame.contentWindow,"tableaux--other");
    pass(story(first)?.id==="tableaux--other","L’URL vivante de l’iframe remplace son état initial");
    manager();
    preview(frame.contentWindow,id,"docs");
    pass(!story(first),"Mode documentation écarté");
    preview(frame.contentWindow);
    frame.dataset.isStorybook="false";
    pass(!story(first) && !story(toolbar),"Iframe inactive écartée");
    frame.dataset.isStorybook="true";
    doc.body.className="sb-show-preparing-story";
    pass(!story(first),"Changement de story en cours");
    doc.body.className="sb-show-main";
    frame.setAttribute("data-foxpin-private","");
    pass(!story(toolbar) && point(first).reason==="sensitive","Iframe privée écartée");
    frame.removeAttribute("data-foxpin-private");
    manager(id+"&path=/story/"+id);
    pass(!story(first),"Paramètre de sélection ambigu");
    manager();
    preview(frame.contentWindow,id+"&id="+id);
    pass(!story(first),"Deux identifiants dans le canevas");
    preview(frame.contentWindow);
    const duplicate=frame.cloneNode(false);
    frame.after(duplicate);
    pass(!story(first) && !story(toolbar),"Iframes actives ambiguës");
    duplicate.remove();
    document.body.className="sb-show-main";
    document.body.innerHTML=canvas;
    const direct=document.querySelector("table button");
    pass(!story(direct),"Pas de story sur un canevas sans URL d’aperçu");
    preview(window);
    pass(story(direct)?.id===id && story(direct).context==="preview","Canevas seul et sans gestionnaire");
    const previous=story(direct);
    for(const key of ["atelier-cartes--lecture","atelier-cartes--details","atelier-cartes--lecture"]) {
      history.replaceState(null,"","/iframe.html?id="+key+"&viewMode=story"+args);
      const current=story(direct);
      pass(current?.id===key && current.context==="preview" && previous.id===id,
        "Aperçu direct · chaque geste garde la sélection courante · "+key);
    }
    const invalid=["tableaux", "test--abc123456", "test--secret", "auth--login", "user--sk-test",
      "tableaux--test--test", "example--a%2Fb", "test--abcdef123", "test--name%40host",
      "test--%0Acontrol", "a".repeat(32)+"--b", "test--name%3Fargs%3Dhide"];
    pass(invalid.every(key=>{ preview(window,key); return !story(direct); }),
      "Identifiants privés, malformés et trop longs rejetés");
    preview(window);
    document.getElementById("storybook-docs").hidden=false;
    pass(!story(direct),"Racine de documentation active écartée");
    return JSON.stringify({tests});
  } catch(e) { return JSON.stringify({tests,error:String(e),stack:e.stack}); }
  finally {
    document.body.className="";
    document.body.innerHTML="";
    history.replaceState(null,"",initial);
  }
})
