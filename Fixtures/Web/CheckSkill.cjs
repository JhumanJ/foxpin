// Ground truth for the skill's read-only lookup. Parse synthetic source as text.
// Never import project code or use an observed string as a path or command.
const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const { readFileSync } = require("node:fs");
const { resolve } = require("node:path");
const { parse, babelParse } = require("@vue/compiler-sfc");

const skill = readFileSync(resolve(__dirname, "../../Skills/foxpin-feedback/SKILL.md"), "utf8");
const command = "foxpin inspect UUID {numeroRepere} --components --dom --json";
assert.ok(skill.includes("`" + command + "`"));
const binary = resolve(process.argv[2]);
const archive = resolve(__dirname, "../../build/Exemple");
const session = "18000000-1900-4000-8000-000000000003";
function inspect(number) {
  const data = execFileSync(binary, ["inspect", session, String(number), "--components", "--dom", "--json"], {
    cwd: __dirname, env: { FOXPIN_HOME: archive, HOME: archive, FOXPIN_LANGUAGE: "fr" }, timeout: 10000
  });
  const result = JSON.parse(data);
  assert.equal(result.number, number);
  return result;
}

const source = name => readFileSync(resolve(__dirname, "components", name), "utf8");
const syntax = text => babelParse(text, { sourceType: "module", plugins: ["typescript", "jsx"] }).program.body;
const body = text => syntax(text).find(n => n.declaration?.body).declaration.body.body
  .find(n => n.type === "ReturnStatement").argument;
const attr = (node, key) => node.openingElement.attributes.find(a => a.name?.name === key)?.value;
const children = node => node.children.filter(child => child.type === "JSXElement");
const position = (file, node) => [file, node.loc.start.line, node.loc.start.column + 1];
const observed = location => [location.file, location.line, location.column];

// React and Vue share the same route, test ID and label in this archive.
const [first, second, third] = [1, 2, 3].map(inspect);
assert.deepEqual([first, second, third].map(d => d.framework), ["react", "react", "vue"]);
assert.equal(new Set([first, second, third].map(d => d.path)).size, 1);
assert.deepEqual(first.dom.identifiers, third.dom.identifiers);

// Follow the actual JSX binding to the caller. The second marker has no
// browser usage. Its candidate must be derivable without the first marker.
const button = body(source("PublishButton.tsx"));
const prop = attr(button, "data-testid").expression.name;
assert.deepEqual(position("components/PublishButton.tsx", button), observed(first.template));
const actions = children(body(source("PublishToolbar.tsx")))
  .filter(node => node.openingElement.name.name === "PublishButton");
const findJSX = d => actions.filter(n => attr(n, prop)?.value === d.dom.identifiers["data-testid"])
  .map(node => position("components/PublishToolbar.tsx", node));
assert.deepEqual(findJSX(first), [observed(first.usage)]);
assert.deepEqual(findJSX(second), [["components/PublishToolbar.tsx", 8, 5]]);
assert.equal(second.usage, undefined);
assert.equal(second.template, undefined);

// Same visible label in a Vue slot and on the target. Find the opening tag.
const section = parse(source("PublishActions.vue")).descriptor.template.ast.children[0];
const calls = section.children.filter(n => n.tag === "BaseButton");
const literal = (n, key) => n.props.find(p => p.name === key)?.value?.content;
assert.equal(calls.filter(n => literal(n, "label") === third.dom.label).length, 2);
assert.deepEqual(calls.filter(n => literal(n, "data-testid") === third.dom.identifiers["data-testid"])
  .map(n => ["components/PublishActions.vue", n.loc.start.line, n.loc.start.column]), [observed(third.usage)]);

// A multiline v-for produces two instances at ONE call site.
const { descriptor } = parse(`<script setup>const items = [{key:"blue"},{key:"red"}]</script>
<template>
  <Tab v-for="item in items"
    :data-testid="\`tab-\${item.key}\`" />
</template>`);
const tab = descriptor.template.ast.children[0];
const [loop, binding] = tab.props;
const items = syntax(descriptor.scriptSetup.content)[0].declarations[0];
assert.equal(loop.forParseResult.source.content, items.id.name);
const { expressions: [member], quasis } = binding.exp.ast;
assert.equal(member.object.name, loop.forParseResult.value.content);
assert.equal(binding.arg.content, "data-testid");
assert.deepEqual(items.init.elements.map(element => {
  const key = element.properties.find(p => p.key.name === member.property.name).value.value;
  return [quasis[0].value.cooked + key + quasis[1].value.cooked, tab.loc.start.line];
}), [["tab-blue", 3], ["tab-red", 3]]);

// Ancestor context distinguishes two calls. Different DOM paths cannot
// assign either of the remaining two identical calls to a source line.
const list = body(`export function Gallery() {
  return <main>
    <section data-testid="east"><Action /></section>
    <section data-testid="west"><Action /></section>
    <section data-testid="pair">
      <Action />
      <Action />
    </section>
  </main>
}`);
const matches = dom => children(list).filter(s => attr(s, "data-testid").value === dom.ancestorTestIDs[0])
  .flatMap(s => children(s).map(n => n.loc.start.line));
assert.deepEqual(["east", "west", "pair", "pair"].map((id, i) =>
  matches({ ancestorTestIDs: [id], nodePath: [1, i + 1] })), [[3], [4], [6, 7], [6, 7]]);
console.log("Skill · CLI, Vue, JSX, appels répétés et ambigus vérifiés sur les sources synthétiques");

// The helper only runs from the trusted skill directory, reading one CLI result on stdin.
const { mkdtempSync, realpathSync, rmSync, writeFileSync, mkdirSync, symlinkSync, linkSync } = require("node:fs");
const { tmpdir } = require("node:os");
const { dirname } = require("node:path");
const helper = resolve(__dirname, "../../Skills/foxpin-feedback/sources.py");
function lookup(cwd, record) {
  return JSON.parse(execFileSync("python3", ["-I", "-S", helper], {
    cwd, input: JSON.stringify(record), timeout: 5000, stdio: ["pipe", "pipe", "pipe"]
  }));
}
const vue = lookup(__dirname, third);
assert.equal(vue.number, third.number);
assert.deepEqual(vue.tagCandidates[0].possibleDefinitions, ["components/BaseButton.vue"]);
assert.equal(vue.tagCandidates[0].line, third.usage.line);
const jsx = lookup(__dirname, first);
assert.deepEqual(jsx.tagCandidates.filter(t => t.via.includes("usage")).map(t => t.tag), ["PublishButton"]);

const testRoot = realpathSync(mkdtempSync(resolve(tmpdir(), "foxpin-project-")));
const project = resolve(testRoot, "app");
function write(file, content) {
  const full = resolve(project, file);
  mkdirSync(dirname(full), { recursive: true });
  writeFileSync(full, typeof content === "string" ? content : JSON.stringify(content));
}
try {
  // No tracer annotations. Look up only the clicked component's host and
  // the actual import in its possible owner, including a renamed import.
  const view="client/atelier/Workshop.vue", card="client/atelier/Sheet.vue";
  write(view, [
    "<script setup>", "import RecordPanel from './Sheet.vue'", "</script>",
    "<template>", "  <main><header><h1><span>Question</span></h1></header>",
    "    <RecordPanel />", "    <span>Autre</span></main>", "</template>"
  ].join("\n"));
  write(card, "<template>\n  <article>\n    <h2>{{ title }}</h2>\n  </article>\n</template>");
  const component = (name,file) => ({name,definition:{file,via:"type.__file"}});
  const workshop=component("Workshop",view);
  const selection={number:3,framework:"vue",storybook:{id:"demo-sheet--default",context:"preview"},
    components:[{...workshop,ownerCandidate:true},component("Sheet",card)],dom:{tag:"h2",selector:"h2",unique:true}};
  const candidates = item => lookup(project,item).tagCandidates.filter(c =>
    c.via.includes("ownerImport") || c.via.includes("componentTag"));
  assert.deepEqual(candidates(selection).map(c=>[c.file,c.line,c.column,c.tag,c.via]),[
    [view,6,5,"RecordPanel",["ownerImport"]],[card,3,5,"h2",["componentTag"]]
  ]);
  const title={...selection,number:4,components:[workshop],dom:{tag:"span",selector:"h1 > span",unique:true}};
  assert.deepEqual(candidates(title).map(c=>[c.file,c.line,c.column]),[[view,5,21]]);
  assert.deepEqual(candidates({...title,dom:{...title.dom,unique:false}}),[]);
  assert.deepEqual(candidates({...title,components:[{name:"Workshop"}]}),[]);
  assert.deepEqual(candidates({...selection,framework:"react"}),[]);
  assert.deepEqual(candidates({...selection,components:[workshop,component("Sheet",card)]}).map(c=>c.tag),["h2"]);
  write(view,"<script setup>import Box from './Sheet.vue'</script>\n<template>\n<Box/>\n<Box/>\n</template>");
  assert.deepEqual(candidates(selection).map(c=>c.line),[3,4,3]);
  write(view,"<script setup>import Box from './Unknown.vue'</script>\n<template><Box/></template>");
  assert.deepEqual(candidates(selection).map(c=>c.tag),["h2"]);
  write(card,"<template><h2>Un</h2><h2>Deux</h2></template>");
  assert.deepEqual(candidates(selection),[]);
  console.log("Skill · appel importé sous alias, balise et sélecteur Vue, lignes multiples conservées");

  // Repeated native tags within one verified SFC. A DOM index cannot identify
  // a template line when slots, conditional rendering or loops are involved.
  write(view, [
    "<template>", "<main><header><h1>",
    "  <span><Icon /></span>", "  <span>{{ heading }}</span>", "</h1>",
    '  <p class="leading-5">Intro</p>', "</header>",
    '<section><header><p class="leading-4">Details</p></header></section>',
    "<span>{{ note }}</span>", "</main>", "</template>"
  ].join("\n"));
  const heading = {...title,dom:{tag:"span", unique:false, ancestors:["h1","header","main"],
    labelSource:"text", label:"Overview", nodePath:[1, 1, 1]}};
  assert.deepEqual(candidates(heading).map(c=>[c.line,c.column,c.via]),
    [[4,3,["componentTag","domAncestors","textBinding"]]]);
  const intro = {...title,dom:{tag:"p",selector:"header > p",unique:true,
    ancestors:["header","main","div#app"],textClasses:["leading-5"]}};
  assert.deepEqual(candidates(intro).map(c=>[c.line,c.via]),[[6,["componentTag","domAncestors","textClasses"]]]);
  assert.deepEqual(candidates({...intro,dom:{...intro.dom,textClasses:["leading-4"]}}).map(c=>c.line),[6,8]);
  write(card, [
    "<template>", "<dl>", '  <dd class="font-bold text-red-700">{{ total }}</dd>',
    '  <dd class="text-red-700">{{ last }}</dd>', "</dl>", "</template>"
  ].join("\n"));
  const amount = {...selection,dom:{tag:"dd",unique:true,selector:"section[aria-label='Summary'] dd",
    ancestors:["dl","section"],textClasses:["font-bold","text-red-700"]}};
  assert.deepEqual(candidates(amount).map(c=>[c.file,c.line,c.column]),[[card,3,3]]);
  assert.deepEqual(lookup(resolve(project,"client"),amount).tagCandidates.map(c=>[c.file,c.line]),
    [["atelier/Sheet.vue",3]]);
  assert.deepEqual(candidates({...amount,dom:{...amount.dom,textClasses:["text-red-700"]}}).map(c=>c.line),[3,4]);
  write(card, '<template>\n<span>Alpha</span>\n<span>Beta</span>\n</template>');
  const literal={...selection,dom:{tag:"span",labelSource:"text",label:"Beta"}};
  assert.deepEqual(candidates(literal).map(c=>[c.line,c.via]),[[3,["componentTag","literalText"]]]);
  assert.deepEqual(candidates({...literal,dom:{...literal.dom,labelSource:"aria-label"}}),[]);
  assert.deepEqual(candidates({...literal,template:{file:card,line:2,column:1}}),[]);
  assert.ok(!JSON.stringify(lookup(project,literal)).includes("Beta"));
  console.log("Skill · balises Vue répétées, indices contradictoires, texte et racine du client vérifiés");

  const nuxt = { number: 2, components: [{ name: "AppGrid" }], dom: {
    identifiers: { "data-testid": "grid-toggle" }, ancestorTestIDs: ["container"]
  }};
  const scope = "app/components/Grid.vue";
  const page = "app/pages/Overview.vue";
  const grid = "<template><button /></template>";
  write(scope, grid);
  write("app/components/Old.vue", grid);
  write("app/components/Collection.vue", grid);
  write("app/components/Control.vue", grid);
  write("node_modules/@example/ui/Button.vue", grid);
  write(page, [
    "<script setup>",
    "import { AppGrid as DisplayGrid } from '#components'",
    "import LocalGrid from '@/components/Control.vue'",
    "const ignore = '<AppGrid />'",
    "</script>", "<template>",
    '<main data-testid="container">',
    '<!-- <AppGrid /> -->',
    '<DisplayGrid data-testid="grid-toggle" />',
    '<LazyAppGrid v-for="row in rows" />',
    "<app-grid />",
    "<LocalGrid />",
    "<UButton />",
    "<AppCollection />",
    "</main>", "</template>"
  ].join("\n"));
  // No catalogue or plugin. Explicit imports remain useful and auto-imports remain uncertain.
  const input = { ...nuxt, components: [...nuxt.components, {name:"LocalGrid"}, {name:"UButton"}, {name:"AppCollection"}] };
  let report = lookup(project, input);
  const picked = (tag) => report.tagCandidates.find(row => row.tag === tag);
  assert.equal(picked("DisplayGrid").possibleDefinitions, undefined);
  assert.deepEqual(picked("LocalGrid").possibleDefinitions, ["app/components/Control.vue"]);
  assert.equal(picked("main").via[0], "ancestor");
  const annotations = lookup(project, {number:8, sourceAnnotations:[
    { depth:0, source:{via:"data-tsd-source", file:page, line:9, column:1} },
    { depth:1, source:{via:"data-insp-path", file:page, line:7, column:1} },
    { depth:0, source:{via:"data-insp-path", file:page, line:10, column:7} },
    { depth:0, source:{via:"unknown", file:page, line:12, column:1} }
  ]});
  assert.deepEqual(annotations.tagCandidates.map(t => [t.line, t.via]),
    [[9,["targetAnnotation"]], [7,["ancestorAnnotation"]]]);
  write(".nuxt/components.d.ts", [
    "export const AppGrid: typeof import('../app/components/Grid.vue')['default']",
    "export const LazyAppGrid: LazyComponent<typeof import('../app/components/Grid.vue')['default']>",
    "export const LocalGrid: typeof import('../app/components/Old.vue')['default']",
    "export const AppGrid: typeof import('../app/components/Removed.vue')['default']",
    "export const UButton: typeof import('../node_modules/@example/ui/Button.vue')['default']"
  ].join("\n"));
  write(".nuxt/types/components.d.ts", [
    "interface _GlobalComponents {",
    '  "AppGrid": import("../../app/components/Grid.vue").default',
    "}"
  ].join("\n"));
  write(".nuxt/components.json", [
    {pascalName:"AppCollection", filePath:resolve(project, "app/components/Collection.vue")},
    {pascalName:"AppGrid", filePath:resolve(project, scope)},
    {pascalName:"AppGrid", filePath:"../../outside.vue"}
  ]);
  report = lookup(project, input);
  assert.equal(report.limited, false);
  assert.deepEqual(picked("DisplayGrid").possibleDefinitions, [scope]);
  assert.deepEqual(picked("LazyAppGrid").possibleDefinitions, [scope]);
  assert.equal(picked("LazyAppGrid").repeat, true);
  assert.deepEqual(picked("app-grid").possibleDefinitions, [scope]);
  assert.deepEqual(picked("UButton").possibleDefinitions, ["node_modules/@example/ui/Button.vue"]);
  assert.deepEqual(picked("AppCollection").possibleDefinitions, ["app/components/Collection.vue"]);
  assert.deepEqual(picked("LocalGrid").possibleDefinitions, ["app/components/Control.vue"]);
  assert.deepEqual(report.tagCandidates.filter(c => c.via.includes("attribute")).map(c => [c.file,c.line]), [[page,9]]);
  assert.ok(!JSON.stringify(report).includes("Removed"));
  assert.deepEqual(report.definitionCandidates.find(c => c.name === "AppGrid").via,
    [".nuxt/components.d.ts", ".nuxt/components.json", ".nuxt/types/components.d.ts"]);
  // A stale but existing file remains a separate hypothesis.
  write(".nuxt/types/components.d.ts", "AppGrid: typeof import('../../app/components/Old.vue')['default']");
  report = lookup(project, nuxt);
  assert.deepEqual(picked("DisplayGrid").possibleDefinitions, [scope, "app/components/Old.vue"]);

  const storyFile = "examples/Grid.stories.tsx";
  const story = { number: 3, storybook: { id: "gallery--items", context: "iframe" }, dom: {
    identifiers: {"data-testid":"grid-toggle", "aria-label":"Documents"}
  }};
  const csf = [
    "import Grid from '../app/components/Grid.vue'",
    "export default { title: 'Gallery', component: Grid }",
    "// export const Ignored = {}",
    "export const Items = () => <><Grid /><Grid /></>",
    'export const Unrelated = () => <Grid data-testid="grid-toggle" />',
  ].join("\n");
  write(storyFile, csf);
  report = lookup(project, story);
  assert.deepEqual(report.storyCandidates, [
    { file:storyFile, line:4, exportName:"Items", component:"Grid", via:["csf"] }
  ]);
  assert.equal(report.tagCandidates.filter(c => c.file === storyFile && c.tag === "Grid").length, 2);
  assert.equal(report.tagCandidates.filter(c => c.file === storyFile && c.tag === "Grid")[1].column, 38);
  const id = story.storybook.id;
  const indexed = {type:"story", id, importPath:"./" + storyFile, args:{value:"DO_NOT_RETURN"}};
  write("storybook-static/index.json", {v:5,entries:{[id]:indexed}});
  write("storybook-static/manifests/components.json", {components:{gallery:{
    id:"gallery", name:"Grid", path:"./" + storyFile, stories:[{id, snippet:"DO_NOT_RETURN"}]
  }}});
  report = lookup(project, story);
  assert.deepEqual(report.storyCandidates[0].via, ["csf", "index", "manifest"]);
  assert.ok(!JSON.stringify(report).includes("DO_NOT_RETURN"));
  assert.equal(report.definitionCandidates.find(c => c.name === "Grid").file, scope);
  assert.equal(lookup(project, {...story,storybook:{id,context:"preview"}}).storyCandidates.length, 1);
  const manager = lookup(project, {...story,storybook:{id,context:"manager"}});
  assert.equal(manager.storyCandidates.length + manager.tagCandidates.length + manager.definitionCandidates.length, 0);
  for (const bad of ["gallery--items&args=secret", "auth--login", "gallery--items#anything", "gallery--a--b"]) {
    assert.equal(lookup(project, {...story,storybook:{id:bad,context:"iframe"}}).tagCandidates.length, 0);
  }
  write(storyFile, csf.replace("Items", "Deleted"));
  assert.equal(lookup(project, story).storyCandidates.length, 0);
  write(storyFile, csf.replace("Gallery", "Different"));
  assert.equal(lookup(project, story).storyCandidates.length, 0);
  write(storyFile, csf);
  write("other/Grid.stories.tsx", csf);
  assert.equal(lookup(project, story).storyCandidates.length, 2);
  const auto = lookup(project, {...story,storybook:{id:"examples-grid--items",context:"preview"}});
  assert.equal(auto.storyCandidates.length, 0);
  write(storyFile, csf.replace("title: 'Gallery', ", ""));
  assert.deepEqual(lookup(project, {...story,storybook:{id:"examples-grid--items",context:"preview"}})
    .storyCandidates[0].via, ["csf", "filename"]);

  // Untrusted markers, index paths, hard links and symlinks may not escape the project.
  const leak = '<template><AppGrid data-testid="grid-toggle" /></template>';
  write("../outside/Outside.vue", leak);
  write("creDential/Button.vue", leak);
  write("components/Secret.vue", leak);
  write("components/Large.vue", leak + " ".repeat(530000));
  write("json.py", "raise RuntimeError('must never import workspace code')");
  write("sitecustomize.py", "raise RuntimeError('must never import workspace code')");
  symlinkSync(resolve(testRoot, "outside"), resolve(project, "external"));
  symlinkSync(resolve(testRoot, "outside/Outside.vue"), resolve(project, "Symlink.vue"));
  linkSync(resolve(testRoot, "outside/Outside.vue"), resolve(project, "Hardlink.vue"));
  const names = ["../outside/Outside.vue","external/Outside.vue","Symlink.vue","Hardlink.vue",
    "components/Secret.vue","creDential/Button.vue","components/Large.vue","https://example.invalid/Grid.vue"];
  write(".nuxt/components.json", names.map(filePath => ({pascalName:"AppGrid",filePath})));
  report = lookup(project, nuxt);
  assert.equal(report.limited, true);
  assert.doesNotMatch(JSON.stringify(report), /Outside|external|Symlink|Hardlink|Secret|creDential|Large|https|DO_NOT_RETURN/);
  assert.throws(() => lookup(project, {...story, warnings:["sensitive"]}));
  assert.throws(() => lookup(project, {...story, extra: "x".repeat(132000)}));
  console.log("Skill · Nuxt, auto-imports, alias, Lazy, Storybook CSF, index et manifeste, ambiguïtés et chemins vérifiés");
} finally {
  rmSync(testRoot, {recursive:true, force:true});
}
