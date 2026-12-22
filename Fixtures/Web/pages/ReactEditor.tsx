import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { forwardRef, version } from "react";
import { createApp, h } from "vue";
import { PublishToolbar } from "../components/PublishToolbar";
import { PublishButton } from "../components/PublishButton";
import { AccountNumber } from "../components/AccountNumber";
import { BankCell } from "../components/BankCell";

function ReactEditor() {
  return <main><PublishToolbar /></main>;
}

const root = createRoot(document.querySelector("#root"));
flushSync(() => root.render(<ReactEditor />));
window.fixtureVersion = version;

// A second, real renderer on the same document. Mount only for the mixed-page checks.
window.addVueIsland = () => {
  const island = document.createElement("aside");
  document.body.appendChild(island);
  createApp({
    name: "VueIsland",
    render: () => h("button", { id: "vue-island", style: "position:fixed;left:72%;top:72%;width:6%;height:6%" }, "Vue")
  }).mount(island);
};

const Hidden = forwardRef(function x(_, ref) { return <button id="masked" ref={ref}>Lire</button>; });
const Styled = forwardRef((_, ref) => <button id="styled" ref={ref}>Écrire</button>);
Styled.displayName = "Styled(button)";
function RowActions() {
  return <aside><Hidden /><Styled /></aside>;
}
RowActions.displayName = "RowActions";

window.mountTable = () => flushSync(() => root.render(
  <><table style={{color:"rgb(12, 12, 12)", font:"12px/16px monospace", margin:50}}>
    <thead><tr><th>Référence</th><th>Code</th></tr></thead>
    <tbody>{[1,2].map(n => <tr key={n}><td><AccountNumber /></td><td><BankCell /></td></tr>)}</tbody>
  </table><RowActions /></>
));

// Four separate renderings of one JSX call. Only two have a section name.
function RepeatedActions() {
  return <main>{["Brouillons", "Publications", null, null].map((title, index) =>
    <section key={index}>
      {title && <h2>{title}</h2>}
      <PublishButton id="repeat" />
    </section>
  )}</main>;
}
window.mountRepeated = () => flushSync(() => root.render(<RepeatedActions />));
