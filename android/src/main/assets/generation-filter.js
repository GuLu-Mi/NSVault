// An empty selection and selecting both generations include the entire catalog.
export function generationFilter(host, onChange) {
  const selected = new Set();
  const buttons = [1, 2].map(gen => {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = 'NS' + gen;
    button.setAttribute('aria-pressed', 'false');
    button.onclick = () => {
      if (selected.has(gen)) selected.delete(gen);
      else selected.add(gen);
      button.setAttribute('aria-pressed', String(selected.has(gen)));
      onChange();
    };
    return button;
  });
  host.replaceChildren(...buttons);
  return {
    get value() { return selected.size === 1 ? selected.values().next().value : 0 },
    reset() {
      selected.clear();
      for (const button of buttons) button.setAttribute('aria-pressed', 'false');
    }
  };
}
