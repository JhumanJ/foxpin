import { build } from "esbuild";
import { resolve } from "node:path";
import { writeFile } from "node:fs/promises";

for (const major of [18,19]) {
  const modules = major === 18 ? "react18/node_modules" : "node_modules";
  for (const dev of [true,false]) {
    const {outputFiles} = await build({
      entryPoints:["pages/ReactEditor.tsx"],
      alias:{react:resolve(modules,"react"), "react-dom":resolve(modules,"react-dom")},
      jsx:"automatic", jsxDev:dev, bundle:true, write:false, minify:!dev,
      define:{"process.env.NODE_ENV":JSON.stringify(dev?"development":"production"),
        __VUE_OPTIONS_API__:"true",__VUE_PROD_DEVTOOLS__:"false",__VUE_PROD_HYDRATION_MISMATCH_DETAILS__:"false"}
    });
    const name="react"+major+"-"+(dev?"dev":"production");
    const html=`<!doctype html><html lang="fr"><head><meta charset="utf-8"><title>Foxpin · React ${major}</title>
    <style>body{margin:0;font:16px -apple-system}main{margin:80px}section{display:flex;gap:12px;align-items:center}
    button{display:inline-flex;align-items:center;gap:8px;padding:12px;border:0;border-radius:10px;font-weight:600}
    svg{fill:#ff541c}</style></head>
    <body><div id="root"></div><button id="plain">HTML</button>
    <script>${outputFiles[0].text.replaceAll("</script","<\\/script")}</script></body></html>`;
    await writeFile("dist/"+name+".html",html);
  }
}
