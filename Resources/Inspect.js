// Called once, with a JSON-encoded argument, in the identified Chrome tab.
// Coordinates are top-level CSS pixels. Only the optional framework reader touches the DOM,
// briefly adding a script to the authorized document head, never to the hit element.
(function inspect(request) {
  "use strict";
  const { origin, path, nonce, u, v, region } = request;
  const reply = (body) => {
    const encode = (value) => JSON.stringify({ version: 1, nonce, ...value });
    const text = encode(body);
    return new TextEncoder().encode(text).length <= 32768
      ? text : encode({ reason: "invalidResponse" });
  };
  if (location.origin !== origin || location.pathname !== path ||
      !/^https?:\/\//.test(origin) || window !== window.top) return reply({reason: "targetChanged"});
  if (request.since && performance.timeOrigin > request.since + 30) return reply({reason: "targetChanged"});
  const vv = window.visualViewport;
  const viewport = { width: innerWidth, height: innerHeight, scrollX, scrollY,
    devicePixelRatio, scale: vv?.scale ?? 1 };
  const fraction = (n) => Number.isFinite(n) && n >= 0 && n < 1;
  if (!fraction(u) || !fraction(v) || !innerWidth || !innerHeight ||
      (vv && (Math.abs(vv.scale - 1) > 0.01 || Math.abs(vv.offsetLeft) > 1 || Math.abs(vv.offsetTop) > 1))) {
    return reply({reason: "uncertainGeometry"});
  }
  // An editable target is deliberately opaque. Never read a field's value or a parent form's text.
  const protectedSelector = 'input,textarea,select,option,[contenteditable]:not([contenteditable="false"]),[role="textbox"],[role="combobox"],[data-foxpin-private]';
  const interactive = 'button,a[href],summary,label,[role="button"],[role="link"],[role="tab"],[role="menuitem"],[role="switch"],[role="checkbox"],[role="radio"]';
  const {safe,caption,tag,stable,own,sensitiveName,source,mountOf,instanceOf,nuxtEvidence,vue,
    reactMount,reactPath,react,reactLabel}=createRendererReader();
  function visible(el, forText = true) {
    if (!el || el.hidden || (forText && el.closest('[aria-hidden="true"],[hidden]'))) return false;
    if (typeof el.checkVisibility === "function" &&
        !el.checkVisibility({checkOpacity:true,checkVisibilityCSS:true})) return false;
    const css = el.ownerDocument.defaultView.getComputedStyle(el);
    return css.display !== "none" && css.visibility === "visible" && Number(css.opacity) > 0 && !!el.getClientRects().length;
  }
  function plain(el) {
    if (!visible(el) || el.closest(protectedSelector) || el.isContentEditable) return;
    let budget = 32;
    const chunks = [];
    function walk(node, depth) {
      if (depth > 4 || budget <= 0) return;
      for (let child = node.firstChild; child && --budget >= 0; child = child.nextSibling) {
        if (child.nodeType === 3 && child.data.length < 180) chunks.push(child.data);
        if (child.nodeType === 1 && !child.matches(protectedSelector+",script,style,svg,[hidden]") && visible(child)) walk(child,depth+1);
      }
    }
    walk(el,0);
    return safe(chunks.join(" "));
  }
  function reference(el,id) {
    if (!stableID(id)) return;
    const root=el.getRootNode();
    const linked=root.getElementById(id);
    if (linked && !linked.closest(protectedSelector) &&
        root.querySelectorAll("#"+CSS.escape(id)).length===1) return linked;
  }
  const dataColumn=/\b(identifiant|iban|swift|bic|isin|numéro|compte|téléphone|mot de passe|token|password|account|adresse|e-?mail|courriel)\b/i;
  // Restrict indirect reads to short, visible, non-editable captions.
  function titleText(el) {
    if (!el || el.matches("body,main,form,table,tbody,tr,td,output") ||
        el.closest("td,output,"+protectedSelector) || el.querySelector(protectedSelector+",output,form,table")) return;
    const header=el.closest("th");
    if (header?.matches("tbody > tr > th") && dataColumn.test(columnTitle(header)||"")) return;
    return caption(plain(el));
  }
  function labelled(el) {
    const ids=safe(el.getAttribute("aria-labelledby"));
    if (!ids) return;
    const parts=ids.split(" ");
    if (parts.length>3) return;
    const labels=parts.map(id=>titleText(reference(el,id)));
    if (labels.every(Boolean)) return caption(labels.join(" "),120);
  }
  function labelOf(el) {
    const aria = caption(el.getAttribute("aria-label"),120);
    if (aria) return {label:aria,labelSource:"aria-label"};
    const label=labelled(el);
    if (label) return {label,labelSource:"aria-labelledby"};
    // A clickable row's text would include every data cell. Its own accessible
    // label can be useful, but never aggregate its children into a label.
    if (el.matches('tr,[role="row"]')) return {};
    if (el.matches("button,a,summary,label,span,p,h1,h2,h3,h4,h5,h6,li,th,td,[role]")) {
      const text = caption(plain(el),120);
      if (text) return {label:text,labelSource:"text"};
    }
    for (const attr of ["alt","title"]) {
      const label = caption(el.getAttribute(attr),120);
      if (label) return {label,labelSource:attr};
    }
    return {};
  }
  const semantic = (leaf) => {
    let candidate = leaf;
    for (let i=0; candidate && i<7; i++,candidate=candidate.parentElement) {
      if (candidate.matches(interactive)) return candidate;
    }
    return leaf;
  };
  const role = el => safe(el.getAttribute("role"),40) || ({button:"button",a:"link",img:"img",summary:"button"})[tag(el)] || tag(el);
  // Keep the generic secret filter intact. The only exception is a complete,
  // word-based action ID on its own test attribute, never a caption or prefix.
  // Keep in sync with ContextEvidence.swift.
  function longTestID(value) {
    if (typeof value !== "string" || value.length<35 || value.length>80 ||
        !/^[a-z]{2,14}(?:-[a-z]{2,14}){3,8}$/.test(value) ||
        /token|secret|password|bearer|session|credential|cookie|authorization|apikey|private|accesskey|authkey|[a-f]{9}/.test(value) ||
        /(?:^|-)(?:api|key|auth|sk|ghp|otp|jwt|radix|headlessui|reka)(?:-|$)/.test(value)) return false;
    return /-(?:button|link|tab|toggle|menu|dialog|panel|list|item|input|label|filter|table|cell|header|footer|form|card|toolbar|section|page)$/.test(value) &&
      /(?:^|-)(?:add|create|edit|open|close|update|delete|remove|submit|cancel|save|select|toggle|view|show|hide|export|import|search|filter|sort|previous|next|back|new|manage|switch|confirm|copy|download|upload)-/.test(value);
  }
  const identifierNames=["data-testid","data-test","data-cy","data-qa","id"];
  const stableID=value=>stable(value) && !sensitiveName(value);
  function selectors(el,allowLabel=true) {
    const items = [];
    for (const name of identifierNames) {
      const s = el.getAttribute(name);
      if (name==="data-testid" && s?.length>=35) continue;
      if (stableID(s)) items.push(name==="id" ? "#"+CSS.escape(s) : '['+name+'="'+CSS.escape(s)+'"]');
    }
    const label = allowLabel && caption(el.getAttribute("aria-label"),65);
    if (label && /^[\p{L}\d _.-]+$/u.test(label)) items.push(tag(el)+'[aria-label="'+label+'"]');
    if (stable(el.getAttribute("role"))) items.push('[role="'+CSS.escape(el.getAttribute("role"))+'"]');
    return items;
  }
  // Counts describe the literal attribute, independent of the chosen selector.
  // An ID can be repeated even when its combination with a parent is unique.
  // Never compare across iframe documents or shadow roots.
  function attributeMatches(el,key,value) {
    try {
      const list=el.getRootNode().querySelectorAll('['+key+'="'+CSS.escape(value)+'"]');
      if (list.length>0 && list.length<=8192 && (list.length!==1 || list[0]===el)) return list.length;
    } catch { /* Optional evidence. */ }
  }
  function locate(el,allowLabel,attributes) {
    const root = el.getRootNode(), options = [...selectors(el,allowLabel),tag(el)];
    const matches={}, checked=new Map();
    if (allowLabel && attributes) {
      for (const key of identifierNames) {
        const value=attributes[key];
        if (!value) continue;
        const count=attributeMatches(el,key,value);
        if (count) {
          matches[key]=count;
          checked.set('['+key+'="'+CSS.escape(value)+'"]', count===1);
        }
      }
    }
    function unique(s) {
      if (checked.has(s)) return checked.get(s);
      if (s.length > 240) return false;
      try {
        const found = root.querySelectorAll(s);
        return found.length === 1 && found[0] === el;
      } catch { return false; }
    }
    const result=(selector,unique)=>({selector,unique,identifierMatches:Object.keys(matches).length ? matches : undefined});
    const testID = el.getAttribute("data-testid");
    if (allowLabel && longTestID(testID)) {
      const selector = '[data-testid="'+testID+'"]';
      if (unique(selector)) return result(selector,true);
    }
    for (const option of options) if (unique(option)) return result(option,true);
    let parent = el.parentElement;
    for (let depth=0; allowLabel && parent && depth<4; depth++,parent=parent.parentElement) {
      for (const base of selectors(parent).slice(0,2)) {
        if (sensitiveName(base)) continue;
        for (const option of options.slice(0,3)) {
          const s = base+' '+option;
          if (unique(s)) return result(s,true);
        }
      }
    }
    return result(options[0],false);
  }
  // This factory is self-contained. Only its static source and the receiver
  // below may run in the page. No request values or page strings become code.
  function createRendererReader() {
    "use strict";
    const safe = (x, max = 120) => {
      if (typeof x !== "string" || x.length > max * 2 || /(?:https?:\/\/|file:|\/(?:Users|home)\/|[\w.-]+@[\w.-]+\.\w+|(?:password|bearer|cookie|secret|token|key)\s*[:= ]|[a-z0-9_-]{35,})/i.test(x)) return;
      const value = x.replace(/[\x00-\x1f\x7f-\x9f\u2028\u2029\u202a-\u202e\u2066-\u2069]/g, " ").trim().replace(/\s+/g," ");
      if (value && value.length <= max) return value;
    };
    // Never treat a bank reference, an account number or a long token as a caption.
    function caption(value,max=60) {
      const text=safe(value,max);
      if (!text || /(?:\d{5}|(?:\d[ .-]?){6}|\b[A-Z]{6}[A-Z\d]{2}(?:[A-Z\d]{3})?\b)/.test(text)) return;
      if (/\b(?:[a-z]{2}\d{2}(?:[ -]?[a-z\d]){8,}|[a-z]{2}[a-z\d]{9}\d)\b/i.test(text)) return;
      if (/[?&][\w-]+=|\b(?:sk-|ghp_|github_pat_)[\w-]+|\/(?:private|var|Volumes)\//i.test(text)) return;
      if (/(?:token|bearer|password|secret|api[-_]?key|cookie|authorization)\s*[:= ]/i.test(text)) return;
      return text;
    }
    const tag = el => el.localName.toLowerCase();
    const stable = s => caption(s,80) && /^[a-zA-Z_][\w.:-]{0,79}$/.test(s) && !/(?:\d{5}|[0-9a-f]{9}|^(?:radix-|headlessui-|reka-|v-\d|:r\d))/i.test(s);
    // Only own data descriptors. In particular do not enumerate a Vue proxy or evaluate computed props.
    function own(object,key) {
      if (!object || (typeof object !== "object" && typeof object !== "function")) return;
      try { return Object.getOwnPropertyDescriptor(object,key)?.value; } catch { return; }
    }
    const sensitiveName = name=>/token|secret|password|bearer|session|credential|cookie|authorization|private|(?:api|access|auth)[._-]?key/i.test(name);
    function source(value, via) {
      if (typeof value !== "string" || value.length > 1024 || value.includes("..")) return;
      const clean = value.replace(/\\/g,"/").split(/[?#]/)[0];
      const jsx = via === "react-host-jsx" || via === "react-owner-jsx" || via === "react-inspector" ||
        via==="data-tsd-source" || (via==="data-insp-path" && !clean.endsWith(".vue"));
      // Exclude dependencies and generated output before trimming absolute
      // paths. A package's components/ directory is not a Nuxt application.
      if (/(?:^|\/)(?:node_modules|\.next|\.nuxt|\.output|dist|build)\//i.test(clean)) return;
      const m = jsx ? clean.match(/^(.*\.[jt]sx?)$/) : clean.match(/^(.*\.vue)(?::(\d+)(?::(\d+))?)?$/i);
      if (!m) return;
      const pieces = m[1].replace(/^(?:[A-Za-z][A-Za-z0-9+.-]*:)?\/\/[^/]*/,"").split("/").filter(Boolean);
      let at = pieces.findLastIndex(p=>["pages","components","layouts","views","features","modules","widgets"].includes(p));
      if (at < 0) at = pieces.findLastIndex(p=>["app","src","ui","packages"].includes(p));
      if (at < 0 && !jsx) {
        // Vite can serve SFCs outside components/ (e.g. Storybook examples).
        // Retain a bounded application suffix, never an arbitrary path prefix.
        at=pieces.lastIndexOf("client");
        const rest=pieces.slice(at+1);
        if (at<0 || rest.length>8 || rest.some(p=>caption(p)!==p || sensitiveName(p) ||
            !/^[a-zA-Z_][a-zA-Z0-9._-]{0,59}$/.test(p) || /^(?:users|home|var|volumes)$|[a-f0-9]{9}/i.test(p))) return;
      }
      if (at < 0) return;
      // Keep a meaningful module prefix without including the machine or project root.
      const privateFolder = name=>/^(users|home|private|var|volumes)$/i.test(name||"");
      const feature=pieces[at-1];
      if (at>=2 && pieces[at]==="components" && ["domains","features","modules"].includes(pieces[at-2]) &&
          /^[A-Za-z][A-Za-z0-9_-]{0,33}$/.test(feature) && !privateFolder(feature) && !privateFolder(pieces[at-3]) &&
          caption(feature)===feature && !sensitiveName(feature) && !/^node_modules$|[0-9a-f]{9}|[a-z0-9]{20}/i.test(feature) &&
          (feature.length<16 || !/\d/.test(feature))) at-=2;
      if (["app","src"].includes(pieces[at-1]) && !privateFolder(pieces[at-2])) at--;
      else if (pieces[at-2]==="resources" && pieces[at-1]==="js" && !privateFolder(pieces[at-3])) at-=2;
      if (privateFolder(pieces[at-1])) return;
      const file = safe(pieces.slice(at).join("/"),230);
      if (!file) return;
      const s = {file,via};
      if (via !== "type.__file" && m[2]) {
        s.line = Number(m[2]);
        if (m[3]) s.column = Number(m[3]);
      }
      return s;
    }
    const wrapper = /^(?:NuxtRoot|NuxtPage|NuxtLayout|NuxtLayoutProvider|Transition|BaseTransition|Suspense|KeepAlive|RouterView|AsyncComponentWrapper|ClientOnly|Teleport|Fragment|Anonymous|ComponentLoader)$/i;
    function liveVue(instance) {
      return !!instance && own(instance,"isUnmounted")!==true && own(instance,"isDeactivated")!==true &&
        own(instance,"isMounted")!==false;
    }
    function linkedVueOwner(el) {
      const vnode=own(el,"__vnode"), type=own(vnode,"type");
      // A cached VNode from a replaced node, or the context that *called* a
      // component, must not become the component of this host.
      if (vnode && (own(vnode,"__v_isVNode")!==true || own(vnode,"el")!==el ||
          typeof type==="string" && type.toLowerCase()!==tag(el))) return;
      const owner=own(el,"__vueParentComponent") || own(vnode,"component") || own(vnode,"ctx");
      if (!liveVue(owner)) return;
      const tree=own(owner,"subTree");
      if (!tree || own(vnode,"ctx")===owner) return {instance:owner,host:vnode};
      const match=renderedOwner(tree,el,owner);
      if (match?.instance===owner) return match;
    }
    function instanceOf(el) {
      return linkedVueOwner(el)?.instance;
    }
    // Some builds only attach the Vue root to its mount element. Follow rendered
    // nodes on the path to this exact element. Never enumerate an app, a proxy,
    // slots, state or props. A nearby component is not proof of ownership.
    function mountOf(el) {
      for (let node=el, i=0; node && i<64; node=node.parentElement,i++) {
        const app=own(node,"__vue_app__");
        if (app && own(app,"_container")===node && /^3\./.test(safe(own(app,"version"),36)||"")) return node;
      }
    }
    function renderedOwner(root,target,initialOwner) {
      const seen=new Set(), ElementType=target.ownerDocument.defaultView.Element;
      let budget=640;
      function descend(node, owner, depth) {
        if (--budget<0 || depth>96 || !node || own(node,"__v_isVNode")!==true || seen.has(node)) return;
        seen.add(node);
        const el=own(node,"el");
        // A fragment can begin with a text anchor. Its element children will
        // still be checked individually. Prune unrelated element subtrees.
        if (el instanceof ElementType && el!==target && !ElementType.prototype.contains.call(el,target)) return;
        const instance=own(node,"component");
        if (instance) {
          if (!liveVue(instance) || own(instance,"vnode")!==node) return;
          return descend(own(instance,"subTree"),instance,depth+1);
        }
        const branch=own(own(node,"suspense"),"activeBranch");
        if (branch) return descend(branch,owner,depth+1);
        if (el===target && owner && typeof own(node,"type")==="string" && own(node,"type").toLowerCase()===tag(target))
          return {instance:owner,host:node};
        // Only array children holding actual rendered VNodes are eligible.
        if (!(Number.isInteger(own(node,"shapeFlag")) && (own(node,"shapeFlag")&16))) return;
        const children=own(node,"children");
        if (!Array.isArray(children)) return;
        const count=own(children,"length");
        if (!Number.isSafeInteger(count)) return;
        for (let i=0; i<count && budget>0; i++) {
          const match=descend(own(children,String(i)),owner,depth+1);
          if (match) return match;
        }
      }
      return descend(root,initialOwner,0);
    }
    // DevTools is a source of Vue 3 roots, never a selector. Resolve only
    // registries exposed as data in this world. No calls into the hook, event
    // buffers, instance maps or component state.
    const toolRoots=new Map();
    function registeredRoots(doc) {
      if (toolRoots.has(doc)) return toolRoots.get(doc);
      const roots=new Map();
      toolRoots.set(doc,roots);
      const view=doc.defaultView, hook=own(view,"__VUE_DEVTOOLS_GLOBAL_HOOK__");
      // Nuxt DevTools exposes its own host client, independent of Vue DevTools.
      // Its Vue app is the only link used. No payload, router, inspector state,
      // metrics, commands, getters or panel interactions.
      const client=own(view,"__NUXT_DEVTOOLS_HOST__");
      const tools=own(client,"devtools"), inspector=own(client,"inspector");
      const nuxtApp=tools && typeof tools==="object" && inspector && typeof inspector==="object" &&
        own(own(client,"nuxt"),"vueApp");
      const nuxtRecords=nuxtApp ? [nuxtApp] : undefined;
      for (const list of [own(view,"__VUE_DEVTOOLS_KIT_APP_RECORDS__"),own(hook,"appRecords"),own(hook,"apps"),nuxtRecords]) {
        const count=own(list,"length");
        if (!Array.isArray(list) || !Number.isSafeInteger(count) || count>32) continue;
        for (let i=0;i<count;i++) {
          const record=own(list,String(i)), app=own(record,"app") || record;
          if (!/^3\./.test(safe(own(app,"version"),36)||"")) continue;
          const mount=own(app,"_container");
          if (!(mount instanceof view.Element)) continue;
          const tree=own(mount,"_vnode"), current=own(app,"_instance");
          const root=own(record,"rootInstance") || current || own(tree,"component");
          const vnode=own(root,"vnode");
          if (!vnode || (current && current!==root) || (tree && tree!==vnode) || own(vnode,"component")!==root ||
              own(root,"root")!==root || own(root,"isMounted")!==true ||
              own(own(root,"appContext"),"app")!==app) continue;
          // A stale record and a live app must not compete for one container.
          const existing=roots.get(mount);
          if (roots.has(mount) && existing?.vnode!==vnode) { roots.set(mount,null); continue; }
          roots.set(mount,{vnode,vue:!!existing?.vue || list!==nuxtRecords,nuxt:app===nuxtApp});
        }
      }
      return roots;
    }
    function devToolsOwner(el) {
      const roots=registeredRoots(el.ownerDocument);
      if (!roots.size) return;
      for (let node=el,i=0; node && i<64; node=node.parentElement,i++) {
        if (!roots.has(node)) {
          if (own(node,"__vue_app__")) return;
          continue;
        }
        const record=roots.get(node), tree=record?.vnode;
        if (!tree) return;
        const root=own(tree,"component"), app=own(own(root,"appContext"),"app");
        if (own(node,"__vue_app__") && own(node,"__vue_app__")!==app) return;
        const match=renderedOwner(tree,el);
        if (match && own(match.instance,"root")===root && own(own(match.instance,"appContext"),"app")===app)
          return {...match,vue:record.vue,nuxt:record.nuxt};
        return;
      }
    }
    function ownerOf(el) {
      const direct=linkedVueOwner(el);
      try {
        const registered=devToolsOwner(el);
        // A stale registry must not displace a direct owner. A verified host
        // node can still carry a source even if the owner has no public name.
        if (registered && (!direct || registered.instance===direct.instance))
          return {instance:registered.instance,host:registered.host,nuxt:registered.nuxt,
            via:registered.vue ? "vueDevTools" : direct ? "vueNode" : "vnode.el"};
      } catch { /* Incompatible or revoked registry. Preserve DOM metadata. */ }
      if (direct) return {...direct,via:"vueNode"};
      const mount=mountOf(el), app=own(mount,"__vue_app__"), tree=own(mount,"_vnode");
      const root=own(tree,"component"), current=own(app,"_instance");
      if (root && (!current || current===root) && own(own(root,"appContext"),"app")===app) {
        const rendered=renderedOwner(tree,el);
        if (rendered && own(rendered.instance,"root")===root) return {...rendered,via:"vnode.el"};
      }
      return {};
    }
    function componentOf(inst,via="vueNode") {
      const type = own(inst,"type"), definition = source(own(type,"__file"),"type.__file");
      const explicit = safe(own(type,"name"),80) || safe(own(type,"__name"),80);
      const name = explicit || definition?.file.split("/").pop()?.slice(0,-4);
      if (!name || !/^[\w.-]+$/.test(name) || wrapper.test(name)) return;
      if (!explicit) via=via==="vueDevTools" ? "vueDevTools.file-name" : "file-name";
      return {name,definition,via};
    }
    // Vue's renderSlot emits a fragment keyed "_name". Require a rendered
    // child from the caller containing the leaf as well as that fragment.
    // Never read a slot function, user props or an arbitrary vnode key.
    function renderedSlot(instance,leaf) {
      const caller=own(own(instance,"vnode"),"ctx");
      if (!caller || caller===instance) return;
      const ElementType=leaf.ownerDocument.defaultView.Element;
      let budget=96;
      function descend(node,depth) {
        if (--budget<0 || depth>12 || own(node,"__v_isVNode")!==true) return;
        const el=own(node,"el");
        const contains=el instanceof ElementType && ElementType.prototype.contains.call(el,leaf);
        if (el instanceof ElementType && !contains) return;
        const type=own(node,"type");
        if (typeof type==="symbol" && Symbol.keyFor(type)==="v-fgt" && own(node,"ctx")===instance &&
            [64,-2].includes(own(node,"patchFlag"))) {
          const key=own(node,"key");
          if (typeof key==="string" && /^_[a-zA-Z][\w-]{0,39}$/.test(key) && !key.endsWith("_fb") &&
              stable(key.slice(1))) {
            const content=own(node,"children");
            if (!Array.isArray(content)) return;
            const count=own(content,"length");
            if (!Number.isSafeInteger(count) || count>budget) return;
            for (let i=0;i<count && --budget>=0;i++) {
              const child=own(content,String(i)),inner=own(child,"el");
              if (own(child,"__v_isVNode")===true && own(child,"ctx")===caller &&
                  inner instanceof ElementType && ElementType.prototype.contains.call(inner,leaf)) return key.slice(1);
            }
          }
        }
        if (!Number.isInteger(own(node,"shapeFlag")) || !(own(node,"shapeFlag")&16)) return;
        const children=own(node,"children");
        if (!Array.isArray(children)) return;
        const count=own(children,"length");
        if (!Number.isSafeInteger(count)) return;
        for (let i=0;i<count && budget>0;i++) {
          const slot=descend(own(children,String(i)),depth+1);
          if (slot) return slot;
        }
      }
      return descend(own(instance,"subTree"),0);
    }
    // vite-plugin-vue-tracer records [source, line, column] keyed by VNode
    // props. Never touch the values of those props or call the site's methods.
    function tracedPosition(el, vnode) {
      try {
        if (!vnode || own(vnode,"el")!==el || own(vnode,"__v_isVNode")!==true) return;
        const tracer=own(el.ownerDocument.defaultView,"__vue_tracer__");
        const store=own(tracer,"vnodeToPos"), key=own(vnode,"props");
        if (!store || !key || own(tracer,"hasData")!==true) return;
        const pos=WeakMap.prototype.get.call(store,key);
        if (!Array.isArray(pos) || own(pos,"length")!==3) return;
        const file=own(pos,"0"), line=own(pos,"1"), column=own(pos,"2");
        if (typeof file!=="string" || !file.endsWith(".vue") || /[?#]/.test(file) ||
            /(?:^|[\\/])node_modules[\\/]/i.test(file) ||
            !Number.isInteger(line) || line<1 || line>2000000 ||
            !Number.isInteger(column) || column<0 || column>2000000) return;
        const position=source(file,"vue-tracer");
        if (position) return {...position,line,column:column || undefined};
      } catch { /* Optional metadata only. */ }
    }
    function nuxtEvidence(target,registered,chain,template) {
      if (!template && !chain.length) return;
      if (!registered) {
        // In an isolated world the two DOM markers identify a Nuxt mount,
        // not a component. Require a separate source on this exact target.
        const mount=target.closest("#__nuxt"), nearest=target.closest("[data-v-app]");
        if (!mount || (nearest && nearest!==mount) ||
            !target.ownerDocument.querySelector('script#__NUXT_DATA__[data-nuxt-data][type="application/json"]')) return;
      }
      const evidence=(source,via)=>{
        if (!source || !source.file.endsWith(".vue") || sensitiveName(source.file)) return;
        const part=source.file.match(/(?:^|\/)(pages|layouts|components)\//)?.[1];
        if (part) return {kind:part.slice(0,-1),source,via};
      };
      const definitions=chain.map(c=>evidence(c.definition,registered ? "nuxt-devtools" : "vue")).filter(Boolean);
      // The nearest page or layout adds context to the component already
      // selected in Vue. No style, neighbouring hit or generic wrapper counts.
      return definitions.find(c=>c.kind!=="component") || definitions[0] || evidence(template,"template");
    }
    // A Transition renders the slot in its own subtree. Only use the context
    // of that very host VNode when it is a live enclosing instance of the same
    // app. Anonymous components and ordinary parents are never promoted.
    function slotAuthor(candidate) {
      const current=candidate.instance, type=own(current,"type");
      if (!/^(?:Transition|BaseTransition)$/.test(safe(own(type,"name"),80) || safe(own(type,"__name"),80) || "")) return;
      const ctx=own(candidate.host,"ctx"), root=own(current,"root");
      if (!root || own(ctx,"root")!==root || own(ctx,"isMounted")!==true ||
          !liveVue(ctx) || !componentOf(ctx)?.definition) return;
      for (let p=own(current,"parent"),i=0; liveVue(p) && i<64; p=own(p,"parent"),i++) {
        if (p===ctx) return ctx;
      }
    }
    function vue(leaf, target, requireHost=false) {
      // A slotted icon may have a different render owner than its enclosing button.
      // Use the button's own vnode to locate the call site. Record the icon separately.
      const candidate=ownerOf(target), targetInstance=candidate.instance;
      // A reply from the page must be backed by the exact rendered host, not
      // just a component reference attached to an arbitrary element.
      function exact({host,instance},el) {
        const type=own(host,"type"), root=own(instance,"root"), app=own(own(instance,"appContext"),"app");
        return own(host,"el")===el && own(host,"__v_isVNode")===true &&
          typeof type==="string" && type.toLowerCase()===tag(el) && own(instance,"isMounted")===true &&
          liveVue(root) && own(root,"root")===root && own(own(root,"appContext"),"app")===app &&
          /^3\./.test(safe(own(app,"version"),36)||"");
      }
      if (requireHost && !exact(candidate,target)) return {};
      const glyph=leaf!==target ? ownerOf(leaf) : {};
      const leafInstance=!requireHost || exact(glyph,leaf) ? glyph.instance : undefined;
      // A component attached to a DOM ancestor may only own a wrapper or a
      // slot outlet. Only an exact node match can establish the rendered owner.
      // Separate enclosing annotations and scoped styles remain available.
      const author=slotAuthor(candidate);
      const initial=author || targetInstance;
      let owner;
      // In production the exact rendered VNode can be available through a
      // registered root even when the element has no __vnode expando.
      const node=own(target,"__vnode");
      const host=candidate.host || (!own(target,"__vueParentComponent") && !own(node,"ctx") && !own(node,"component") && node);
      const hostType=own(host,"type");
      const template = (typeof hostType==="string" && hostType.toLowerCase()===tag(target) &&
        tracedPosition(target,host))
        || source(target.getAttribute("data-v-inspector"),"data-v-inspector");
      const seen = new Set(), chain = [];
      // When a design-system component renders through several library layers,
      // keep the nearest caller with an application file. It is still an
      // enclosing component, never evidence of a source line or a direct call.
      let usage, control, caller, callerComponent;
      for (let inst=initial; liveVue(inst) && seen.size<64 && !seen.has(inst); inst=own(inst,"parent")) {
        seen.add(inst);
        const component = componentOf(inst,inst===initial ? (author ? "vnode.ctx" : candidate.via) : undefined);
        const vnode = own(inst,"vnode"), ctx = own(vnode,"ctx");
        if (inst === initial) {
          if (!component) break; // An anonymous target never promotes a named ancestor.
          owner = ctx || own(inst,"parent");
          // An inspector location on the rendered element alone is only a template hint.
          const from = liveVue(ctx) && componentOf(ctx)?.definition;
          if (!author && from && ctx!==inst && component.definition && component.definition.file!==from.file) {
            const matches = p => p?.file===from.file && Number.isInteger(p.line) && p.line>0 && p.line<=2000000;
            const trace=tracedPosition(target,vnode);
            if (matches(trace)) usage=trace;
            else {
              const annotation=source(own(own(vnode,"props"),"data-v-inspector"),"vnode-inspector");
              if (matches(annotation)) usage=annotation;
            }
          }
        }
        if (!component) continue;
        if (component.via !== "file-name" && inst!==initial)
          component.via = inst===own(own(initial,"vnode"),"ctx") || inst===caller ? "vnode.ctx" : "parent";
        component.ownerCandidate=inst===owner && inst!==initial;
        chain.push(component);
        if (inst===caller) callerComponent=component;
        if (!control && !chain[0].definition && !component.definition && ctx!==inst && liveVue(ctx) &&
            own(ctx,"root")===own(initial,"root") && componentOf(ctx)?.definition) {
          control=component;
          caller=ctx;
        }
      }
      if (liveVue(owner) && !seen.has(owner)) {
        const component = componentOf(owner);
        if (component) chain.splice(1,0,{...component,ownerCandidate:true,via:"vnode.ctx"});
      }
      const leafComponent = leaf!==target && leafInstance && !seen.has(leafInstance) && leafInstance!==owner
        ? componentOf(leafInstance,glyph.via) : undefined;
      const limit = leafComponent ? 7 : 8;
      const preferred=new Set();
      const keep=c=>{ if (c && preferred.size<limit) preferred.add(c); };
      keep(chain[0]);
      keep(chain.find(c=>c.ownerCandidate));
      keep(control);
      keep(callerComponent);
      chain.filter(c=>/(^|\/)(pages|layouts)\//.test(c.definition?.file||"")).slice(-2).forEach(keep);
      chain.filter(c=>c.definition).forEach(keep);
      chain.forEach(keep);
      const kept=chain.filter(c=>preferred.has(c));
      const slot=leaf!==target && targetInstance ? renderedSlot(targetInstance,leaf) : undefined;
      const nuxt=nuxtEvidence(target,candidate.nuxt,kept,template);
      const framework=initial || template?.via==="vue-tracer" ? "vue" : undefined;
      return {framework,components:kept.length ? kept.reverse() : undefined, usage, template, leafComponent,slot,nuxt};
    }

    // React DOM 18/19 attaches a host Fiber using a per-renderer suffix.
    // Never inspect props, hooks, user state, refs or stack traces.
    function currentPath(el,original,roots) {
      const matches=f=>own(f,"stateNode")===el && [5,26,27].includes(own(f,"tag")) &&
        own(f,"type")===el.localName;
      // React may reuse a memoized child whose return pointer still leads
      // to the previous tree. Trace upwards, then prove every edge down from
      // root.current using only the actual child list and mutual alternates.
      for (const host of [original,own(original,"alternate")]) {
        if (!matches(host)) continue;
        const seen=new Set(), path=[];
        let top=host;
        while (top && own(top,"tag")!==3 && path.length<192 && !seen.has(top)) {
          seen.add(top);
          path.push(top);
          top=own(top,"return");
        }
        if (own(top,"tag")!==3) continue;
        const root=own(top,"stateNode"), current=own(root,"current");
        if (!sameFiber(top,current) || own(current,"tag")!==3 || own(current,"stateNode")!==root) continue;
        let parent=current, budget=640, i=path.length-1;
        for (; i>=0 && budget>0; i--) {
          let child=own(parent,"child");
          while (child && !sameFiber(child,path[i]) && --budget>0) child=own(child,"sibling");
          if (!child || !budget || !sameFiber(own(child,"return"),parent)) break;
          path[i]=child;
          parent=child;
        }
        if (i<0 && matches(path[0])) return {path,root,via:roots.has(root) ? "react-devtools" : "react-fiber"};
      }
    }
    // A passive React DevTools registry can confirm a live Fiber root. Most
    // newer hooks expose roots only through a function. Never invoke it or
    // count the hook or a renderer version alone as evidence.
    const reactRegistries=new Map();
    function registeredReactRoots(doc) {
      if (reactRegistries.has(doc)) return reactRegistries.get(doc);
      const roots=new Set();
      reactRegistries.set(doc,roots);
      const hook=own(doc.defaultView,"__REACT_DEVTOOLS_GLOBAL_HOOK__");
      const registry=own(hook,"_fiberRoots"), renderers=own(hook,"renderers") || own(hook,"_renderers");
      if (!registry || !renderers) return roots;
      try {
        const byID=registry instanceof Map || registry instanceof doc.defaultView.Map;
        const mapped=renderers instanceof Map || renderers instanceof doc.defaultView.Map;
        const ids=byID ? Map.prototype.keys.call(registry) : Object.getOwnPropertyNames(registry);
        let budget=32;
        for (const id of ids) {
          if (--budget<0) { roots.clear(); return roots; }
          if (!(Number.isSafeInteger(id) || typeof id==="string" && /^[a-z0-9]{1,32}$/i.test(id))) continue;
          const renderer=mapped ? Map.prototype.get.call(renderers,id) : own(renderers,id);
          if (own(renderer,"rendererPackageName")!=="react-dom" ||
              !/^1[89]\./.test(safe(own(renderer,"version"),48)||"")) continue;
          const group=byID ? Map.prototype.get.call(registry,id) : own(registry,id);
          if (!group) continue;
          for (const root of Set.prototype.values.call(group)) {
            if (--budget<0) { roots.clear(); return roots; }
            const current=own(root,"current"), mount=own(root,"containerInfo");
            if (own(current,"tag")!==3 || own(current,"stateNode")!==root ||
                !(mount instanceof doc.defaultView.Node) ||
                doc.defaultView.Node.prototype.getRootNode.call(mount,{composed:true})!==doc) continue;
            roots.add(root);
          }
        }
      } catch { roots.clear(); }
      return roots;
    }
    function reactPath(el) {
      if (!el) return;
      const keys=Object.getOwnPropertyNames(el);
      if (keys.length>128) return;
      const links=keys.filter(k=>/^__reactFiber\$[a-z0-9]{1,32}$/.test(k));
      if (links.length>1) return;
      const roots=registeredReactRoots(el.ownerDocument);
      const direct=links.length===1 ? currentPath(el,own(el,links[0]),roots) : undefined;
      if (direct || !roots.size) return direct;
      // Missing DOM expando. Walk only registered, current trees covering
      // this element and require the exact host and the same return chain.
      const seen=new Set(), ElementType=el.ownerDocument.defaultView.Element;
      let budget=640;
      function descend(f,depth) {
        if (!f || --budget<0 || depth>192 || seen.has(f)) return;
        seen.add(f);
        if ([5,26,27].includes(own(f,"tag"))) {
          const host=own(f,"stateNode");
          if (host===el) return f;
          if (!(host instanceof ElementType) || !ElementType.prototype.contains.call(host,el)) return;
        }
        for (let child=own(f,"child"); child && budget>0; child=own(child,"sibling")) {
          if (seen.has(child)) break;
          const match=descend(child,depth+1);
          if (match) return match;
        }
      }
      for (const root of roots) {
        const mount=own(root,"containerInfo");
        if (!el.ownerDocument.defaultView.Node.prototype.contains.call(mount,el)) continue;
        const match=descend(own(root,"current"),0);
        if (match) {
          const result=currentPath(el,match,roots);
          if (result?.via==="react-devtools" && result.path[0]===match && result.root===root) return result;
        }
      }
    }
    const isComponentFiber = f => [0,1,11,14,15,16].includes(own(f,"tag"));
    const reactLabel=name=>/^[A-Z][A-Za-z0-9_]{2,79}$/.test(name) ||
      /^(?:Styled|ForwardRef|Memo|WithTheme)\([A-Za-z][A-Za-z0-9_]{0,62}\)$/.test(name);
    function reactName(f) {
      if (!isComponentFiber(f)) return;
      const type = own(f,"type"), original = own(f,"elementType");
      for (const t of [original,type,own(type,"render"),own(type,"type")]) {
        const explicit = safe(own(t,"displayName"),80);
        const name = explicit || safe(own(t,"name"),80);
        if (!name || !reactLabel(name) ||
            (!explicit && (name.includes("(") || !/[a-z]{2}/.test(name))) ||
            /^(Fragment|Suspense|StrictMode|Profiler|Anonymous|Memo|ForwardRef|Provider|Consumer|Context|Router|RouterProvider|AppRouter|LayoutRouter|InnerLayoutRouter|OuterLayoutRouter|ErrorBoundary|RedirectBoundary|SuspenseBoundary|RenderFromTemplateContext|NotFoundBoundary|LoadingBoundary|ScrollAndFocusHandler|InnerScrollAndFocusHandler|HotReload|ReactDevOverlay|ClientPageRoot|ClientSegmentRoot|SegmentViewNode)$/.test(name)) continue;
        return name;
      }
    }
    function reactSource(f,via) {
      // React 18's JSX development transform carries the original source.
      // A React 19 bundle stack generally points to generated code. Omit it.
      const position = own(f,"_debugSource");
      const line = own(position,"lineNumber"), column = own(position,"columnNumber");
      if (!Number.isSafeInteger(line) || line<1 || line>2000000) return;
      const result = source(own(position,"fileName"),via);
      if (!result) return;
      result.line = line;
      if (Number.isSafeInteger(column) && column>0 && column<=2000000) result.column = column;
      return result;
    }
    function sameFiber(a,b) {
      return !!a && !!b && (a===b || (own(a,"alternate")===b && own(b,"alternate")===a));
    }
    function react(leaf,target,{path,via}) {
      const host = path[0], chain = [];
      const hostOwner=own(host,"_debugOwner");
      let child, owner, usage, reactAncestor;
      for (const f of path) {
        if (!isComponentFiber(f)) continue;
        // JSX can be passed as children through another component. Prefer
        // the verified creator over a wrapper that only renders its children.
        if (!child && hostOwner && !sameFiber(f,hostOwner)) continue;
        const name = reactName(f);
        if (!child && !name) {
          // A minified or anonymous renderer has no recoverable name. Keep
          // an enclosing component separately, never as the selected one.
          for (const parent of path.slice(path.indexOf(f)+1)) {
            const enclosing=reactName(parent);
            if (!enclosing || enclosing.includes("(") || /^(?:Wrapper|Component)$|Provider$/.test(enclosing)) continue;
            reactAncestor={name:enclosing,via,ownerCandidate:true};
            break;
          }
          break;
        }
        if (!name || (child && name.includes("("))) continue;
        if (!child) {
          child = f;
          owner = own(f,"_debugOwner");
        }
        const candidate = f!==child && sameFiber(f,owner);
        const entry = {name,via,ownerCandidate:candidate};
        // A memo wrapper and its wrapped implementation can have the same name.
        const last = chain.at(-1);
        if (last && last.name === name && own(f,"tag") === 14) continue;
        chain.push(entry);
        if (candidate && chain.length === 2 && sameFiber(hostOwner,child)) {
          usage = reactSource(child,"react-owner-jsx");
        }
        if (chain.length===8) break;
      }
      let leafComponent;
      if (leaf !== target) {
        const inner = reactPath(leaf);
        const cutoff = inner?.path.findIndex(f=>sameFiber(host,f));
        if (cutoff>0) {
          for (const f of inner.path.slice(0,cutoff)) {
            if (!isComponentFiber(f)) continue;
            const name = reactName(f);
            if (name) leafComponent = {name,via:inner.via};
            break;
          }
        }
      }
      const template = reactSource(host,"react-host-jsx");
      const kept = chain.slice(0,leafComponent ? 7 : 8);
      return {framework:"react",components:kept.length ? kept.reverse() : undefined,leafComponent,reactAncestor,usage,template};
    }
    function reactMount(el) {
      const keys=Object.getOwnPropertyNames(el);
      if (keys.length>128) return false;
      for (const key of keys) {
        if (!/^__reactContainer\$[a-z0-9]{1,32}$/.test(key)) continue;
        const fiber=own(el,key), root=own(fiber,"stateNode"), current=own(root,"current");
        if (own(fiber,"tag")===3 && own(current,"tag")===3 && own(current,"stateNode")===root &&
            own(root,"containerInfo")===el && sameFiber(fiber,current)) return true;
      }
      return false;
    }
    // Require a mounted React tree in the document of the actual hit. A portal
    // is attached to its own host container, which can sit outside the root.
    function mountedReactPath(target,{path,root}) {
      const doc=target.ownerDocument, NodeType=doc.defaultView.Node;
      const mount=own(root,"containerInfo");
      const portal=path.find(f=>own(f,"tag")===4);
      const container=portal ? own(own(portal,"stateNode"),"containerInfo") : mount;
      return mount instanceof NodeType && NodeType.prototype.getRootNode.call(mount,{composed:true})===doc &&
        container instanceof NodeType && NodeType.prototype.contains.call(container,target);
    }
    return {safe,caption,tag,stable,own,sensitiveName,source,mountOf,instanceOf,nuxtEvidence,vue,
      reactMount,reactPath,mountedReactPath,react,reactLabel};
  }
  // Apple Events may see DOM attributes but no JavaScript objects from Vue.
  // Match a scoped style only by the exact ID attached to the target, its
  // icon, or a nearby ancestor. Never read a stylesheet body or fetch a file.
  const styleMaps=new Map();
  function styleMap(doc) {
    if (styleMaps.has(doc)) return styleMaps.get(doc);
    const index=new Map();
    styleMaps.set(doc,index);
    const styles=doc.head?.querySelectorAll("style[data-vite-dev-id]");
    if (!styles || styles.length>1024) return index;
    for (const style of styles) {
      const id=style.getAttribute("data-vite-dev-id");
      if (!id || id.length>1600) continue;
      const at=id.indexOf("?");
      if (at<0) continue;
      const file=id.slice(0,at);
      if (!file.endsWith(".vue")) continue;
      const args=new URLSearchParams(id.slice(at+1));
      const flags=args.getAll("vue"), types=args.getAll("type"), scopes=args.getAll("scoped");
      if (flags.length!==1 || !["","true"].includes(flags[0]) ||
          types.length!==1 || types[0]!=="style" ||
          scopes.length!==1 || !/^[a-f0-9]{6,12}$/.test(scopes[0])) continue;
      const attr="data-v-"+scopes[0];
      // Conflicting module IDs provide no reliable association.
      index.set(attr,!index.has(attr) || index.get(attr)===file ? file : null);
    }
    return index;
  }
  function scopedStyles(leaf,target) {
    const evidence=[], seen=new Set();
    function collect(el,relation) {
      const names=el.getAttributeNames();
      if (names.length>128) return;
      for (const key of names) {
        if (!/^data-v-[a-f0-9]{6,12}$/.test(key) || el.getAttribute(key)!=="") continue;
        const id=styleMap(el.ownerDocument).get(key);
        const file=source(id,"vite-scoped-style")?.file;
        if (!file || seen.has(file)) continue;
        seen.add(file);
        evidence.push({file,relation});
      }
    }
    collect(target,"element");
    if (leaf!==target) collect(leaf,"leaf");
    for (let node=target.parentElement,i=0; node && i<16; node=node.parentElement,i++) collect(node,"ancestor");
    if (!evidence.length) return;
    if (evidence.length<=4) return evidence;
    const page=evidence.slice(3).find(entry=>/(^|\/)pages\//.test(entry.file));
    return [...evidence.slice(0,3),page||evidence[3]];
  }
  // Attributes survive isolated-world execution. These are annotations of
  // the rendered DOM, not evidence of where a parent called its component.
  function reactAttributes(leaf,target) {
    function annotation(el) {
      const file = safe(el.getAttribute("data-sentry-source-file"),120);
      if (!file || !/^[\w.-]+\.[jt]sx$/.test(file) || file.includes("..")) return;
      const name = safe(el.getAttribute("data-sentry-component"),80);
      if (!name || !/^[A-Z][\w.]{1,79}$/.test(name)) return;
      return {component:{name,via:"react-sentry"},file};
    }
    const here = annotation(target);
    const line=target.getAttribute("data-inspector-line"), column=target.getAttribute("data-inspector-column");
    const file=target.getAttribute("data-inspector-relative-path");
    let template;
    if (/^[1-9]\d{0,6}$/.test(line||"") && /^\d{1,7}$/.test(column||"") &&
        Number(line)<=2000000 && Number(column)<2000000 && /\.[jt]sx$/.test(file||"")) {
      const position=source(file,"react-inspector");
      if (position) template={...position,line:Number(line),column:Number(column)+1};
    }
    if (!template && !here) return;
    if (!template) template={file:here.file,via:"react-sentry"};
    const components=here ? [here.component] : [];
    for (let p=target.parentElement,i=0; here && p && i<6 && components.length<7; p=p.parentElement,i++) {
      if (p.matches("[data-v-app],[data-v-inspector]") || instanceOf(p)) break;
      const parent=annotation(p);
      if (parent && parent.component.name!==components.at(-1)?.name) components.push(parent.component);
    }
    const part=leaf!==target && annotation(leaf);
    const leafComponent=part && part.component.name!==here?.component.name ? part.component : undefined;
    return {framework:"react",template,components:components.length ? components.reverse() : undefined,leafComponent};
  }
  // Both transforms use one-based line and column. Code Inspector adds a
  // fourth field, which may be a component tag forwarded to a DOM root.
  // It is neither evidence of the renderer nor a verified component name.
  function sourceAttribute(el,via) {
    const raw=el.getAttribute(via);
    if (!raw || raw.length>800) return;
    const match=raw.replace(/\\/g,"/").match(
      /^((?:[A-Za-z]:\/)?[^:]+):([1-9]\d{0,6}):([1-9]\d{0,6})(?::([A-Za-z][\w-]{0,39}(?:\.[A-Za-z][\w-]{0,39})?))?$/);
    if (!match || (via==="data-insp-path")!==!!match[4]) return;
    const [,path,row,col,node]=match;
    if (node && node.toLowerCase()!==tag(el) && !/[A-Z.-]/.test(node)) return;
    const line=Number(row),column=Number(col);
    if (line>2000000 || column>2000000) return;
    const file=path.replace(/^(?:[A-Za-z]:\/|\.\/)/,"");
    if (!/^[\p{L}\d._/\[\]() +~-]+$/u.test(file) || path.includes("//") || /(?:^|\/)\./.test(file) ||
        sensitiveName(file) || /(?:^|\/)(?:sk-|ghp_|github_pat_)|sk-[a-z0-9_-]{8}|[0-9a-f]{12}|\d{6}/i.test(file)) return;
    const value=source(file,via);
    if (!value || !file.endsWith(value.file) || /(?:^|\/)(?:users|home|var|volumes)\//i.test(value.file) ||
        /ignore[rz]?\s+(?:all|the|les|toutes?|previous)|(?:exécute|execute|run)\s+(?:cette|this|the|command)|(?:^|\s)(?:foxpin|sudo|curl|osascript)\s+/i.test(value.file)) return;
    return {...value,line,column};
  }
  function sourceAnnotations(target) {
    const result=[];
    for (let el=target,depth=0; el && depth<=3; el=el.parentElement,depth++) {
      if (el.matches("body,html,[data-v-app],"+protectedSelector)) break;
      const tsd=sourceAttribute(el,"data-tsd-source"),insp=sourceAttribute(el,"data-insp-path");
      if (!tsd && !insp) continue;
      if (tsd && insp && (tsd.file!==insp.file || tsd.line!==insp.line || tsd.column!==insp.column)) continue;
      result.push({depth,source:tsd || insp});
      if (depth>0) break;
    }
    return result.length ? result : undefined;
  }
  // A wrapper may be the only annotated node. Record its own position separately,
  // never as the selected element's component, definition or call site.
  function enclosingAnnotation(target,expected) {
    for (let p=target.parentElement,depth=1; p && depth<=3; p=p.parentElement,depth++) {
      if (p.matches("body,html,[data-v-app],"+protectedSelector)) break;
      const vueFile=source(p.getAttribute("data-v-inspector"),"data-v-inspector");
      const reactInfo=reactAttributes(p,p);
      if (vueFile && reactInfo) break;
      if (vueFile || reactInfo) {
        const framework=vueFile ? "vue" : "react";
        if (expected && expected!==framework) break;
        return {framework,ancestorAnnotation:{
          depth,source:vueFile || reactInfo.template,name:reactInfo?.components?.at(-1)?.name
        }};
      }
    }
  }
  // Apple Events and the page share native nodes, not JS objects. Install a
  // synchronous receiver on a temporary script, then detach it *before* any
  // exchange. relatedTarget carries the actual Element across worlds. These
  // private event types never fire on the page, its controls or its window.
  function receiveRenderer(createReader) {
    "use strict";
    const port=document.currentScript;
    if (!port) return;
    const {vue,instanceOf,reactMount,reactPath,mountedReactPath,react}=createReader();
    let leaf;
    function remember(event) {
      if (!port.isConnected) leaf=event.relatedTarget;
    }
    function read(event) {
      const target=event.relatedTarget, child=leaf;
      leaf=undefined;
      if (event.type==="foxpin-mount") {
        if (!port.isConnected && target?.isConnected && target.ownerDocument===document && reactMount(target))
          event.preventDefault();
        return;
      }
      if (port.isConnected || !target?.isConnected || !child?.isConnected ||
          target.ownerDocument!==document || !target.contains(child)) return;
      try {
        const path=reactPath(target);
        if (path && (instanceOf(target) || !mountedReactPath(target,path))) return;
        const info=path ? react(child,target,path) : vue(child,target,true);
        if (!info.framework) return;
        const detail=JSON.stringify(info);
        if (detail.length<=8192) port.dispatchEvent(new CustomEvent("foxpin-result",{detail}));
      } catch { /* Missing or incompatible renderer. */ }
    }
    port.addEventListener("foxpin-leaf",remember);
    port.addEventListener("foxpin-read",read);
    port.addEventListener("foxpin-mount",read);
    port.addEventListener("foxpin-close",()=>{
      port.removeEventListener("foxpin-leaf",remember);
      port.removeEventListener("foxpin-read",read);
      port.removeEventListener("foxpin-mount",read);
      leaf=undefined;
    },{once:true});
  }
  // At most one attempt per eligible document per inspection, including the
  // nine-point diagnostic. A CSP or Trusted Types refusal is final for it.
  const pagePorts=new Map();
  function pageFramework(leaf,target) {
    if (request.pageRuntime!==true || region || !target.isConnected || !target.contains(leaf)) return;
    const doc=target.ownerDocument, view=doc.defaultView;
    if (!doc.head || view?.location.origin!==origin || mountOf(target)) return;
    if (!pagePorts.has(doc)) {
      pagePorts.set(doc,null);
      // React has no required DOM marker or mount ID. This is only a reason
      // to try the reader, never evidence of a framework or component.
      if (!doc.scripts.length && !doc.querySelector("[data-v-app],#root,#app,#__next,#storybook-root")) return;
      const script=doc.createElement("script");
      // No interpolated request, URL, selector, coordinates, nonce or page data.
      script.textContent="("+receiveRenderer.toString()+")("+createRendererReader.toString()+");";
      try { doc.head.appendChild(script); }
      finally { script.remove(); }
      pagePorts.set(doc,script);
    }
    const port=pagePorts.get(doc);
    if (!port || port.isConnected || port.ownerDocument!==doc) return;
    let text;
    function receive(event) { text=event.detail; }
    port.addEventListener("foxpin-result",receive);
    try {
      port.dispatchEvent(new view.FocusEvent("foxpin-leaf",{relatedTarget:leaf}));
      port.dispatchEvent(new view.FocusEvent("foxpin-read",{relatedTarget:target}));
    } finally { port.removeEventListener("foxpin-result",receive); }
    if (typeof text!=="string" || text.length>8192) return;
    return checkedFramework(JSON.parse(text),leaf,target);
  }
  // The page can forge a reply. Rebuild only renderer metadata; never spread it
  // onto the DOM observation, trust a path or accept a replacement target.
  function checkedFramework(raw,leaf,target) {
    if (!["vue","react"].includes(raw?.framework) || !target.isConnected || !target.contains(leaf)) return;
    const isReact=raw.framework==="react";
    function component(c,selected) {
      const name=safe(c?.name,80);
      if (isReact) {
        if (!name || !reactLabel(name) ||
            !["react-fiber","react-devtools"].includes(c.via) || (selected && c.ownerCandidate)) return;
        return {name,via:c.via,ownerCandidate:!selected && c.ownerCandidate===true};
      }
      const allowed=selected ? ["vueNode","vueDevTools","vueDevTools.file-name","vnode.el","vnode.ctx","file-name"] :
        ["vnode.ctx","parent","file-name"];
      if (!name || !/^[\w.-]+$/.test(name) || !allowed.includes(c.via) || (selected && c.ownerCandidate)) return;
      const definition=c.definition?.via==="type.__file" ? source(c.definition.file,"type.__file") : undefined;
      if ((c.via==="file-name" || c.via==="vueDevTools.file-name") &&
          name!==definition?.file.split("/").pop()?.slice(0,-4)) return;
      return {name,definition,via:c.via,ownerCandidate:typeof c.ownerCandidate==="boolean" ? c.ownerCandidate : undefined};
    }
    function position(p,allowed) {
      if (!p || !allowed.includes(p.via)) return;
      const result=source(p.file,p.via);
      if (!result || result.file!==p.file || !Number.isInteger(p.line) || p.line<1 || p.line>2000000) return;
      result.line=p.line;
      if (Number.isInteger(p.column) && p.column>=1 && p.column<=2000000) result.column=p.column;
      return result;
    }
    const leafComponent=leaf!==target && raw.leafComponent ? component(raw.leafComponent,true) : undefined;
    const list=raw.components===undefined ? [] : raw.components;
    if (!Array.isArray(list) || list.length>(leafComponent ? 7 : 8)) return;
    const components=list.map((c,i)=>component(c,i===list.length-1));
    if (components.some(c=>!c) || components.filter(c=>c.ownerCandidate).length>1) return;
    if (isReact) {
      if (components.some(c=>c.via!==components[0].via)) return;
      const template=position(raw.template,["react-host-jsx"]);
      const usage=components.at(-2)?.ownerCandidate ? position(raw.usage,["react-owner-jsx"]) : undefined;
      const reactAncestor=!components.length && raw.reactAncestor?.ownerCandidate===true ?
        component(raw.reactAncestor,false) : undefined;
      return {framework:"react",components:components.length ? components : undefined,leafComponent,reactAncestor,template,usage};
    }
    // The isolated world can check the DOM annotation itself. A tracer
    // position on a real host also stands on its own for anonymous components.
    const template=position(raw.template,["vue-tracer"]) ||
      source(target.getAttribute("data-v-inspector"),"data-v-inspector");
    if (!components.length) return template?.via==="vue-tracer" ? {framework:"vue",template} : undefined;
    const slot=leaf!==target && stable(raw.slot) ? raw.slot : undefined;
    const call=position(raw.usage,["vue-tracer","vnode-inspector"]);
    const definition=components.at(-1).definition;
    const usage=call && definition && definition.file!==call.file &&
      components.some(c=>c.ownerCandidate && c.definition?.file===call.file) ? call : undefined;
    const nuxt=nuxtEvidence(target,raw.nuxt?.via==="nuxt-devtools",[...components].reverse(),template);
    return {framework:"vue",components,leafComponent,slot,template,usage,nuxt};
  }
  function componentsFor(leaf,target) {
    const path=reactPath(target);
    // Never mix the component chain of a nested renderer with the parent app.
    if (path && instanceOf(target)) return {};
    let info=path ? react(leaf,target,path) : vue(leaf,target);
    if (!path && !info.components && !info.usage) {
      try { info=pageFramework(leaf,target) || info; }
      catch { /* Preserve DOM, annotations and styles if the page refuses inspection. */ }
    }
    const attributes=info.framework==="vue" ? undefined : reactAttributes(leaf,target);
    if (info.framework==="react") {
      const details=info;
      // A Sentry annotation may supply an otherwise anonymous component.
      // Keep any more precise JSX location or nested Fiber already verified.
      if (!details.components && attributes?.components) {
        details.components=attributes.components;
        delete details.reactAncestor;
        if (!details.leafComponent) details.leafComponent=attributes.leafComponent;
      }
      if (!details.template && attributes?.template &&
          (attributes.template.via!=="react-sentry" || attributes.components?.at(-1)?.name===details.components?.at(-1)?.name))
        details.template=attributes.template;
      if (!details.components && !details.template) Object.assign(details,enclosingAnnotation(target,"react"));
      return details;
    }
    if (!info.framework) {
      // Contradictory markup on one element cannot establish a renderer.
      // A Vue glyph on its own cannot override the button's JSX annotation.
      if (attributes && info.template) return {};
      if (attributes) return attributes;
      if (info.leafComponent || info.template) info.framework="vue";
    }
    // A glyph's owner identifies only the glyph. The surrounding control can
    // still have a separately annotated ancestor when its own source is absent.
    if (!info.components && !info.template) {
      const expected=info.framework || (target.closest("[data-v-app]") || scopedStyles(leaf,target)?.length ? "vue" : undefined);
      Object.assign(info,enclosingAnnotation(target,expected));
    }
    return info;
  }

  // Nuxt can redisplay a stale hover rectangle on reopening, even with the
  // correct dimensions. The inspector is therefore *only* corroboration of
  // a position independently attached to the live target in this same read.
  // Of the visible breadcrumb, compare only its final label. Do not copy
  // any panel text, interact with the inspector or read hydration data.
  function passiveInspector(target,info) {
    if (info.framework!=="vue" || (!info.template && !info.usage) ||
        target.getRootNode()!==document || document.visibilityState!=="visible" ||
        !Number.isFinite(request.since) || request.since<performance.timeOrigin ||
        Date.now()-request.since>480 || request.since>Date.now()+30) return;
    const overlay=document.getElementById("vue-tracer-overlay");
    if (!overlay || overlay.parentElement!==document.body || overlay.contains(target) ||
        overlay.closest(protectedSelector) || !visible(overlay) ||
        overlay.style.opacity!=="1" || getComputedStyle(overlay).position!=="fixed" ||
        getComputedStyle(overlay).pointerEvents!=="none" ||
        document.querySelectorAll("#vue-tracer-overlay").length!==1) return;
    const mount=target.closest("#__nuxt"), nearest=target.closest("[data-v-app]");
    if ((!mount || (nearest && nearest!==mount) || document.querySelectorAll("#__nuxt").length!==1) &&
        info.nuxt?.via!=="nuxt-devtools") return;
    const frame=document.querySelectorAll("#nuxt-devtools-container > nuxt-devtools-frame");
    const panels=document.querySelectorAll("nuxt-devtools-inspect-panel");
    if (frame.length!==1 || panels.length!==1 || !panels[0].shadowRoot ||
        panels[0].closest(protectedSelector) || frame[0].closest(protectedSelector) ||
        !frame[0].shadowRoot?.querySelector('button[title="Toggle Component Inspector"]')) return;
    const panel=panels[0].shadowRoot;
    const rect=overlay.querySelector(":scope > svg:first-child > rect:first-child");
    const text=overlay.lastElementChild;
    if (!rect || rect.style.opacity!=="1" || rect.closest(protectedSelector) || !visible(rect) ||
        !text?.matches("div") || text.childElementCount!==2) return;
    function field(el) {
      if (!el || el.closest(protectedSelector) || !visible(el) || el.childNodes.length!==1 ||
          el.firstChild.nodeType!==3 || el.firstChild.length>512) return;
      const bounds=el.getBoundingClientRect();
      if (bounds.right<=0 || bounds.bottom<=0 || bounds.x>=innerWidth || bounds.y>=innerHeight) return;
      return el.firstChild.data.trim();
    }
    const files=panel.querySelectorAll('[title="File"]+span');
    let position,padding=0,via;
    if (files.length===1) {
      // Vue Tracer's focused selection has a 10 px border and hides its
      // hover label. Never read the stale text behind the visible panel.
      if (text.style.opacity!=="0" || rect.getAttribute("rx")!=="8" ||
          !panel.querySelector('button[title="Close"]')) return;
      const tree=panel.querySelectorAll('[title="Component Tree"]+span');
      const last=tree.length===1 && field(tree[0])?.split(">").at(-1)?.trim();
      if (!last || (last!==tag(target) && last!==info.components?.at(-1)?.name)) return;
      padding=10;
      position=field(files[0]);
      via="nuxt-devtools-inspect-panel";
    } else {
      if (files.length || panel.querySelector('[title="Component Tree"],button[title="Close"]') ||
          text.style.opacity!=="1" || rect.getAttribute("rx")!=="4" || !visible(text)) return;
      const name=text.firstElementChild;
      if (name?.hasChildNodes()) {
        const label=field(name);
        if (label!=="<"+tag(target)+">" &&
            (!info.components?.length || label!=="<"+info.components.at(-1).name+">")) return;
      }
      position=field(text.lastElementChild);
      via="vue-tracer-overlay";
    }
    const box=target.getBoundingClientRect(), drawn=rect.getBoundingClientRect();
    for (const key of ["x","y","width","height"]) {
      const expected=box[key]+(key==="x"||key==="y" ? -padding : 2*padding);
      const raw=rect.getAttribute(key);
      if (!raw || raw.length>32 || !Number.isFinite(Number(raw)) || Math.abs(Number(raw)-expected)>.5 ||
          Math.abs(drawn[key]-expected)>.5) return;
    }
    if (!position || !/\.vue:[1-9]\d{0,6}:[1-9]\d{0,6}$/.test(position) ||
        /[?#\\]|(^|\/)\.{1,2}\//.test(position) || sensitiveName(position)) return;
    const observed=source(position,"vue-tracer");
    // Require a complete relative path. Normalizing two unrelated absolute
    // paths to the same suffix is insufficient evidence.
    if (!observed || position!==observed.file+":"+observed.line+":"+observed.column) return;
    for (const live of [info.usage,info.template]) {
      if (live && live.file===observed.file && live.line===observed.line && live.column===observed.column &&
          live.line<=2000000 && live.column<=2000000 &&
          ["data-v-inspector","vue-tracer","vnode-inspector"].includes(live.via)) return {via,source:live};
    }
  }
  function targetEvidence(leaf,target) {
    let info={};
    try { info=componentsFor(leaf,target); } catch { /* DOM annotations are independent of renderer access. */ }
    info.sourceAnnotations=sourceAnnotations(target);
    try {
      const extra=passiveInspector(target,info);
      if (extra) info.nuxtInspector=extra;
    } catch { /* An unsupported panel must not discard stronger native evidence. */ }
    return info;
  }

  function hit(x,y) {
    let root = document, left=0, top=0, leaf, isolated=false;
    const scope = [];
    for (let depth=0;depth<6;depth++) {
      const current = root.elementFromPoint(x-left,y-top);
      if (!current || current === leaf) break;
      leaf = current;
      if (leaf.closest(protectedSelector) || leaf.isContentEditable) return {sensitive:true};
      if (leaf.shadowRoot && typeof leaf.shadowRoot.elementFromPoint === "function") {
        scope.push("shadow "+tag(leaf)); root=leaf.shadowRoot; continue;
      }
      if (tag(leaf) === "iframe") {
        let doc, same = false;
        try { doc = leaf.contentDocument; same = doc?.defaultView?.origin === origin; } catch { /* isolated */ }
        if (!same) { isolated=true; scope.push("iframe isolée"); break; }
        const rect = leaf.getBoundingClientRect();
        const styles = leaf.ownerDocument.defaultView.getComputedStyle(leaf);
        if (styles.transform !== "none" || Math.abs(rect.width-leaf.offsetWidth)>1 || Math.abs(rect.height-leaf.offsetHeight)>1) {
          return {reason:"uncertainGeometry"};
        }
        left+=rect.left+leaf.clientLeft; top+=rect.top+leaf.clientTop;
        scope.push("iframe "+(selectors(leaf)[0] || "même origine"));
        root=doc; continue;
      }
      break;
    }
    // Decorative SVG often has aria-hidden. It can still be the exact hit inside a button.
    if (!leaf || !visible(leaf,false)) return {reason:"noElement"};
    const target = isolated ? leaf : semantic(leaf);
    if (target.closest(protectedSelector) || target.matches("label") && target.control) return {sensitive:true};
    const box = el => {
      const r=el.getBoundingClientRect();
      return {x:r.x+left,y:r.y+top,width:r.width,height:r.height};
    };
    return {leaf,target,scope,isolated,box};
  }
  // A bounded, verified position among *element* children, never a DOM dump.
  // This is local to one observed document. A later render can replace a node.
  function nodePath(el) {
    if (el.getRootNode()!==document) return;
    const path=[];
    let budget=8192;
    for (let node=el; node!==document.documentElement; node=node.parentElement) {
      if (!node.parentElement || path.length===48) return;
      let index=1;
      for (let s=node.previousElementSibling; s; s=s.previousElementSibling) {
        if (--budget<=0) return;
        index++;
      }
      if (node.parentElement.children[index-1]!==node) return;
      path.push(index);
    }
    return path.length ? path.reverse() : undefined;
  }
  function columnTitle(cell) {
    const row=cell.parentElement, head=row.parentElement.parentElement?.tHead;
    if (!head || head.rows.length!==1 || row.cells.length>96) return;
    const labels=head.rows[0];
    if (labels.cells.length!==row.cells.length) return;
    for (const c of labels.cells) if (c.rowSpan!==1 || c.colSpan!==1) return;
    const header=labels.cells[cell.cellIndex];
    if (header?.matches('th:not([scope="row"]):not([scope="rowgroup"])')) return titleText(header);
  }
  // An explicit row heading is a caption. Other cells, including the first
  // ordinary data cell, are never used as labels for neighbouring targets.
  function tableCell(el,path) {
    const cell=el.closest("td,th"), row=cell?.parentElement, body=row?.parentElement;
    if (!cell || !body?.matches("tbody") || !row.matches("tr") || cell.cellIndex<0 ||
        row.sectionRowIndex<0 || row.cells.length>96) return;
    const table=body.parentElement;
    if (!table?.matches("table") || table!==el.closest("table")) return;
    const position={row:row.sectionRowIndex+1,column:cell.cellIndex+1};
    if (table.tBodies.length>1 || body.querySelector(':scope > tr > [rowspan]:not([rowspan="1"])')) return;
    for (const c of row.cells) if (c.colSpan!==1) return;
    if (path) {
      let depth=0;
      for (let node=el; node!==row; node=node.parentElement) depth++;
      position.rowPath=path.slice(0,-depth);
    }
    const headings=Array.from(row.cells).filter(c=>c.matches('th[scope="row"]'));
    if (headings.length===1) position.rowLabel=titleText(headings[0]);
    if (!position.rowLabel && visible(row)) position.rowLabel=caption(row.getAttribute("aria-label")) || caption(labelled(row));
    position.header=columnTitle(cell);
    return position;
  }
  // A role=button on <tr> can make it the semantic target. Its ordinal
  // describes the rendered tbody only, never a record ID or a source line.
  function tableRow(el) {
    if (!el.matches("table > tbody > tr") || el.parentElement.parentElement.tBodies.length!==1) return;
    const n=el.sectionRowIndex;
    if (n>=0 && n<8192 && el.parentElement.rows[n]===el) return n+1;
  }
  function identifiers(el,allowLabel) {
    const out={};
    for (const key of identifierNames) {
      const value=el.getAttribute(key);
      if (key==="data-testid" && value?.length>=35) {
        if (allowLabel && longTestID(value)) out[key]=value;
      } else if (stableID(value)) out[key]=value;
    }
    const aria=allowLabel && caption(el.getAttribute("aria-label"),65);
    if (aria) out["aria-label"]=aria;
    for (const key of ["aria-labelledby","aria-describedby","aria-controls","aria-haspopup"]) {
      if (Object.keys(out).length===6) break;
      const value=el.getAttribute(key);
      if (key==="aria-haspopup" ? /^(true|dialog|grid|listbox|menu|tree)$/.test(value||"") : reference(el,value))
        out[key]=value;
    }
    return Object.keys(out).length ? out : undefined;
  }
  // In Chrome's isolated world framework objects may be hidden. A few literal
  // parent IDs allow the agent to check the code in its existing workspace.
  function testAncestors(target) {
    const ids=[],matches=[];
    for (let p=target.parentElement,i=0; p && i<16 && ids.length<4; p=p.parentElement,i++) {
      if (p.matches("html,body,"+protectedSelector)) break;
      const id=p.getAttribute("data-testid");
      if (!id || ids.includes(id) || !(id.length<=34 ? stableID(id) : longTestID(id))) continue;
      ids.push(id);
      matches.push(attributeMatches(p,"data-testid",id));
    }
    if (ids.length) return {ancestorTestIDs:ids.reverse(),
      ancestorTestIDMatches:matches.every(Boolean) ? matches.reverse() : undefined};
  }
  function contextFor(el,label,allowLabel) {
    const result=[], used=new Set([label]), kinds=new Set();
    function add(kind,text) {
      text=caption(text);
      if (!text || used.has(text) || kinds.has(kind) || result.length===5) return;
      used.add(text); kinds.add(kind); result.push({kind,text});
    }
    const heading='h1,h2,h3,h4,h5,h6,[role="heading"]';
    function title(container,kind) {
      if (!visible(container)) return;
      const aria=caption(container.getAttribute("aria-label")) || labelled(container);
      if (aria) return aria;
      if (kind==="table") return titleText(container.caption);
      // Do not pick a heading belonging to a nested card, form or dialog.
      const accepted=heading+',legend,[data-slot="card-title"]';
      let budget=16, candidate;
      for (let item=container.firstElementChild; item && --budget>=0; item=item.nextElementSibling) {
        if (item===el) break;
        if (item.matches('header,[data-slot="card-header"]')) {
          for (let child=item.firstElementChild; child && --budget>=0; child=child.nextElementSibling) {
            if (child===el || child.contains(el)) break;
            if (child.matches(accepted)) candidate=child;
          }
        }
        if (item.contains(el)) break;
        if (item.matches(accepted)) candidate=item;
      }
      if (budget>=0 && candidate) return titleText(candidate);
    }
    if (allowLabel) {
      // Only a native button can have a label here. Other labelable fields
      // are protected. Avoid evaluating a component's own labels getter.
      if (el.matches("button")) {
        const proto=el.ownerDocument.defaultView.HTMLButtonElement.prototype;
        const labels=Object.getOwnPropertyDescriptor(proto,"labels")?.get?.call(el);
        if (labels?.length===1 && !labels[0].contains(el)) add("label",titleText(labels[0]));
      }
      add("label",labelled(el));
    }
    let nearest, insideTable=false;
    for (let p=el.parentElement,i=0; p && i<14 && result.length<5; p=p.parentElement,i++) {
      if (p.matches("html,body,"+protectedSelector)) break;
      const kind=p.matches('table,[role="grid"],[role="table"]') ? "table" :
        p.matches('dialog,[role="dialog"],[role="alertdialog"]') ? "dialog" :
        p.matches('form,fieldset,[role="form"]') ? "form" :
        p.matches('article,[role="article"],.card,[data-slot="card"]') ? "card" :
        p.matches('section,[role="region"]') ? "section" : undefined;
      if (kind==="table") insideTable=true;
      if (kind && !kinds.has(kind)) add(kind,title(p,kind));
      if (!nearest && !kind && !insideTable && i<3 && p.previousElementSibling?.matches(heading))
        nearest=p.previousElementSibling;
    }
    if (el.previousElementSibling?.matches(heading)) nearest=el.previousElementSibling;
    if (nearest && !insideTable) add("heading",titleText(nearest));
    // One immediately adjacent control in the same toolbar can disambiguate
    // repeated actions. Do not copy adjacent values, rows or field contents.
    if (!insideTable && el.matches(interactive) && !el.closest("form,fieldset")) {
      for (const other of [el.previousElementSibling,el.nextElementSibling]) {
        if (!other?.matches(interactive) || !visible(other) || other.closest(protectedSelector) ||
            other.querySelector(protectedSelector) || other.matches("label")) continue;
        add("neighbour",caption(other.getAttribute("aria-label")) || titleText(other));
      }
    }
    return result.length ? result : undefined;
  }
  // Record the relationship, never the description or tooltip body.
  function tooltip(el) {
    const ids=safe(el.getAttribute("aria-describedby"))?.split(" ").slice(0,3) || [];
    const linked=ids.map(id=>reference(el,id)).filter(Boolean);
    if (linked.some(item=>item.getAttribute("role")==="tooltip")) return "role=tooltip";
    if (el.getAttribute("title")?.trim()) return "title";
    if (el.hasAttribute("data-tooltip")) return "data-tooltip";
    if (linked.length) return "aria-describedby";
  }
  function textEvidence(el) {
    const tip=tooltip(el), view=el.ownerDocument.defaultView;
    let fallback;
    // Inline text often gets clipped by its immediate block. Only attribute
    // ancestor measurements when this is the sole, uninterrupted text branch.
    for (let node=el,depth=0; node && depth<=2; node=node.parentElement,depth++) {
      if (depth && (node.childElementCount!==1 || node.matches("body,html,form,table,tr") ||
          node.childNodes.length>8 || Array.from(node.childNodes).some(n=>n.nodeType===3 && n.data.trim()))) break;
      const css=view.getComputedStyle(node);
      const measured={depth,clientWidth:node.clientWidth,scrollWidth:node.scrollWidth,
        clientHeight:node.clientHeight,scrollHeight:node.scrollHeight};
      if (!Object.values(measured).every(n=>Number.isSafeInteger(n) && n>=0 && n<=1000000)) break;
      for (const key of ["overflowX","overflowY","textOverflow","whiteSpace"]) {
        const value=css[key];
        if (/^(visible|hidden|clip|auto|scroll|ellipsis|normal|pre|nowrap|pre-wrap|pre-line|break-spaces)$/.test(value))
          measured[key]=value;
      }
      const clamp=css.webkitLineClamp || css.lineClamp;
      if (/^[1-9]\d{0,2}$/.test(clamp||"")) measured.lineClamp=clamp;
      if (tip) measured.tooltip=tip;
      if (!depth) fallback=measured;
      const clipped=axis=>["clip","hidden"].includes(axis);
      if (measured.lineClamp || measured.textOverflow==="ellipsis" ||
          (clipped(measured.overflowX) && measured.scrollWidth>measured.clientWidth) ||
          (clipped(measured.overflowY) && measured.scrollHeight>measured.clientHeight)) return measured;
    }
    return fallback || (tip ? {tooltip:tip} : undefined);
  }
  function typography(el) {
    const hints=[];
    for (let i=0; i<Math.min(el.classList.length,40) && hints.length<4; i++) {
      const token=el.classList.item(i);
      if (/^(?:text-(?:[2-9]?xl|xs|sm|base|lg|(?:muted-|primary-|secondary-)?foreground|primary|secondary|muted|destructive|black|white|(?:neutral|gray|zinc|slate|stone|red|blue|green)-(?:[1-9]00|50|950))|font-(?:mono|sans|serif|light|normal|medium|semibold|bold)|leading-(?:\d{1,2}|none|tight|normal|relaxed)|tabular-nums)$/.test(token)) hints.push(token);
    }
    return hints.length ? hints : undefined;
  }
  function stylesFor(el,box) {
    const view = el.ownerDocument.defaultView;
    const computed = view.getComputedStyle(el), css = {};
    for (const key of ["width","height","color","backgroundColor","fontFamily","fontSize","fontWeight","lineHeight",
      "paddingTop","paddingRight","paddingBottom","paddingLeft","borderRadius","borderWidth","borderColor",
      "borderStyle","opacity","display","alignItems","alignSelf","justifyContent","gap","flexDirection","textAlign"]) {
      const value = safe(computed[key],100);
      if (value && !/url\s*\(/i.test(value)) css[key] = value;
    }
    const p = el.parentElement;
    if (!p || !visible(p)) return {css};
    const c=view.getComputedStyle(p), r=box(el);
    const layout = {parentCssPx:box(p),display:c.display,gap:c.gap,direction:c.flexDirection};
    if (c.display.includes("flex") || c.display.includes("grid")) {
      function gap(sibling) {
        if (!visible(sibling)) return;
        const b=box(sibling);
        if (b.y < r.y+r.height && r.y < b.y+b.height) return Math.max(b.x-r.x-r.width,r.x-b.x-b.width,0);
        if (b.x < r.x+r.width && r.x < b.x+b.width) return Math.max(b.y-r.y-r.height,r.y-b.y-b.height,0);
      }
      layout.previousGapPx = gap(el.previousElementSibling);
      layout.nextGapPx = gap(el.nextElementSibling);
    }
    return {css,layout};
  }
  // A diagnostic returns only technical states. No label, selector, style,
  // component name, route, or other page content crosses the bridge.
  function diagnose() {
    const center=hit(innerWidth/2,innerHeight/2);
    if (center.sensitive) return reply({reason:"sensitive"});
    if (center.reason) return reply({reason:center.reason});
    if (center.isolated) return reply({reason:"crossOrigin"});
    const visited=new Set(), found={vue:"unseen"}, score={};
    // At equal confidence keep the center. Only diagnostic statuses leave
    // this pass, never names, positions, paths or an adjacent marker.
    const rank={runtime:1,styles:2,template:3,tracer:4,inspector:4,center:5,devtools:6};
    const nearby={runtime:"runtime",styles:"nearbyStyles",template:"nearbyTemplate",tracer:"nearbyTracer",
      center:"nearby",devtools:"nearbyDevtools",inspector:"nearbyInspector"};
    function offer(kind,level,position) {
      if (rank[level]<=(score[kind]||0)) return;
      score[kind]=rank[level];
      found[kind]=position==="center" ? level : nearby[level];
    }
    function probe(sample,position) {
      const {leaf,target}=sample;
      if (!target || sample.isolated || sample.sensitive || visited.has(leaf)) return;
      visited.add(leaf);
      try {
        const info=targetEvidence(leaf,target);
        if (info.sourceAnnotations) offer("sourceAnnotation","template",position);
        const kind=info.framework;
        if (kind) {
          offer(kind,"runtime",position);
          if (info.template || info.ancestorAnnotation)
            offer(kind,info.template?.via==="vue-tracer" ? "tracer" : "template",position);
          const selected=info.components?.at(-1);
          if (selected && selected.via!=="react-sentry") {
            const tools=["vueDevTools","vueDevTools.file-name","react-devtools"].includes(selected.via);
            offer(kind,tools ? "devtools" : "center",position);
          }
          if (info.nuxt) offer("nuxt",info.nuxt.via==="nuxt-devtools" ? "devtools" :
            info.nuxt.via==="vue" ? "center" : "template",position);
          if (info.nuxtInspector) offer("nuxt","inspector",position);
        }
        if (!kind && (mountOf(target) || instanceOf(leaf) || target.closest("[data-v-app]")))
          offer("vue","runtime",position);
        if (kind!=="react" && (score.vue||0)<rank.styles) {
          // Prefer the control itself, then its inner hit, then an enclosing
          // element. The diagnostic never returns file names or scope IDs.
          const style=scopedStyles(leaf,target)?.[0];
          if (style) {
            offer("vue","styles",position);
            found.vueStyle=style.relation;
          }
        }
      } catch { /* Optional metadata can be absent or inaccessible. */ }
    }
    probe(center,"center");
    // Only the explicit diagnostic tries other visible, unprotected points.
    // These are never used as evidence for a user's marker.
    for (const [x,y] of [[.25,.25],[.75,.25],[.25,.75],[.75,.75],[.5,.2],[.5,.8],[.15,.5],[.85,.5]]) {
      try { probe(hit(x*innerWidth,y*innerHeight),"nearby"); }
      catch { /* An inaccessible sample cannot invalidate a verified one. */ }
    }
    // Drop the relation if a better Vue result won at another point.
    if (score.vue!==rank.styles) delete found.vueStyle;
    // A small island can be outside every sample. An ID alone proves nothing.
    if (!found.react) {
      const port=pagePorts.get(document);
      for (const id of ["root","__next","app","storybook-root"]) {
        const el=document.getElementById(id);
        if (!el || el.closest(protectedSelector)) continue;
        if (reactMount(el) || (port && !port.isConnected &&
            !port.dispatchEvent(new FocusEvent("foxpin-mount",{relatedTarget:el,cancelable:true})))) {
          found.react="runtime";
          break;
        }
      }
    }
    if (!found.react && document.querySelector('script[src*="/_next/static/"]') &&
        document.querySelector('next-route-announcer,#__next-route-announcer__,script#__NEXT_DATA__[type="application/json"]')) {
      found.react="runtime";
    }
    const mount=document.getElementById("__nuxt");
    if (found.vue==="unseen" && !found.react && (document.readyState==="loading" ||
        (mount && !mount.childElementCount && !own(mount,"__vue_app__")))) found.vue="loading";
    return reply({diagnostic:{dom:true,...found}});
  }
  // Storybook keeps the original iframe src when the selection changes. Match
  // the *live* preview URL with the manager, never an old src or a sidebar link.
  // The only new output is a bounded CSF id and which document owns this hit.
  function storybook(target,scope) {
    const direct=location.pathname.endsWith("/iframe.html");
    const nested=scope.length===1 && scope[0]==="iframe #storybook-preview-iframe";
    if (scope.length && (!nested || direct)) return;
    let doc=document;
    if (!direct) {
      const frame=document.getElementById("storybook-preview-iframe");
      if (!frame?.matches('#root iframe[data-is-storybook="true"]') || !visible(frame) ||
          frame.closest(protectedSelector) || document.querySelectorAll("#storybook-preview-iframe").length!==1 ||
          document.querySelectorAll('iframe[data-is-storybook="true"]').length!==1) return;
      doc=frame.contentDocument;
      if (!doc || doc.defaultView?.origin!==origin ||
          (request.since && doc.defaultView.performance.timeOrigin>request.since+30)) return;
      if (nested ? target.ownerDocument!==doc : !target.closest("#root") || target===frame) return;
    }
    const canvas=doc.getElementById("storybook-root");
    if (!canvas || canvas.closest(protectedSelector) || !visible(canvas) ||
        !doc.body.classList.contains("sb-show-main") || !doc.getElementById("storybook-docs")?.hidden ||
        doc.querySelectorAll("#storybook-root").length!==1 ||
        ((direct || nested) && (canvas===target || !canvas.contains(target)))) return;
    const current=doc.defaultView.location;
    if (current.origin!==origin || !current.pathname.endsWith("/iframe.html") ||
        current.search.length>4096 || location.search.length>4096) return;
    const preview=new URLSearchParams(current.search);
    if (preview.has("path") || preview.getAll("id").length!==1 || preview.getAll("viewMode").length!==1 ||
        preview.get("viewMode")!=="story") return;
    const id=preview.get("id");
    if (id.length>34 || !/^[a-z][a-z0-9]*(?:-[a-z0-9]+)*--[a-z][a-z0-9]*(?:-[a-z0-9]+)*$/.test(id) ||
        sensitiveName(id) || /\d{5}|[0-9a-f]{9}|(?:^|-)(?:sk|ghp|jwt|otp|key|auth|api)(?:-|$)/.test(id) ||
        caption(id,34)!==id) return;
    if (!direct) {
      const manager=new URLSearchParams(location.search);
      if (manager.has("id") || manager.has("viewMode") || manager.getAll("path").length!==1 ||
          manager.get("path")!=="/story/"+id) return;
    }
    return {id,context:direct ? "preview" : nested ? "iframe" : "manager"};
  }
  function normalizedPath() {
    let hide = false;
    if (/^\/(?:Users|home|private|Volumes|var)\//i.test(location.pathname)) return "/:id";
    return "/" + location.pathname.split("/").filter(Boolean).slice(0,12).map(s => {
      const redacted = hide || s.length > 32 || /^(?:\d+)$|[a-f0-9]{12,}|\d{6,}|[^a-zA-Z0-9._~-]/i.test(s) ||
        (s.length >= 16 && /\d/.test(s)) || /^(?:sk-|ghp_|github_pat_)/i.test(s) || !safe(s);
      hide = /^(?:invite|reset|auth|token|verify|share|callback|login|password|secret|activate|access|reset-password|magic-link|session|confirm)$/i.test(s);
      return redacted ? ":id" : s;
    }).join("/");
  }
  try {
    if (request.diagnostic===true) return diagnose();
    const web = {origin,path:normalizedPath(),viewport};
    if (region) {
      if (![region.x,region.y,region.width,region.height].every(Number.isFinite) ||
          region.x<0 || region.y<0 || region.width<=0 || region.height<=0 ||
          region.x+region.width>1.00001 || region.y+region.height>1.00001) return reply({reason:"uncertainGeometry"});
      const r = {x:region.x*innerWidth,y:region.y*innerHeight,width:region.width*innerWidth,height:region.height*innerHeight};
      const found = new Set();
      for (const fx of [0.1,0.5,0.9]) for (const fy of [0.1,0.5,0.9]) {
        const sample = hit(r.x+fx*r.width,r.y+fy*r.height);
        if (sample.sensitive) return reply({reason:"sensitive"});
        if (sample.target?.matches(interactive) && !sample.isolated) {
          const label = labelOf(sample.target).label;
          if (label) found.add(role(sample.target)+" "+label);
        }
      }
      web.regionCssPx=r; web.intersects=[...found].slice(0,5);
      return reply({web,documentStarted:performance.timeOrigin});
    }
    const sample = hit(u*innerWidth,v*innerHeight);
    if (sample.sensitive) return reply({reason:"sensitive"});
    if (sample.reason) return reply({reason:sample.reason});
    const {target,leaf,box,scope,isolated} = sample;
    const ancestors = [];
    for (let p=target.parentElement; p && ancestors.length<3 && tag(p)!=="html"; p=p.parentElement) {
      ancestors.push(tag(p)+(stableID(p.id) ? "#"+p.id : ""));
    }
    const dom = {tag:tag(target),role:role(target),leaf:tag(leaf),scope,ancestors,
      rectCssPx:box(target)};
    if (!isolated) {
      try { web.storybook=storybook(target,scope); } catch { /* Optional, never probe a foreign frame. */ }
      if (!scope.length) dom.nodePath=nodePath(target);
      dom.tableCell=tableCell(target,dom.nodePath);
      if (!dom.tableCell) dom.tableRow=tableRow(target);
      const allowLabel=!target.closest('[aria-hidden="true"]') &&
        (target.matches(interactive) || !dataColumn.test(dom.tableCell?.header||""));
      dom.identifiers=identifiers(target,allowLabel);
      Object.assign(dom,locate(target,allowLabel,dom.identifiers));
      if (allowLabel) Object.assign(dom,labelOf(target),testAncestors(target));
      dom.context=contextFor(target,dom.label,allowLabel);
      dom.evidence=textEvidence(target);
      if (target.hasAttribute("disabled") || target.getAttribute("aria-disabled")==="true") dom.disabled=true;
      if (target.getAttribute("aria-selected")==="true") dom.selected=true;
      Object.assign(web,stylesFor(target,box));
      dom.textClasses=typography(target);
      try { Object.assign(web,targetEvidence(leaf,target)); } catch { /* Renderer internals are optional. */ }
      if (web.framework!=="react" && !web.components?.length && !web.usage) {
        try { web.vueStyles=scopedStyles(leaf,target); } catch { /* Optional, independent of the DOM hit. */ }
      }
    } else Object.assign(dom,locate(target,false));
    if (pagePorts.size) {
      const current=hit(u*innerWidth,v*innerHeight);
      if (current.sensitive) return reply({reason:"sensitive"});
      if (current.isolated || current.target!==target || current.leaf!==leaf ||
          location.origin!==origin || location.pathname!==path) return reply({reason:"targetChanged"});
    }
    web.dom = dom;
    return reply({web,documentStarted:performance.timeOrigin,reason:isolated?"crossOrigin":undefined});
  } catch { return reply({reason:"invalidResponse"}); }
  finally {
    for (const port of pagePorts.values()) {
      try { if (port && !port.isConnected) port.dispatchEvent(new Event("foxpin-close")); } catch {}
    }
  }
})
