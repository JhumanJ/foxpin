import { forwardRef, memo } from "react";

export function PublishButton({id, children, onClick}) {
  return <button data-testid={id} aria-label="Publier" onClick={onClick}>{children}Publier</button>;
}
PublishButton.displayName = "PublishButton";

const Saved = memo(forwardRef(function SaveButton(_, ref) {
  return <button ref={ref} data-testid="save">Sauver</button>;
}));

export { Saved as SaveButton };

export function PublishGlyph() {
  return <svg width="20" height="20" aria-hidden="true"><path d="M0 0H20V20H0Z" /></svg>;
}
