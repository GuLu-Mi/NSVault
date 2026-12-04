// A single desktop listbox for the region and currency fields in the record editor.
export function createPicker(menu) {
  let current, options = [], active = 0, commit;
  let search = '', lastKey = 0;

  function highlight(index) {
    active = Math.max(0, Math.min(options.length - 1, index));
    for (const [i, row] of Array.from(menu.children).entries()) {
      row.classList.toggle('highlight', i === active);
    }
    const row = menu.children[active];
    menu.setAttribute('aria-activedescendant', row.id);
    row.scrollIntoView({block:'nearest'});
  }

  function close(restore = true) {
    if (!current) return;
    const trigger = current;
    current = null;
    trigger.setAttribute('aria-expanded', 'false');
    menu.hidePopover();
    if (restore) trigger.focus({preventScroll:true});
  }

  function position() {
    if (!current) return;
    const r = current.getBoundingClientRect();
    const gutter = 8, below = innerHeight - r.bottom - gutter, above = r.top - gutter;
    menu.style.width = Math.min(innerWidth - 2*gutter, Math.max(r.width, 170)) + 'px';
    const up = below < Math.min(menu.scrollHeight + 4, 270) && above > below;
    menu.style.maxHeight = Math.max(40, Math.min(270, (up ? above : below) - 4)) + 'px';
    menu.style.left = Math.max(gutter, Math.min(r.right - menu.offsetWidth, innerWidth - gutter - menu.offsetWidth)) + 'px';
    menu.style.top = (up ? r.top - menu.offsetHeight - 4 : r.bottom + 4) + 'px';
  }

  function choose(index) {
    const value = options[index].value;
    const apply = commit;
    close();
    apply(value);
  }

  function open(trigger, items, selected, apply) {
    if (current === trigger) { close(); return; }
    close(false);
    if (!items.length) return;
    current = trigger;
    options = items;
    commit = apply;
    search = '';
    menu.setAttribute('aria-labelledby', document.getElementById(trigger.id+'Label') ? trigger.id+'Label' : trigger.id);
    menu.replaceChildren(...items.map(({value, label, detail}, i) => {
      const row = document.createElement('div');
      row.id = menu.id + '-choice-' + i;
      row.setAttribute('role','option');
      row.setAttribute('aria-selected', String(value === selected));
      row.textContent = label;
      if (detail && detail.toLocaleLowerCase() !== label.toLocaleLowerCase()) {
        const caption = document.createElement('small');
        caption.textContent = detail;
        row.append(caption);
        row.setAttribute('aria-label', label);
      }
      row.onclick = () => choose(i);
      return row;
    }));
    trigger.setAttribute('aria-expanded','true');
    menu.showPopover();
    position();
    menu.focus({preventScroll:true});
    highlight(items.findIndex(item => item.value === selected));
  }

  menu.addEventListener('keydown', event => {
    switch (event.key) {
      case 'ArrowDown': highlight(active + 1); break;
      case 'ArrowUp': highlight(active - 1); break;
      case 'Home': highlight(0); break;
      case 'End': highlight(options.length - 1); break;
      case 'Enter': case ' ': choose(active); break;
      case 'Escape': close(); break;
      case 'Tab': close(); return;
      default: {
        if (event.key.length !== 1 || event.ctrlKey || event.metaKey || event.altKey) return;
        const now = performance.now();
        search = (now - lastKey < 650 ? search : '') + event.key.toLowerCase();
        lastKey = now;
        const match = options.findIndex(item => item.label.toLowerCase().startsWith(search));
        if (match >= 0) highlight(match);
      }
    }
    event.preventDefault();
    event.stopPropagation();
  });
  document.addEventListener('pointerdown', event => {
    if (current && !menu.contains(event.target) && !current.contains(event.target)) close(false);
  }, true);
  menu.closest('dialog')?.addEventListener('close', () => close(false));
  window.addEventListener('resize', position);
  document.addEventListener('scroll', event => { if (event.target !== menu) position(); }, true);

  return (id, getOptions, getValue, onChange) => {
    const button = document.getElementById(id);
    button.setAttribute('aria-controls',menu.id);
    button.onclick = () => open(button, getOptions(), getValue(), onChange);
    button.onkeydown = event => {
      if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
        event.preventDefault();
        open(button, getOptions(), getValue(), onChange);
      }
    };
  };
}
