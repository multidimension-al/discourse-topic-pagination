// Resolves a reader's effective topic navigation from the site settings and
// the member's own stored choice. Mirrors
// lib/discourse_topic_pagination/preference.rb; both are tested against the
// same cases.

export const INHERIT = "inherit";
export const CONTINUOUS = "continuous";
export const PAGINATED = "paginated";
// Pages only for topics longer than topic_pagination_auto_threshold, decided
// per topic; the stored choice stays "auto".
export const AUTO = "auto";
export const MODES = [CONTINUOUS, PAGINATED, AUTO];
export const DEFAULT_AUTO_THRESHOLD = 100;

export function autoThreshold(siteSettings) {
  const value = Number.parseInt(
    siteSettings.topic_pagination_auto_threshold,
    10
  );
  return value >= 1 ? value : DEFAULT_AUTO_THRESHOLD;
}
export const MAX_PAGE_SIZE = 100;

export function parseAllowedSizes(raw) {
  const sizes = [];
  for (const entry of String(raw ?? "").split("|")) {
    const trimmed = entry.trim();
    if (!/^[1-9]\d{0,2}$/.test(trimmed)) {
      continue;
    }
    const size = Number.parseInt(trimmed, 10);
    if (size <= MAX_PAGE_SIZE && !sizes.includes(size)) {
      sizes.push(size);
    }
  }
  return sizes;
}

export function sitePageSize(siteSettings) {
  const sizes = parseAllowedSizes(
    siteSettings.topic_pagination_allowed_page_sizes
  );
  const size = Number.parseInt(
    siteSettings.topic_pagination_default_page_size,
    10
  );
  if (sizes.includes(size)) {
    return size;
  }
  return sizes[0] ?? 20;
}

export function siteMode(siteSettings) {
  return MODES.includes(siteSettings.topic_pagination_default_mode)
    ? siteSettings.topic_pagination_default_mode
    : AUTO;
}

/**
 * @param {object} siteSettings
 * @param {{mode?: string, page_size?: number|null}|null|undefined} stored
 *   The member's stored values (`currentUser.topic_pagination`), or nothing
 *   for a guest.
 * @param {boolean} isMember
 */
export function resolvePreference(siteSettings, stored, isMember) {
  const enabled = !!siteSettings.topic_pagination_enabled;
  const allowedSizes = parseAllowedSizes(
    siteSettings.topic_pagination_allowed_page_sizes
  );
  const defaultMode = siteMode(siteSettings);
  const defaultSize = sitePageSize(siteSettings);

  const canChooseMode =
    enabled && isMember && !!siteSettings.topic_pagination_allow_member_choice;
  const canChooseSize =
    enabled &&
    isMember &&
    !!siteSettings.topic_pagination_allow_member_page_size;

  const storedMode = MODES.includes(stored?.mode) ? stored.mode : INHERIT;
  const storedSizeValue = Number.parseInt(stored?.page_size, 10);
  const storedSize = Number.isFinite(storedSizeValue) ? storedSizeValue : null;

  const mode =
    canChooseMode && storedMode !== INHERIT ? storedMode : defaultMode;
  const pageSize =
    canChooseSize && storedSize && allowedSizes.includes(storedSize)
      ? storedSize
      : defaultSize;

  return {
    enabled,
    mode: enabled ? mode : CONTINUOUS,
    pageSize,
    defaultMode,
    defaultSize,
    allowedSizes,
    canChooseMode,
    canChooseSize,
    storedMode,
    storedSize,
  };
}
