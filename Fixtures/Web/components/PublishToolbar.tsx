import { useState } from "react";
import { createPortal } from "react-dom";
import { PublishButton, PublishGlyph, SaveButton } from "./PublishButton";

export function PublishToolbar() {
  const [count, setCount] = useState(0);
  return <section>
    <PublishButton id="publish" onClick={() => setCount(count + 1)}><PublishGlyph /></PublishButton>
    <PublishButton id="second" onClick={() => setCount(count + 1)} />
    <SaveButton />
    <output id="count">{count}</output>
    <input defaultValue="SECRET_SHOULD_STAY_PRIVATE" />
    {createPortal(<button id="dialog">Valider</button>, document.body)}
  </section>;
}
