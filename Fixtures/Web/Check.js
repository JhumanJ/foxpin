(async (inspect,dev,fromClient=false) => {
  const tests=[];
  const pass=(ok,name,extra)=>{
    if (!ok) throw Error(name+" · "+JSON.stringify(extra)?.slice(0,800));
    tests.push(name);
  };
  const id = "77777777-7777-4777-8777-777777777777";
  const request = (x,y,extra={}) => ({
    origin:location.origin,path:location.pathname,nonce:id,u:x/innerWidth,v:y/innerHeight,pageRuntime:fromClient,...extra
  });
  const point = (el,opts) => {
    const b=el.getBoundingClientRect();
    return JSON.parse(inspect(request(b.left+b.width/2,b.top+b.height/2,opts)));
  };
  const $ = sel => document.querySelector(sel);
  try {
    pass((fromClient ? !window.finished && !$("#app").__vue_app__ : window.finished) && !!$("#actions"),
      fromClient ? "Vue montée, instances masquées" : "Vue montée",document.body.innerText.slice(0,150));
    const first = $('[data-testid="publish"]'), icon=first.querySelector("path");
    let r=point(icon), d=r.web?.dom;
    pass(d?.tag === "button" && d?.leaf === "path" && d?.label==="Publier","SVG → bouton",r);
    icon.setAttribute("aria-hidden","true");
    pass(point(icon).web?.dom?.label === "Publier","Icône décorative");
    icon.removeAttribute("aria-hidden");
    pass(d?.unique && d?.selector==='[data-testid="publish"]',"Sélecteur vérifié",d);
    pass(r.web.css.borderRadius === "10px" && r.web.layout.nextGapPx===14,"CSS et écart mesuré",r.web.layout);
    pass(r.web.path==="/forms/:id/edit" && !JSON.stringify(r).includes("secret-test"),"URL assainie",r.web.path);
    pass(point(first,{origin:"http://other.invalid"}).reason==="targetChanged","Origine rejetée");
    pass(point(first,{path:"/other"}).reason==="targetChanged","Navigation rejetée");
    pass(point(first,{u:1}).reason==="uncertainGeometry","Hors viewport");
    pass(point($('[data-testid="preview"]')).web?.dom?.selector==='[data-testid="preview"]',"Seconde instance et slot");
    pass(point($(".pair button")).web?.dom?.unique===false,"Sélecteur ambigu");
    pass(point($("input")).reason==="sensitive" && point($("[contenteditable]")).reason==="sensitive","Champs protégés");
    if (dev) {
      const names=r.web.components?.map(c=>c.name);
      pass(r.web.framework==="vue","Framework Vue identifié");
      pass(names?.join(",")==="FormEditor,PublishActions,BaseButton","Hiérarchie réelle",r.web);
      pass(r.web.usage?.file==="components/PublishActions.vue" && r.web.usage.line===9,"Usage et ligne de l’appel",[r.web.usage,r.web.components,r.web.template]);
      pass(!JSON.stringify(r).includes("/Users/"),"Aucun chemin absolu");
      const app=$("#app"), state=document.createElement("script");
      state.type="application/json";state.id="__NUXT_DATA__";state.setAttribute("data-nuxt-data","nuxt-app");
      app.id="__nuxt";document.body.appendChild(state);
      try {
        const page=point(icon).web;
        pass(page.nuxt?.via==="vue" && page.nuxt.source.file==="pages/FormEditor.vue" &&
          page.components.at(-1).name==="BaseButton" && page.usage?.line===9,
          "Nuxt sans DevTools, page distincte du bouton et de son appel",page.nuxt);
      } finally { app.id="app";state.remove(); }
    } else {
      pass(r.web.components?.map(c=>c.name).join(",")==="FormEditor,PublishActions,BaseButton" &&
        r.web.components.at(-1).via==="vnode.el","Production, propriétaire du nœud rendu",r.web.components);
      pass(!r.web.components.some(c=>c.definition) && !r.web.usage && r.web.css.fontWeight==="600",
        "Production sans fichier inventé",r.web.components);
      if (!fromClient) {
        const root=$("#app"), tree=root._vnode;
        try {
          root._vnode=null;
          const stripped=point(icon).web;
          pass(!stripped.components && !stripped.usage && stripped.dom?.label==="Publier" && stripped.css.fontWeight==="600",
            "Sans arbre exposé, DOM et CSS conservés");
        } finally { root._vnode=tree; }
      }
    }
    const nested=point($('[data-testid="preview"] path'));
    pass(nested.web?.dom?.selector==='[data-testid="preview"]' && nested.web.dom.leaf==="path","Icône dans un slot",nested);
    pass(nested.web?.slot==="icon" && !r.web.slot,"Slot Vue nommé et contenu de repli distinct",nested.web);
    if (dev) {
      pass(nested.web?.usage?.line===10 && nested.web?.components?.at(-1)?.name==="BaseButton",
        "Propriétaire du bouton conservé dans le slot",[nested.web?.components,nested.web?.usage]);
      pass(nested.web?.leafComponent?.definition?.file==="components/CheckGlyph.vue",
        "Composant de l’icône séparé",nested.web?.leafComponent);
    } else {
      pass(nested.web?.components?.at(-1)?.name==="BaseButton" &&
        nested.web?.leafComponent?.name==="CheckGlyph" && !nested.web?.leafComponent?.definition,
        "Production, propriétaires distincts du bouton et du slot",nested.web?.leafComponent);
    }
    if (fromClient) return JSON.stringify({tests,result:r,nested});
    const diagnostic=opts=>JSON.parse(inspect(request(innerWidth/2,innerHeight/2,{diagnostic:true,...opts})));
    const traceButton=document.createElement("button");
    traceButton.style.cssText="position:fixed;top:40%;left:44%;z-index:100";
    traceButton.textContent="Enregistrer";
    document.body.appendChild(traceButton);
    try {
      const owner={type:{__name:"CalendarToolbar",__file:"domains/calendar/components/CalendarToolbar.vue"}};
      const control={type:{__name:"CalendarButton",__file:"components/CalendarButton.vue"},parent:owner};
      const vnode={__v_isVNode:true,el:traceButton,ctx:owner,props:{}};
      control.vnode=vnode;
      traceButton.__vueParentComponent=control;
      traceButton.__vnode={__v_isVNode:true,el:traceButton,type:"button",props:{}};
      const store=new WeakMap();
      let touched=0;
      Object.defineProperty(store,"get",{get(){ touched++; throw Error("getter"); }});
      window.__vue_tracer__={hasData:true,vnodeToPos:store};
      store.set(traceButton.__vnode.props,["components/CalendarButton.vue",3,5]);
      store.set(vnode.props,["domains/calendar/components/CalendarToolbar.vue",47,10]);
      vnode.props["data-v-inspector"]="components/DifferentParent.vue:22:6";
      const trace=point(traceButton).web;
      pass(trace.template?.line===3 && trace.usage?.via==="vue-tracer" &&
        trace.usage.file==="domains/calendar/components/CalendarToolbar.vue" && trace.usage.line===47 &&
        trace.usage.column===10 && !touched,"Trace Vue et appel vérifié séparément",trace);
      traceButton.setAttribute("data-sentry-source-file","OtherPanel.tsx");
      traceButton.setAttribute("data-sentry-component","OtherPanel");
      delete traceButton.__vueParentComponent;
      pass(point(traceButton).web.template?.via==="vue-tracer" && !point(traceButton).web.components,
        "Une position Vue Tracer exacte prime sur une annotation d’un autre framework");
      traceButton.__vnode.type="span";
      traceButton.setAttribute("data-v-inspector","components/Somewhere.vue:3:4");
      pass(!point(traceButton).web.framework,"Annotations contradictoires sans preuve directe");
      traceButton.__vnode.type="button";traceButton.__vueParentComponent=control;
      for (const key of ["data-sentry-source-file","data-sentry-component","data-v-inspector"])
        traceButton.removeAttribute(key);
      store.set(vnode.props,["components/Other.vue",47,10]);
      pass(!point(traceButton).web.usage,"Aucun appel déduit d'un autre propriétaire");
      vnode.props["data-v-inspector"]="domains/calendar/components/CalendarToolbar.vue:42:5";
      pass(point(traceButton).web.usage?.via==="vnode-inspector","Attribut de l’appel vérifié si la trace ne correspond pas");
      control.isUnmounted=true;
      const stale=point(traceButton).web;
      pass(!stale.components && !stale.usage && !stale.template,"Instance démontée écartée sur le nœud");
      control.isUnmounted=false;
      const original=control.type;
      control.type={};
      pass(!point(traceButton).web.components && point(traceButton).web.template?.line===3,
        "Pas de promotion du parent d’une cible anonyme malgré sa position connue");
      control.type=original;
      traceButton.__vnode.el=first;
      pass(!point(traceButton).web.components && !point(traceButton).web.template,"VNode associé à un autre élément ignoré");
      traceButton.__vnode.el=traceButton;
      store.set(traceButton.__vnode.props,["node_modules/ui/components/Panel.vue",14,3]);
      pass(!point(traceButton).web.template,"Dépendance du traceur exclue");
      Object.defineProperty(window.__vue_tracer__,"vnodeToPos",{get(){ touched++; throw Error("getter"); }});
      pass(!point(traceButton).web.template && !touched,"Aucun getter du traceur appelé");
    } finally {delete window.__vue_tracer__; traceButton.remove();}
    // A teleported control can be many library wrappers away from the
    // component which supplied the slot. Keep both identities distinct.
    const action=document.createElement("button");
    action.style.cssText="position:fixed;top:40%;left:44%;z-index:100";
    action.textContent="Confirmer";
    document.body.appendChild(action);
    try {
      const root={}, page={type:{__name:"OrderForm",__file:"/Users/demo/checkout/client/workbench/cards/OrderForm.vue"},
        root,isMounted:true};
      let outer=page;
      for (let i=0;i<30;i++) outer={type:{name:"Layer"+i},root,parent:outer,isMounted:true};
      const control={type:{name:"ActionButton"},root,parent:outer,isMounted:true,vnode:{ctx:page}};
      const host=action.__vueParentComponent={type:{name:"Primitive"},root,parent:control,isMounted:true,vnode:{ctx:control}};
      const node=action.__vnode={__v_isVNode:true,type:"button",el:action,ctx:host};
      const deep=point(action).web;
      pass(deep.components?.length===8 && deep.components.at(-1).name==="Primitive" &&
        deep.components.at(-2).name==="ActionButton" && deep.components[0].via==="vnode.ctx" &&
        deep.components[0].definition?.file==="client/workbench/cards/OrderForm.vue" && !deep.usage,
        "Bouton imbriqué, appelant conservé sans ligne supposée",deep.components);
      host.type={name:"BaseTransition"};host.subTree=node;node.ctx=page;
      const transition=point(action).web;
      pass(transition.components?.at(-1)?.name==="OrderForm" && transition.components.at(-1).via==="vnode.ctx" &&
        !transition.usage,"Slot d’une transition relié à son auteur exact",transition.components);
      node.ctx={...page};
      pass(!point(action).web.components,"Contexte extérieur à la chaîne de parents écarté");
      node.ctx=page;page.root={};
      pass(!point(action).web.components,"Transition d’une autre application écartée");
      page.root=root;page.isDeactivated=true;
      pass(!point(action).web.components,"Auteur désactivé écarté");
    } finally { action.remove(); }
    const cover=document.createElement("div");
    cover.style="position:fixed;top:45%;left:45%;width:10%;height:10%;z-index:101;background:white";
    cover.textContent="Étiquette non exportée";document.body.appendChild(cover);
    const nearby=diagnostic();
    pass(nearby.diagnostic?.vue==="nearby" && nearby.diagnostic.dom, "Diagnostic au-delà du centre",nearby);
    pass(!point(cover).web?.components, "Aucun composant voisin sur un repère");
    pass(!nearby.web && Object.keys(nearby.diagnostic).sort().join(",")==="dom,vue" &&
      !JSON.stringify(nearby).includes("Étiquette") && !JSON.stringify(nearby).includes("FormEditor"),
      "Diagnostic limité à des statuts");
    pass(diagnostic({origin:"https://other.invalid"}).reason==="targetChanged","Diagnostic limité au site autorisé");
    cover.setAttribute("data-foxpin-private","true");
    pass(diagnostic().reason==="sensitive","Diagnostic protégé");
    cover.removeAttribute("data-foxpin-private");
    cover.style.cssText="position:fixed;inset:0;z-index:101;background:white";
    pass(diagnostic().diagnostic?.vue==="unseen","Aucune déduction depuis un autre élément");
    // Like Chrome's isolated Apple Event context, these real DOM nodes expose
    // Vite attributes, but no Vue objects or app state.
    const panel=document.createElement("section"), styles=[];
    panel.style.cssText="position:absolute;left:50%;top:50%;transform:translate(-50%,-50%)";
    panel.innerHTML='<button data-v-aabbcc01 aria-label="Valider"><span data-v-aabbcc02></span></button>';
    panel.setAttribute("data-v-aabbcc03","");
    const button=panel.firstElementChild, glyph=button.firstElementChild;
    button.style.cssText="display:block;width:120px;height:48px;position:relative";
    glyph.style.cssText="position:absolute;inset:0";
    cover.appendChild(panel);
    function vite(file,query,container=document.head) {
      const style=document.createElement("style");
      style.setAttribute("data-vite-dev-id","/Users/fixture/Checkout/"+file+"?"+query);
      style.textContent="/* private-style-body */";
      container.appendChild(style);styles.push(style);
      return style;
    }
    const scoped=(id,index=0)=>"vue&type=style&index="+index+"&scoped="+id+"&lang.css";
    try {
      vite("app/components/Unrelated.vue",scoped("aabbcc04"));
      vite("app/components/Script.vue","vue&type=script&scoped=aabbcc01");
      vite("app/components/Other.vue","type=style&scoped=aabbcc01");
      vite("app/components/Repeated.vue",scoped("aabbcc01")+"&scoped=aabbcc02");
      vite("app/components/Body.vue",scoped("aabbcc01"),cover);
      vite("app/components/App.css",scoped("aabbcc01"));
      pass(!point(glyph).web?.vueStyles && diagnostic().diagnostic?.vue==="unseen",
        "Seul un identifiant scoped exact d’un module de style Vue dans head est recevable");
      for (const [query,name] of [
        ["vue&type=style&type=script&scoped=aabbcc01","Types de module contradictoires ignorés"],
        ["vue=false&type=style&scoped=aabbcc01","Marqueur Vue désactivé ignoré"]
      ]) {
        const invalid=vite("app/components/Invalid.vue",query);
        pass(!point(glyph).web?.vueStyles && diagnostic().diagnostic?.vue==="unseen",name);
        invalid.remove();
      }
      const file="app/components/controls/ActionButton.vue";
      vite(file,scoped("aabbcc01"));
      vite(file,scoped("aabbcc01",1));
      button.setAttribute("data-v-aabbcc01","forged");
      pass(!point(glyph).web?.vueStyles,"Un attribut de portée avec valeur n’est pas une preuve");
      button.setAttribute("data-v-aabbcc01","");
      vite("app/components/CheckGlyph.vue",scoped("aabbcc02"));
      vite("app/pages/Editor.vue",scoped("aabbcc03"));
      const styled=point(glyph).web;
      pass(styled?.dom?.tag==="button" && styled.dom.leaf==="span" &&
        JSON.stringify(styled.vueStyles)===JSON.stringify([
          {file,relation:"element"},{file:"app/components/CheckGlyph.vue",relation:"leaf"},
          {file:"app/pages/Editor.vue",relation:"ancestor"}
        ]),"Styles distincts de la cible, de l’icône et du parent, sans doublon",styled?.vueStyles);
      pass(!styled.components && !styled.leafComponent && !styled.usage && !styled.template &&
        !/Users|Checkout|private-style-body|scoped=|aabbcc|definition|"line"/.test(JSON.stringify(styled)),
        "Aucune instance, ligne, définition, portée ou donnée privée déduite des styles");
      const status=diagnostic();
      pass(status.version===1 && status.nonce===id && status.diagnostic?.vue==="styles" &&
        status.diagnostic.vueStyle==="element" && status.diagnostic.dom && !status.web &&
        !/\.vue|Valider|Checkout|aabbcc/.test(JSON.stringify(status)),"Diagnostic de styles sans contenu",status);
      button.removeAttribute("data-v-aabbcc01");
      pass(diagnostic().diagnostic.vueStyle==="leaf","Le style de l’icône ne devient pas celui du bouton");
      glyph.removeAttribute("data-v-aabbcc02");
      const wrapperOnly=diagnostic().diagnostic;
      pass(wrapperOnly.vue==="styles" && wrapperOnly.vueStyle==="ancestor" && !point(glyph).web.components,
        "Seul un parent expose un style, aucun composant confirmé");
      glyph.setAttribute("data-v-aabbcc02","");
      button.setAttribute("data-v-aabbcc01","");
      glyph.__vueParentComponent={type:{__name:"CheckGlyph"}};
      const glyphOnly=point(glyph).web;
      pass(glyphOnly.leafComponent?.name==="CheckGlyph" && !glyphOnly.components &&
        diagnostic().diagnostic.vue==="styles","Le composant de l’icône ne confirme pas celui du bouton");
      panel.setAttribute("data-v-inspector","app/pages/Editor.vue:11:2");
      const withParent=point(glyph).web, parentStatus=diagnostic();
      pass(withParent.leafComponent?.name==="CheckGlyph" && withParent.ancestorAnnotation?.depth===1 &&
        withParent.ancestorAnnotation.source.file==="app/pages/Editor.vue" && withParent.ancestorAnnotation.source.line===11 &&
        !withParent.components && !withParent.template && !withParent.usage &&
        parentStatus.diagnostic?.vue==="template" && !/Editor|CheckGlyph|Valider|\.vue/.test(JSON.stringify(parentStatus)),
        "Le composant de l’icône ne masque pas le template du parent et n’identifie pas le bouton");
      button.setAttribute("data-v-inspector",file+":7:2");
      const direct=point(glyph).web;
      pass(direct.template?.file===file && direct.template.line===7 && !direct.ancestorAnnotation &&
        direct.leafComponent?.name==="CheckGlyph" && !direct.components && !direct.usage,
        "Le template propre au bouton reste prioritaire sur celui du parent");
      button.removeAttribute("data-v-inspector");
      panel.setAttribute("data-foxpin-private","");
      pass(point(glyph).reason==="sensitive" && diagnostic().reason==="sensitive",
        "L’annotation du parent et l’icône restent protégées en zone privée");
      panel.removeAttribute("data-foxpin-private");
      panel.removeAttribute("data-v-inspector");
      delete glyph.__vueParentComponent;
      // The final sample must still be considered when the center already
      // provides a style, a source position, or a component of the same kind.
      const last=document.createElement("button");
      last.style.cssText="position:absolute;left:85%;top:50%;transform:translate(-50%,-50%);width:80px;height:40px";
      cover.appendChild(last);
      try {
        last.setAttribute("data-v-inspector","components/OtherAction.vue:12:8");
        const preferred=diagnostic().diagnostic;
        pass(preferred?.vue==="nearbyTemplate" && !preferred.vueStyle && !point(glyph).web.template,
          "Template ailleurs préféré au style central sans modifier le clic");
        last.removeAttribute("data-v-inspector");
        last.__vnode={__v_isVNode:true,el:last,type:"button",props:{}};
        const trace=new WeakMap([[last.__vnode.props,["components/OtherAction.vue",17,5]]]);
        window.__vue_tracer__={hasData:true,vnodeToPos:trace};
        pass(diagnostic().diagnostic?.vue==="nearbyTracer" && point(last).web.template?.via==="vue-tracer" &&
          !point(glyph).web.template,"Trace Vue voisine distincte du style central");
        last.__vueParentComponent={type:{__name:"OtherAction"}};
        pass(diagnostic().diagnostic?.vue==="nearby" && !point(glyph).web.components,
          "Composant du dernier point préféré au style central");
        button.setAttribute("data-v-inspector","app/components/controls/ActionButton.vue:7:2");
        const richer=diagnostic(), clicked=point(glyph).web;
        pass(richer.diagnostic?.vue==="nearby" && !/OtherAction|ActionButton|Valider|\.vue/.test(JSON.stringify(richer)) &&
          clicked.template?.line===7 && !clicked.components && !clicked.usage,
          "Composant ailleurs préféré au template central, repère limité à son template");
        last.setAttribute("data-foxpin-private","true");
        pass(diagnostic().diagnostic?.vue==="template" && point(last).reason==="sensitive",
          "Une preuve supérieure dans une zone privée reste ignorée");
        last.removeAttribute("data-foxpin-private");
        button.__vueParentComponent={type:{__name:"ActionButton"}};
        pass(diagnostic().diagnostic?.vue==="center" && point(last).web.components.at(-1).name==="OtherAction",
          "À niveau égal priorité au centre, chaque geste garde son composant");
      } finally {
        delete button.__vueParentComponent;
        button.removeAttribute("data-v-inspector");
        delete window.__vue_tracer__;
        last.remove();
      }
      for (const [hash,name] of [["aabbcc05","Container"],["aabbcc06","Actions"]]) {
        const wrapper=document.createElement("div");
        wrapper.setAttribute("data-v-"+hash,"");
        button.replaceWith(wrapper);wrapper.appendChild(button);
        vite("app/components/"+name+".vue",scoped(hash));
      }
      const bounded=point(glyph).web?.vueStyles;
      pass(bounded?.length===4 && bounded[2].file==="app/components/Actions.vue" &&
        bounded[3].file==="app/pages/Editor.vue" && bounded[3].relation==="ancestor",
        "Quatre styles au maximum, le parent proche et la page restent visibles",bounded);
      panel.replaceChildren(button);
      panel.style.left="25%";panel.style.top="25%";
      pass(diagnostic().diagnostic?.vue==="nearbyStyles" && !point(cover).web?.vueStyles,
        "Styles voisins signalés uniquement au diagnostic");
      const neighbor=document.createElement("button");
      neighbor.style.cssText="position:absolute;left:75%;top:25%;transform:translate(-50%,-50%);width:80px;height:40px";
      cover.appendChild(neighbor);
      try {
        neighbor.__vueParentComponent={type:{__name:"Transition"}};
        pass(document.elementFromPoint(innerWidth*.75,innerHeight*.25)===neighbor &&
          diagnostic().diagnostic?.vue==="nearbyStyles",
          "Une instance Vue sans nom exploitable ne masque pas un style voisin déjà détecté");
        neighbor.__vueParentComponent={type:{__name:"VisibleButton"}};
        pass(diagnostic().diagnostic?.vue==="nearby" && !point(cover).web?.components,
          "Un nom vérifié peut préciser le diagnostic sans être attribué au centre");
      } finally { neighbor.remove(); }
      panel.setAttribute("data-foxpin-private","true");
      pass(diagnostic().diagnostic?.vue==="unseen" && point(glyph).reason==="sensitive",
        "Aucune preuve issue d’une zone protégée");
      panel.removeAttribute("data-foxpin-private");
      vite("app/components/Conflicting.vue",scoped("aabbcc01"));
      vite(file,scoped("aabbcc01",2));
      const conflict=point(glyph).web;
      pass(conflict.vueStyles?.map(s=>s.relation).join(",")==="leaf,ancestor" && !conflict.components,
        "Une collision reste ambiguë, les autres portées sont conservées",conflict.vueStyles);
    } finally { panel.remove();for (const style of styles) style.remove(); }
    cover.setAttribute("data-v-inspector","components/Header.vue:15:4");
    pass(diagnostic().diagnostic?.vue==="template","Template sans nom de composant");
    cover.removeAttribute("data-v-inspector");
    const guardMount={version:"3.5.0",_container:cover};
    cover.__vue_app__=guardMount;
    pass(diagnostic().diagnostic?.vue==="runtime","Racine Vue sans noms");
    const cycleNode={__v_isVNode:true,el:cover,shapeFlag:16,type:Symbol("fragment")};
    cycleNode.children=[cycleNode];
    cover._vnode=cycleNode;
    pass(diagnostic().diagnostic?.vue==="runtime","Arbre de rendu cyclique ignoré");
    let getterCount=0;
    Object.defineProperty(cover,"_vnode",{configurable:true,get(){getterCount++;throw Error("Getter called")}});
    pass(diagnostic().diagnostic?.vue==="runtime" && getterCount===0,"Aucun getter du composant évalué");
    delete cover.__vue_app__;delete cover._vnode;
    cover.__vueParentComponent={type:{__name:"VisibleButton"}};
    pass(diagnostic().diagnostic?.vue==="center","Composant central reconnu");
    const child=document.createElement("button");
    child.textContent="Détail";
    child.style.cssText="position:absolute;left:40%;top:40%";
    cover.appendChild(child);
    cover.__vueParentComponent={type:{__name:"Wrapper",__file:"components/Wrapper.vue"}};
    cover.setAttribute("data-v-inspector","components/Wrapper.vue:13:4");
    const enclosed=point(child).web;
    pass(enclosed.dom.label==="Détail" && !enclosed.components && !enclosed.usage && !enclosed.template &&
      enclosed.ancestorAnnotation?.depth===1 && enclosed.ancestorAnnotation.source.file==="components/Wrapper.vue",
      "La définition Vue du parent n’est pas attribuée à l’enfant",enclosed);
    cover.remove();
    const rect=$("#destination").getBoundingClientRect();
    const area=point($("#destination"),{region:{x:rect.left/innerWidth,y:rect.top/innerHeight,width:rect.width/innerWidth,height:rect.height/innerHeight}});
    pass(Math.abs(area.web?.regionCssPx?.width-284)<0.001 && !area.web.dom,"Zone indépendante",area);
    const shadow=point($("#shadow").shadowRoot.querySelector("button"));
    pass(shadow.web?.dom?.label==="Ombre" && shadow.web.dom.scope.length===1,"Shadow root ouvert",shadow);
    pass(!shadow.web.dom.nodePath,"Aucun chemin global depuis le shadow root");
    const iframe=$("#frame"), frame=iframe.getBoundingClientRect();
    const framed=JSON.parse(inspect(request(frame.left+18,frame.top+18)));
    pass(framed.web?.dom?.label==="Détail" && framed.web.dom.rectCssPx.x>=frame.left,"Coordonnées iframe",framed);
    pass(!framed.web.dom.nodePath,"Aucun chemin global depuis une iframe");
    const inside=iframe.contentDocument.getElementById("inside");
    const frameHit=()=>JSON.parse(inspect(request(frame.left+18,frame.top+18))).web;
    inside.setAttribute("data-v-bb00aa11","");
    const outsideStyle=vite("app/components/Outer.vue",scoped("bb00aa11"));
    pass(!frameHit().vueStyles,"Un module du document parent ne justifie aucun style dans le cadre");
    const insideStyle=vite("app/components/Inner.vue",scoped("bb00aa11"),iframe.contentDocument.head);
    const framedStyles=frameHit().vueStyles;
    pass(framedStyles?.length===1 && framedStyles[0].file==="app/components/Inner.vue",
      "Identifiants scoped locaux à chaque document",framedStyles);
    inside.removeAttribute("data-v-bb00aa11");insideStyle.remove();outsideStyle.remove();
    const isolated=point($("#isolated"));
    pass(isolated.reason==="crossOrigin" && isolated.web?.dom?.tag==="iframe","Iframe isolée",isolated);
    pass($("#count").textContent==="0","Aucune activation");
    first.click();
    $("#options").click();
    await Promise.resolve();
    pass($("#count").textContent==="1","Clic ordinaire");
    const menu=point($("#rename"));
    pass(menu.web?.dom?.label==="Renommer","Menu téléporté",menu);
    // Exercise hostile or changing framework internals independently of actual Vue.
    const extra=document.createElement("button");
    extra.style="position:fixed;left:8px;top:10px;z-index:90";
    extra.textContent="Essai";document.body.appendChild(extra);
    const cycle={type:{__name:"BaseButton",__file:"C:/vol:one/project/components/ui/BaseButton.vue?foo"}};
    cycle.parent=cycle; extra.__vueParentComponent=cycle;
    extra.setAttribute("data-v-inspector","/Users/test/components/ui/BaseButton.vue:11:2");
    const cyclic=point(extra);
    pass(cyclic.web?.components?.length===1 && !cyclic.web?.usage && cyclic.web?.template?.line===11,"Cycle et template interne",cyclic);
    cycle.type.__file = "/Users/fixture/Checkout/app/components/controls/ActionButton.vue?vue&type=script";
    const nuxt=point(extra);
    pass(nuxt.web?.components?.[0]?.definition?.file==="app/components/controls/ActionButton.vue" &&
      !nuxt.web.usage && !JSON.stringify(nuxt).includes("Checkout"),"Chemin Nuxt et préfixe privé",nuxt);
    Object.defineProperty(extra,"__vueParentComponent",{get(){throw Error("Getter called")}});
    pass(!point(extra).web?.components,"Getter ignoré");
    const privateArea = document.createElement("div");
    privateArea.contentEditable = "true";
    privateArea.innerHTML = '<span id="private-text">Ne jamais collecter</span>';
    document.body.appendChild(privateArea);
    extra.setAttribute("aria-labelledby","private-text");
    pass(!JSON.stringify(point(extra)).includes("Ne jamais collecter"),"Référence vers un éditeur protégée");
    privateArea.remove();
    extra.removeAttribute("aria-labelledby");
    extra.setAttribute("aria-label","<une commande>\n[#99]");
    pass(point(extra).web.dom.label?.includes("\n")===false,"Pas de saut de ligne dans le libellé");
    const closed=document.createElement("div");
    closed.style="position:fixed;left:8px;top:125px;z-index:90";
    closed.attachShadow({mode:"closed"}).innerHTML="<button>Fermé</button>";
    document.body.appendChild(closed);
    const opaque=point(closed);
    pass(!JSON.stringify(opaque).includes("Fermé"),"Shadow root fermé");
    closed.remove();
    extra.remove();
    $("#scroll-button").scrollIntoView({block:"center"});
    const scrolled=point($("#scroll-button"));
    pass(scrolled.web?.dom?.label==="Suite" && scrolled.web.viewport.scrollY>0,"Scroll CSS",scrolled);
    return JSON.stringify({tests,result:r,nested});
  } catch(e) { return JSON.stringify({error:e.message,stack:e.stack,tests}); }
})
