// The demo on the product page: a small model of the real BarBarMan panel.
//
// BarBarMan's icon in the menu bar opens and closes the panel. Typing filters the items (pinyin
// too, on the Chinese page); the arrow keys move the selection and Return opens it. Opening an
// item closes the panel, puts the item next to BarBarMan's icon for a moment and shows its own
// menu, the way the app does with its genuine click. The style buttons mirror PanelStyle.
//
// Without this script the page still shows the panel as a still picture.
(() => {
  'use strict';

  const stage = document.querySelector('[data-demo]');
  if (!stage) return;

  const glyph = stage.querySelector('[data-glyph]');
  const tilesEl = stage.querySelector('[data-tiles]');
  const search = stage.querySelector('[data-search]');
  const tiles = [...stage.querySelectorAll('.tile')];
  const empty = stage.querySelector('[data-empty]');
  const popmenu = stage.querySelector('[data-popmenu]');
  const temp = stage.querySelector('[data-temp]');
  const tempUse = temp.querySelector('use');
  const styleSwitch = document.querySelector('[data-style-switch]');
  const styleButtons = [...document.querySelectorAll('[data-style-btn]')];

  let open = stage.classList.contains('is-open');
  let selected = null;
  let menuTile = null;
  // Only a mouse or a keyboard should put the cursor in the search field: on a phone that would
  // pull up the on-screen keyboard and move the page.
  let lastPointerType = 'mouse';

  // MARK: Searching & selection

  const searchKeys = new Map(tiles.map((tile) => [
    tile,
    `${tile.dataset.keys || ''} ${tile.textContent || ''}`.toLowerCase().split(/\s+/).filter(Boolean),
  ]));
  const visibleTiles = () => tiles.filter((tile) => !tile.hidden);
  const usesSearch = () => stage.dataset.style !== 'bar';

  function select(tile) {
    if (selected === tile) return;
    if (selected) selected.classList.remove('is-selected');
    selected = tile;
    if (selected) selected.classList.add('is-selected');
  }

  function applyFilter() {
    const query = search.value.toLowerCase().replace(/\s+/g, '');
    let shown = 0;
    for (const tile of tiles) {
      const hit = query === '' || searchKeys.get(tile).some((key) => key.includes(query));
      tile.hidden = !hit;
      if (hit) shown += 1;
      else if (tile === selected) select(null);
    }
    empty.hidden = shown !== 0;
    if (shown === 0) empty.textContent = (empty.dataset.template || '').replace('%@', search.value.trim());
    // As in the app, the first match is selected while there is a query, so Return opens it.
    if (query !== '' && selected === null && shown > 0) select(visibleTiles()[0]);
  }

  function resetSearch() {
    search.value = '';
    select(null);
    applyFilter();
  }

  /// Tiles per row: ↑ and ↓ move a whole row in the grid.
  function columns() {
    if (stage.dataset.style !== 'grid') return 1;
    return getComputedStyle(tilesEl).gridTemplateColumns.split(' ').filter(Boolean).length || 1;
  }

  function moveSelection(delta) {
    const visible = visibleTiles();
    if (visible.length === 0) return;
    const index = visible.indexOf(selected);
    if (index === -1) select(visible[0]);
    else select(visible[Math.min(Math.max(index + delta, 0), visible.length - 1)]);
  }

  // MARK: The panel

  function setOpen(next, { focus = false } = {}) {
    if (next !== open) {
      open = next;
      stage.classList.toggle('is-open', open);
      glyph.setAttribute('aria-expanded', String(open));
      if (!open) {
        resetSearch();
        if (stage.contains(document.activeElement) && document.activeElement !== glyph) glyph.focus({ preventScroll: true });
      }
    }
    if (open && focus) {
      if (usesSearch()) search.focus({ preventScroll: true });
      else (visibleTiles()[0] || glyph).focus({ preventScroll: true });
    }
  }

  // MARK: The item's own menu

  function positionMenu() {
    if (!menuTile) return;
    const stageRect = stage.getBoundingClientRect();
    const anchor = temp.getBoundingClientRect();
    const margin = 8;
    const left = anchor.left - stageRect.left + anchor.width / 2 - popmenu.offsetWidth / 2;
    popmenu.style.left = `${Math.min(Math.max(left, margin), stageRect.width - popmenu.offsetWidth - margin)}px`;
    popmenu.style.top = `${anchor.bottom - stageRect.top + 3}px`;
    popmenu.style.right = 'auto';
  }

  function openItem(tile, { focus = false } = {}) {
    closeMenu();
    setOpen(false);
    menuTile = tile;
    tile.classList.remove('is-new');

    const rows = (tile.dataset.menu || '').split('|').filter(Boolean).map((label) => {
      const row = document.createElement('button');
      row.type = 'button';
      row.className = 'popmenu-row';
      row.setAttribute('role', 'menuitem');
      row.textContent = label;
      return row;
    });
    popmenu.replaceChildren(...rows);

    tempUse.setAttribute('href', tile.dataset.icon || '#d-music');
    temp.hidden = false;
    popmenu.hidden = false;
    stage.classList.add('has-menu');
    positionMenu();
    if (focus && rows[0]) rows[0].focus({ preventScroll: true });
  }

  function closeMenu({ focus = false } = {}) {
    if (!menuTile) return;
    menuTile = null;
    popmenu.hidden = true;
    popmenu.replaceChildren();
    temp.hidden = true;
    stage.classList.remove('has-menu');
    if (focus) glyph.focus({ preventScroll: true });
  }

  // A click made with the keyboard (Return or Space on a button) has no pointer and detail 0.
  const wantsFocus = (event) => event.detail === 0 || lastPointerType === 'mouse';

  // MARK: Events

  document.addEventListener('pointerdown', (event) => { lastPointerType = event.pointerType || 'mouse'; }, true);

  glyph.addEventListener('click', (event) => {
    closeMenu();
    setOpen(!open, { focus: wantsFocus(event) });
  });

  search.addEventListener('input', applyFilter);

  for (const tile of tiles) {
    tile.addEventListener('click', (event) => openItem(tile, { focus: event.detail === 0 }));
    tile.addEventListener('pointerenter', (event) => {
      if (event.pointerType === 'mouse' && !tile.hidden) select(tile);
    });
  }

  stage.addEventListener('keydown', (event) => {
    if (event.key === 'Escape') {
      if (menuTile) closeMenu({ focus: true });
      else if (open && search.value !== '') resetSearch();
      else if (open) setOpen(false);
      else return;
      event.preventDefault();
      return;
    }

    const inSearch = event.target === search;
    const onTile = event.target.classList.contains('tile');
    if (!open || (!inSearch && !onTile)) return;

    // Typing on a tile goes to the search field, as typing anywhere in the panel does in the app.
    if (onTile && usesSearch() && event.key.length === 1 && event.key !== ' '
        && !event.metaKey && !event.ctrlKey && !event.altKey) {
      search.focus({ preventScroll: true });
      return;
    }

    let delta = 0;
    switch (event.key) {
      case 'ArrowDown': delta = columns(); break;
      case 'ArrowUp': delta = -columns(); break;
      case 'ArrowRight': delta = 1; break;
      case 'ArrowLeft': delta = -1; break;
      case 'Enter': {
        if (!inSearch) return; // Return on a focused tile clicks it
        const visible = visibleTiles();
        if (visible.length === 0) return;
        event.preventDefault();
        openItem(visible.includes(selected) ? selected : visible[0], { focus: true });
        return;
      }
      default: return;
    }
    // ← and → move the text cursor while there is something typed.
    if (inSearch && search.value !== '' && (event.key === 'ArrowLeft' || event.key === 'ArrowRight')) return;
    event.preventDefault();
    moveSelection(delta);
    if (onTile && selected) selected.focus({ preventScroll: true });
  });

  popmenu.addEventListener('click', (event) => {
    if (event.target.closest('.popmenu-row')) closeMenu({ focus: event.detail === 0 });
  });

  popmenu.addEventListener('keydown', (event) => {
    if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return;
    const rows = [...popmenu.querySelectorAll('.popmenu-row')];
    const index = rows.indexOf(document.activeElement);
    const next = rows[(index + (event.key === 'ArrowDown' ? 1 : -1) + rows.length) % rows.length];
    if (next) next.focus({ preventScroll: true });
    event.preventDefault();
  });

  // A click anywhere else on the desk first dismisses the item's menu, then the panel.
  stage.addEventListener('click', (event) => {
    if (event.target.closest('[data-glyph], [data-panel], [data-popmenu]')) return;
    if (menuTile) closeMenu();
    else setOpen(false);
  });

  for (const button of styleButtons) {
    button.addEventListener('click', () => {
      stage.dataset.style = button.dataset.styleBtn;
      for (const other of styleButtons) other.setAttribute('aria-pressed', String(other === button));
      closeMenu();
      resetSearch();
      // Open the panel to show the style, with focus in it: the search field, or the first item
      // when the style has no search field. That keeps the style buttons usable from a keyboard.
      setOpen(true, { focus: true });
    });
  }

  new ResizeObserver(positionMenu).observe(stage);

  if (styleSwitch) styleSwitch.hidden = false;
  stage.classList.add('is-live');
})();
