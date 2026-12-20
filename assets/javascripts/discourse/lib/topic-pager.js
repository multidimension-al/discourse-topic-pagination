import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import { cancel, schedule } from "@ember/runloop";
import { headerOffset } from "discourse/lib/offset-calculator";
import DiscourseURL from "discourse/lib/url";
import { clampPage, totalPages } from "./topic-pagination-math.js";

const PAGER = Symbol("topic-pager");

/** How long a burst of live changes is coalesced before reconciling. */
export const RECONCILE_DELAY_MS = 250;

let reconcileDelay = RECONCILE_DELAY_MS;

/** Test hook: reconcile without waiting. */
export function setReconcileDelayForTesting(ms) {
  reconcileDelay = ms ?? RECONCILE_DELAY_MS;
}

export function pagerFor(postStream, { create = true } = {}) {
  if (!postStream) {
    return null;
  }
  if (!postStream[PAGER] && create) {
    postStream[PAGER] = new TopicPager(postStream);
  }
  return postStream[PAGER] ?? null;
}

/**
 * Page membership for one topic's post stream.
 *
 * The canonical ordered stream stays core's (`postStream.stream`, or nothing
 * for mega topics). This object holds only which slice of it is rendered:
 * `postStream.posts` is replaced with exactly the members of the selected
 * page, taken from core's identity map where already loaded and fetched in
 * one batch otherwise. Membership always comes from the server's lookup of
 * the viewer's authorized stream, so it can never include a post the viewer
 * could not otherwise see.
 */
export default class TopicPager {
  @tracked active = false;
  @tracked page = 1;
  @tracked pageSize = 20;
  @tracked loading = false;

  /** `{ page, postNumber }` of a failed page load, for Retry. */
  @tracked error = null;

  /** page number -> first visible post number on it, for real page links. */
  @tracked pageLinks = {};

  /** Set when live replies overflowed the page the reader is on. */
  @tracked newRepliesPage = null;

  /** Read by the `loadedAllPosts` override; see topic-pagination-compat.js. */
  suppressEnd = false;

  #token = 0;

  #reconcileTimer = null;
  #pendingFull = false;
  #lastLookup = null;
  #previousPageIds = [];
  #unpagedFromLookups = new Set();
  #pushedUrl = null;

  /** Visible count reported by the server, used where core sends no stream. */
  @tracked _serverCount = 0;

  constructor(postStream) {
    this.postStream = postStream;
  }

  get service() {
    return getOwner(this.postStream)?.lookup("service:topic-pagination");
  }

  get topic() {
    return this.postStream.topic;
  }

  get isMega() {
    return !!this.postStream.isMegaTopic;
  }

  /**
   * Ids of posts numbered below 1 (placed before the opening post by another
   * plugin). They are shown above page 1 and take no page slot.
   */
  get unpagedIds() {
    return new Set([
      ...(this.topic?.topic_pagination_unpaged_post_ids ?? []),
      ...this.#unpagedFromLookups,
    ]);
  }

  /** Positions in the viewer's visible stream. */
  get visibleCount() {
    if (this.isMega) {
      return this._serverCount;
    }
    const unpaged = this.unpagedIds;
    return this.postStream.stream.filter((id) => id !== -1 && !unpaged.has(id))
      .length;
  }

  get totalPages() {
    return totalPages(this.visibleCount, this.pageSize);
  }

  get isLastPage() {
    return this.page >= this.totalPages;
  }

  get isFull() {
    return this.#pagedPostCount() >= this.pageSize;
  }

  /** Whether this stream is one the plugin paginates for this reader. */
  eligible() {
    const service = this.service;
    const ps = this.postStream;
    const topic = this.topic;

    return !!(
      service?.paginates(ps) &&
      topic &&
      !topic.isPrivateMessage &&
      topic.archetype !== "private_message" &&
      !topic.is_nested_view &&
      !topic.view_hidden &&
      !ps.filter &&
      !(ps.userFilters?.length > 0) &&
      !ps.filterRepliesToPostNumber &&
      !ps.filterUpwardsPostID
    );
  }

  hrefFor(page) {
    const number = this.pageLinks[page];
    return number ? this.topic.urlForPostNumber(number) : null;
  }

  /** Whether `pathname` is a post URL of this pager's topic. */
  ownsPath(pathname) {
    const base = new URL(this.topic.url, window.location.origin).pathname;
    return pathname === base || pathname.startsWith(`${base}/`);
  }

  /** Invalidates in-flight work; responses that arrive later are ignored. */
  cancel() {
    this.#token++;
    this.loading = false;
    clearTimeout(this.#reconcileTimer);
    this.#reconcileTimer = null;
  }

  deactivate() {
    this.cancel();
    this.active = false;
    this.error = null;
    this.newRepliesPage = null;
    if (this.service?.activePager === this) {
      this.service.activePager = null;
    }
  }

  /**
   * Called after core has loaded the topic (initial entry, Back/Forward,
   * refresh): reshapes core's near-post window into the containing page.
   *
   * @param {number} postNumber - the post core was asked for
   * @param {Promise} lookupPromise - started in parallel with core's request
   */
  async enter(postNumber, lookupPromise) {
    const token = this.#begin();
    this.pageSize = this.service.pageSize;
    this.active = true;
    this.#claim();

    let lookup;
    try {
      lookup = await (lookupPromise ?? this.#lookup({ postNumber }));
    } catch (error) {
      if (token === this.#token) {
        this.#fail(error, { postNumber });
        this.loading = false;
      }
      return;
    }
    if (token !== this.#token) {
      return;
    }

    await this.#show(lookup, token, { postNumber });
  }

  /**
   * A same-topic jump (page link, quote, reply link, notification, jump to
   * latest). The current page stays rendered until the target page is ready.
   */
  async jumpToPostNumber(postNumber) {
    if (this.postStream.posts.some((p) => p.post_number === postNumber)) {
      return;
    }

    const token = this.#begin();
    let lookup = this.#takeLookup(postNumber);
    try {
      lookup ??= await this.#lookup({ postNumber });
    } catch (error) {
      if (token === this.#token) {
        this.#fail(error, { postNumber });
        this.loading = false;
      }
      return;
    }
    if (token !== this.#token) {
      return;
    }
    const shown = await this.#show(lookup, token, { postNumber });
    if (shown && this.#pushedUrl?.postNumber === postNumber) {
      this.#cancelCoreReplace();
      DiscourseURL.replaceState(this.#pushedUrl.url);
    }
    this.#pushedUrl = null;
  }

  /**
   * Explicit page change from the page navigation. Creates a history entry
   * and then routes through core's own same-topic navigation, so highlight,
   * focus, scrolling and URL handling stay core's.
   */
  async goToPage(page) {
    page = clampPage(page, this.totalPages);
    this.error = null;

    let postNumber = this.pageLinks[page];
    if (!postNumber) {
      const token = this.#begin();
      let lookup;
      try {
        lookup = await this.#lookup({ page });
      } catch (error) {
        if (token === this.#token) {
          this.#fail(error, { page });
          this.loading = false;
        }
        return;
      }
      if (token !== this.#token) {
        return;
      }
      this.loading = false;
      postNumber = lookup.target_post_number;
      this.#lastLookup = lookup;
      if (!postNumber) {
        return;
      }
    }

    const url = this.topic.urlForPostNumber(postNumber);
    if (page !== this.page) {
      // Core debounces a URL update while the reader scrolls. One still
      // pending from the old page would land on the entry pushed here, so
      // Forward would later return to the old page.
      this.#cancelCoreReplace();
      DiscourseURL.pushState(url);
      this.#pushedUrl = { url, postNumber };
    }
    DiscourseURL.routeTo(url, { keepFilter: true, skipIfOnScreen: false });
  }

  retry() {
    const failed = this.error;
    this.error = null;
    if (failed?.postNumber) {
      return DiscourseURL.routeTo(
        this.topic.urlForPostNumber(failed.postNumber),
        { keepFilter: true }
      );
    }
    return this.goToPage(failed?.page ?? this.page);
  }

  /**
   * Live replies, in place of core's append-at-end. Ids join core's stream so
   * totals stay right; posts are rendered only while the reader is on the
   * last page and it has room, never beyond the page size.
   */
  async addNewPosts(postIds, opts) {
    const ps = this.postStream;
    const missing = postIds.filter((id) => id && !ps.stream.includes(id));
    if (missing.length === 0) {
      return;
    }

    const wasLast = this.isLastPage;
    const room = wasLast
      ? Math.max(this.pageSize - this.#pagedPostCount(), 0)
      : 0;

    ps.stream.push(...missing);
    if (this.isMega) {
      this._serverCount += missing.length;
    }

    const fitting = missing.slice(0, room);
    if (fitting.length > 0) {
      const token = this.#token;
      ps.loadingLastPost = true;
      try {
        const posts = await ps.findPostsByIds(fitting, opts);
        if (token !== this.#token || !this.active) {
          return;
        }
        const ignored = ps.currentUser?.ignored_users;
        for (const post of posts) {
          if (ignored?.includes(post.username)) {
            ps.stream.splice(ps.stream.indexOf(post.id), 1);
            continue;
          }
          if (this.#pagedPostCount() < this.pageSize) {
            ps.appendPost(post);
          }
        }
      } finally {
        ps.loadingLastPost = false;
      }
    }

    if (wasLast && missing.length > fitting.length) {
      this.newRepliesPage = this.page + 1;
    }
    this.scheduleReconcile({ linksOnly: true });
  }

  /** Coalesces live deletes/restores/visibility changes into one lookup. */
  scheduleReconcile({ linksOnly = false } = {}) {
    if (!this.active) {
      return;
    }
    this.#pendingFull ||= !linksOnly;
    clearTimeout(this.#reconcileTimer);
    this.#reconcileTimer = setTimeout(() => {
      this.#reconcileTimer = null;
      const full = this.#pendingFull;
      this.#pendingFull = false;
      this.reconcile({ linksOnly: !full });
    }, reconcileDelay);
  }

  /**
   * Re-derives the current page from the authorized stream around the
   * reader's anchor post, without moving the reader.
   */
  async reconcile({ linksOnly = false } = {}) {
    if (!this.active || this.loading) {
      return;
    }
    const token = this.#token;
    const anchor = this.#anchorPostNumber();

    let lookup;
    try {
      lookup = await this.#lookup(
        anchor ? { postNumber: anchor } : { page: this.page },
        { background: true }
      );
    } catch {
      return;
    }
    if (token !== this.#token || !this.active) {
      return;
    }

    if (linksOnly) {
      this.#applyCounts(lookup);
      return;
    }

    const current = this.postStream.posts.map((p) => p.id);
    const same =
      lookup.page === this.page &&
      lookup.post_ids.length === current.length &&
      lookup.post_ids.every((id, i) => id === current[i]);

    if (same) {
      this.#applyCounts(lookup);
      return;
    }

    await this.#show(lookup, token, {
      preserveAnchor: anchor,
      background: true,
    });
  }

  /** Called when the reader changes mode or page size inside the topic. */
  async applyPreference() {
    const anchor = this.#anchorPostNumber() ?? 1;

    if (this.eligible()) {
      this.pageSize = this.service.pageSize;
      this.active = true;
      this.#claim();
      const token = this.#begin();
      let lookup;
      try {
        lookup = await this.#lookup({ postNumber: anchor });
      } catch (error) {
        if (token === this.#token) {
          this.#fail(error, { postNumber: anchor });
          this.loading = false;
        }
        return;
      }
      if (token !== this.#token) {
        return;
      }
      await this.#show(lookup, token, { postNumber: anchor });
      DiscourseURL.jumpToPost(
        this.postStream.closestPostNumberFor(anchor) ?? anchor
      );
    } else {
      // Continuous: keep the rendered posts and let core's own load-more
      // sentinels take over at both ends.
      this.deactivate();
    }
  }

  #pagedPostCount() {
    const unpaged = this.unpagedIds;
    return this.postStream.posts.filter((p) => !unpaged.has(p.id)).length;
  }

  #begin() {
    this.#token++;
    this.loading = true;
    this.error = null;
    return this.#token;
  }

  #claim() {
    const service = this.service;
    if (service && service.activePager !== this) {
      service.activePager?.cancel();
      service.activePager = this;
    }
  }

  #lookup({ postNumber, page }, { background = false } = {}) {
    return this.service.lookupPage(this.topic.id, {
      pageSize: this.pageSize,
      postNumber,
      page,
      background,
    });
  }

  #takeLookup(postNumber) {
    const lookup = this.#lastLookup;
    this.#lastLookup = null;
    if (
      lookup?.target_post_number === postNumber &&
      lookup.per_page === this.pageSize
    ) {
      return lookup;
    }
    return null;
  }

  #fail(error, target) {
    this.error = { ...target, status: error?.jqXHR?.status ?? null };
  }

  #anchorPostNumber() {
    const loaded = new Set(this.postStream.posts.map((p) => p.post_number));
    const onScreen = this.#firstPostOnScreen(loaded);
    if (onScreen) {
      return onScreen;
    }
    const current = this.topic?.currentPost;
    if (
      current &&
      this.postStream.posts.some((p) => p.post_number === current)
    ) {
      return current;
    }
    // Never anchor to a post numbered below 1: it belongs to no page.
    const first = this.postStream.posts.find((p) => p.post_number >= 1);
    return first?.post_number ?? current ?? null;
  }

  // topic.currentPost lags behind prepends, so read the viewport itself.
  #firstPostOnScreen(loaded) {
    if (typeof document === "undefined") {
      return null;
    }
    const top = headerOffset();
    for (const el of document.querySelectorAll(
      ".post-stream [data-post-number]"
    )) {
      const number = Number(el.dataset.postNumber);
      if (
        number >= 1 &&
        loaded.has(number) &&
        el.getBoundingClientRect().bottom > top + 1
      ) {
        return number;
      }
    }
    return null;
  }

  #applyCounts(lookup) {
    for (const id of lookup.unpaged_post_ids ?? []) {
      this.#unpagedFromLookups.add(id);
    }
    this.pageLinks = Object.fromEntries(
      Object.entries(lookup.page_links ?? {}).map(([k, v]) => [Number(k), v])
    );
    this._serverCount = lookup.visible_count;
    if (this.newRepliesPage && this.newRepliesPage > lookup.total_pages) {
      this.newRepliesPage = null;
    }
  }

  /** Keeps core's stream in step with page members it did not know about. */
  #mergeIntoStream(lookup) {
    if (this.isMega) {
      return;
    }
    const stream = this.postStream.stream;
    const unpaged = this.unpagedIds;
    for (const id of [...unpaged].reverse()) {
      if (!stream.includes(id)) {
        stream.unshift(id);
      }
    }
    const leading = stream.filter((id) => unpaged.has(id)).length;
    let insertAt = Math.min(
      (lookup.page - 1) * lookup.per_page + leading,
      stream.length
    );
    for (const id of lookup.post_ids) {
      if (unpaged.has(id)) {
        continue;
      }
      const existing = stream.indexOf(id);
      if (existing === -1) {
        stream.splice(insertAt, 0, id);
        insertAt++;
      } else {
        insertAt = existing + 1;
      }
    }
  }

  async #show(lookup, token, { postNumber, preserveAnchor, background } = {}) {
    const ps = this.postStream;
    let posts;
    try {
      posts = await ps.findPostsByIds(lookup.post_ids, { background });
    } catch (error) {
      if (token === this.#token) {
        this.#fail(error, { postNumber, page: lookup.page });
        this.loading = false;
      }
      return false;
    }
    if (token !== this.#token) {
      return false;
    }

    // A member that the batch did not return was moved or removed since the
    // lookup; drop it from core's stream so totals and later pages agree.
    if (!this.isMega && posts.length < lookup.post_ids.length) {
      const returned = new Set(posts.map((p) => p.id));
      for (const id of lookup.post_ids) {
        const index = ps.stream.indexOf(id);
        if (!returned.has(id) && index !== -1) {
          ps.stream.splice(index, 1);
        }
      }
      this.scheduleReconcile();
    }

    this.#mergeIntoStream(lookup);
    this.#applyCounts(lookup);

    const anchorTop = preserveAnchor ? this.#anchorTop(preserveAnchor) : null;

    ps.posts.splice(0, ps.posts.length, ...posts);
    this.page = lookup.page;
    this.loading = false;
    this.error = null;
    if (!background) {
      this.newRepliesPage = null;
    }
    if (
      lookup.page < lookup.total_pages &&
      this.newRepliesPage === lookup.page
    ) {
      this.newRepliesPage = null;
    }

    this.#prune(posts);

    if (anchorTop !== null) {
      schedule("afterRender", () => {
        const after = this.#anchorTop(preserveAnchor);
        if (after !== null && after !== anchorTop) {
          window.scrollBy(0, after - anchorTop);
        }
      });
    }
    return true;
  }

  #cancelCoreReplace() {
    const route = getOwner(this.postStream)?.lookup("route:topic");
    if (route?.scheduledReplace) {
      cancel(route.scheduledReplace);
      route.scheduledReplace = null;
    }
  }

  #anchorTop(postNumber) {
    const element = document.getElementById(`post_${postNumber}`);
    return element ? element.getBoundingClientRect().top : null;
  }

  /**
   * Keeps core's identity map to the current and previous page, so repeated
   * navigation does not accumulate every post body ever visited.
   */
  #prune(posts) {
    const ps = this.postStream;
    const keep = new Set([...posts.map((p) => p.id), ...this.#previousPageIds]);
    this.#previousPageIds = posts.map((p) => p.id);

    for (const key of Object.keys(ps._identityMap)) {
      const post = ps._identityMap[key];
      if (!post || post.id === -1 || keep.has(post.id)) {
        continue;
      }
      if (post.post_number === 1) {
        // core's topic.firstPost() and topic-map helpers look it up
        continue;
      }
      delete ps._identityMap[key];
    }
  }
}
