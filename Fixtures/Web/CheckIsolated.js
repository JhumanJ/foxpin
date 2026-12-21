(inspect => {
  const tests=[];
  function pass(value,title) {
    if (!value) throw Error(title);
    tests.push(title);
  }
  const $=sel=>document.querySelector(sel);
  function point(el) {
    const b=el.getBoundingClientRect();
    const req={origin:location.origin,path:location.pathname,nonce:"77777777-7777-4777-8777-777777777777",
      u:(b.left+b.width/2)/innerWidth,v:(b.top+b.height/2)/innerHeight};
    return JSON.parse(inspect(req));
  }
  try {
    const first=$("td p"), second=$("td span");
    pass(!window.mountTable && !Object.getOwnPropertyNames(first).some(k=>k.startsWith("__reactFiber")),
      "Contexte JavaScript isolé");
    const a=point(first).web, b=point(second).web;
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
    return JSON.stringify({tests});
  } catch(e) { return JSON.stringify({error:e.message,stack:e.stack,tests}); }
})
