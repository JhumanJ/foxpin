((inspect,dev) => {
  const tests=[];
  function pass(value,title) {
    if (!value) throw Error(title);
    tests.push(title);
  }
  const policy=document.createElement("meta");
  policy.httpEquiv="Content-Security-Policy";
  policy.content="script-src 'none'";
  document.head.appendChild(policy);
  const target=document.getElementById("options"), focus=document.activeElement;
  const observer=new MutationObserver(()=>{});
  observer.observe(document,{subtree:true,attributes:true,childList:true,characterData:true});
  const read=(opts={})=>JSON.parse(inspect({
    origin:location.origin,path:location.pathname,nonce:"probe",u:.5,v:.5,...opts
  }));
  try {
    const observed=read().web, button=observed?.components?.at(-1);
    pass(button?.name==="PublishActions" && button.via==="vueDevTools" &&
      observed.components.map(c=>c.name).join("/")==="FormEditor/PublishActions" &&
      observed.template?.via==="vue-tracer" && observed.template.line===14 && !observed.usage &&
      (dev ? button.definition?.file==="components/PublishActions.vue" : !button.definition),
      "Composant et trace du bouton exact sous CSP");
    const report=read({diagnostic:true});
    pass(report.diagnostic?.vue==="devtools" && !report.web &&
      !/PublishActions|FormEditor|\.vue/.test(JSON.stringify(report)),"Diagnostic sans contenu");
    pass(dev ? observed.nuxt?.via==="nuxt-devtools" && observed.nuxt.kind==="page" &&
      observed.nuxt.source.file==="pages/FormEditor.vue" && report.diagnostic?.nuxt==="devtools" :
      observed.nuxt?.via==="template" && observed.nuxt.source.line===14 && report.diagnostic?.nuxt==="template","Nuxt DevTools ou position du template vérifiée");
    pass(!observer.takeRecords().length && document.activeElement===focus,"Aucune mutation ni déplacement du focus");
    target.setAttribute("data-foxpin-private","true");
    pass(read().reason==="sensitive" && read({diagnostic:true}).reason==="sensitive","Cible privée");
    target.removeAttribute("data-foxpin-private");
    return JSON.stringify({tests});
  } catch(e) { return JSON.stringify({error:e.message,stack:e.stack,tests}); }
  finally { observer.disconnect(); }
})
