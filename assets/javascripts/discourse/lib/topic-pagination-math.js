// Pure page arithmetic over zero-based positions in the viewer's visible
// stream. Nothing here knows about post ids or post numbers, which are not
// interchangeable with positions once posts are deleted, whispered or ignored.

/** Pages shown either side of the current page in the numbered navigation. */
export const NEARBY_PAGES = 2;

export function totalPages(visibleCount, pageSize) {
  if (!(visibleCount > 0)) {
    return 1;
  }
  return Math.ceil(visibleCount / pageSize);
}

export function pageForIndex(index, pageSize) {
  if (!(index > 0)) {
    return 1;
  }
  return Math.floor(index / pageSize) + 1;
}

export function clampPage(page, total) {
  const value = Number.parseInt(page, 10);
  if (!Number.isFinite(value) || value < 1) {
    return 1;
  }
  return Math.min(value, Math.max(total, 1));
}

/** The half-open slice [start, end) of positions that belong to `page`. */
export function pageSlice(page, pageSize, visibleCount) {
  const start = (page - 1) * pageSize;
  return {
    start: Math.min(start, visibleCount),
    end: Math.min(start + pageSize, visibleCount),
  };
}

/** One-based and inclusive: the first and last position on `page`. */
export function visibleRange(page, pageSize, visibleCount) {
  const { start, end } = pageSlice(page, pageSize, visibleCount);
  if (end <= start) {
    return { first: 0, last: 0 };
  }
  return { first: start + 1, last: end };
}

/**
 * The page numbers that get their own link: first, last and NEARBY_PAGES
 * either side of the current page, with `null` marking an elided run. A run
 * that would hide a single page shows that page instead.
 */
export function pageItems(current, total, nearby = NEARBY_PAGES) {
  if (total <= 1) {
    return [];
  }

  const pages = new Set([1, total]);
  for (let p = current - nearby; p <= current + nearby; p++) {
    if (p >= 1 && p <= total) {
      pages.add(p);
    }
  }

  const sorted = [...pages].sort((a, b) => a - b);
  const items = [];
  let previous = 0;
  for (const p of sorted) {
    if (p - previous === 2) {
      items.push(previous + 1);
    } else if (p - previous > 2) {
      items.push(null);
    }
    items.push(p);
    previous = p;
  }
  return items;
}

/** Pages for which a link needs the first post number of that page. */
export function linkedPages(current, total, nearby = NEARBY_PAGES) {
  const pages = new Set(pageItems(current, total, nearby).filter(Boolean));
  if (current > 1) {
    pages.add(current - 1);
  }
  if (current < total) {
    pages.add(current + 1);
  }
  return [...pages].sort((a, b) => a - b);
}
