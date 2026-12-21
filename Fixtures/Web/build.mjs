import { build } from "esbuild";
import { parse, compileScript } from "@vue/compiler-sfc";
import { readFile, mkdir, writeFile } from "node:fs/promises";
import { basename } from "node:path";

await mkdir("dist",{recursive:true});
for (const dev of [true,false]) {
  const bundle = await build({
    stdin:{contents:`
      import { createApp, h } from "vue";
      import FormEditor from "./pages/FormEditor.vue";
      createApp(FormEditor).mount("#app");
      if (document.getElementById("peer")) {
        createApp({name:"PeerActions", render:()=>h("button","Options")}).mount("#peer");
      }
      const root=document.querySelector("#shadow").attachShadow({mode:"open"});
      root.innerHTML='<button data-testid="inside">Ombre</button>';
      window.finished=true;`,resolveDir:process.cwd()},
    plugins:[{name:"fixture-sfc",setup(b){
      b.onLoad({filter:/\.vue$/},async({path})=>{
        const file=basename(path);
        const relative = path.slice(process.cwd().length+1);
        const raw=await readFile(path,"utf8");
        // Simulate an existing source inspector only in development. The location is taken
        // from the real invoking template, not from the button's internal DOM.
        const input = dev ? raw.replace(/<BaseButton /g,(part,offset)=>{
          const prefix = raw.slice(0,offset);
          const line = prefix.split("\n").length;
          const column = offset-prefix.lastIndexOf("\n");
          return part+'data-v-inspector="'+relative+':'+line+':'+column+'" ';
        }) : raw;
        const {descriptor}=parse(input,{filename:file});
        const script=compileScript(descriptor,{id:file,inlineTemplate:true,isProd:!dev,genDefaultAs:"_component"});
        return {contents:script.content+(dev ? '\n_component.__file='+JSON.stringify("/Users/fixture/Project/"+relative)+";" : "")+"\nexport default _component;",loader:"js"};
      });
    }}],
    bundle:true,minify:!dev,write:false,
    define:{"process.env.NODE_ENV":JSON.stringify(dev?"development":"production"),__VUE_OPTIONS_API__:"true",__VUE_PROD_DEVTOOLS__:"false",__VUE_PROD_HYDRATION_MISMATCH_DETAILS__:"false"}
  });
  const html=`<!doctype html><html lang="fr"><head><meta charset="UTF-8"><title>Éditeur · Recette Foxpin</title>
  <style>
  *{box-sizing:border-box}body{margin:0;background:#fff2e4;color:#361b11;font:16px -apple-system,sans-serif}
  main{max-width:860px;margin:42px auto;padding:32px;background:white;border-radius:20px}
  small{color:#a92408;font-weight:650;letter-spacing:1.6px} h1{font-size:30px}
  section{display:flex;align-items:center;gap:14px;margin:22px 0}
  button{font:600 15px -apple-system,sans-serif;color:white;background:#a92408;display:inline-flex;
  align-items:center;gap:8px;height:44px;padding:0 16px;border:0;border-radius:10px;cursor:pointer}
  button:hover{background:#711e0b}#options,.pair button{background:#fff2e4;color:#361b11}output{font:bold 20px monospace}
  article{display:grid;place-items:center;height:72px;width:284px;border:2px dashed #ffad70;border-radius:14px;color:#82402b;background:#fff2e4;font-weight:500}
  input,[contenteditable]{padding:12px;border:1px solid #d9b8a5;border-radius:8px}
  #popover{position:fixed;z-index:3;top:72px;right:24px;padding:12px;background:#ffad70;border-radius:14px}
  iframe{width:205px;height:80px;margin-top:24px;border:1px solid #aaa}.below{margin-top:1100px;margin-bottom:200px}
  </style></head><body><div id="app"></div><script>${bundle.outputFiles[0].text.replaceAll("</script","<\\/script")}</script></body></html>`;
  await writeFile("dist/"+(dev?"dev":"production")+".html",html);
}
