// The only module that changes core behaviour.
//
// Every override delegates to core's own implementation unless this stream's
// pager is active, so continuous reading, private messages, filtered streams
// and nested views run core's code unchanged, with no extra requests.
//
// Overrides are installed with the store-model APIs (`addModelMethod`,
// `addModelGetter`), which core rolls back between tests. They are keyed to
// the PostStream members traced in docs/compatibility.md; if any of them is
// missing from the running core the plugin installs nothing, readers get the
// native topic page, and admins are told why.

import { pagerFor } from "./topic-pager.js";

// Core exports an equivalent helper only from late 2026.12; importing it
// would break the build or the first topic load on earlier cores.
function isNestedTopicResponse(json) {
  return Boolean(
    json &&
    !json.post_stream &&
    json.topic &&
    ("roots" in json || "target_post" in json)
  );
}

export const REQUIRED_METHODS = Object.freeze([
  "refresh",
  "appendMore",
  "prependMore",
  "stagePost",
  "commitPost",
  "triggerNewPostsInStream",
  "triggerRecoveredPost",
  "removePosts",
  "fillGapBefore",
  "fillGapAfter",
  "findPostsByIds",
  "appendPost",
  "closestPostNumberFor",
]);

export const REQUIRED_GETTERS = Object.freeze([
  "canAppendMore",
  "canPrependMore",
  "loadedAllPosts",
]);

export const REQUIRED_FIELDS = Object.freeze(["stream", "posts"]);

/** Core's same-topic navigation, which page changes are routed through. */
export const REQUIRED_URL_METHODS = Object.freeze([
  "pushState",
  "replaceState",
  "routeTo",
  "jumpToPost",
]);

function findDescriptor(proto, name) {
  let current = proto;
  while (current && current !== Object.prototype) {
    const descriptor = Object.getOwnPropertyDescriptor(current, name);
    if (descriptor) {
      return descriptor;
    }
    current = Object.getPrototypeOf(current);
  }
  return null;
}

/** Names of required PostStream members the running core lacks. */
export function missingPostStreamMembers(PostStreamClass) {
  const proto = PostStreamClass?.prototype;
  if (!proto) {
    return ["PostStream"];
  }
  const missing = [];
  for (const name of REQUIRED_METHODS) {
    if (typeof findDescriptor(proto, name)?.value !== "function") {
      missing.push(name);
    }
  }
  for (const name of [...REQUIRED_GETTERS, ...REQUIRED_FIELDS]) {
    const descriptor = findDescriptor(proto, name);
    if (typeof descriptor?.get !== "function") {
      missing.push(name);
    }
  }
  return missing;
}

/** Names of required DiscourseURL methods the running core lacks. */
export function missingUrlMembers(url) {
  return REQUIRED_URL_METHODS.filter(
    (name) => typeof url?.[name] !== "function"
  ).map((name) => `DiscourseURL.${name}`);
}

function activePager(postStream) {
  const pager = pagerFor(postStream, { create: false });
  return pager?.active ? pager : null;
}

/**
 * @param {object} api - plugin API
 * @param {Function} PostStreamClass - core's model class
 * @param {object} url - core's DiscourseURL
 * @returns {boolean} whether the overrides were installed
 */
export function installPostStreamCompat(api, PostStreamClass, url) {
  const missing = [
    ...missingPostStreamMembers(PostStreamClass),
    ...missingUrlMembers(url),
  ];
  if (missing.length > 0) {
    // eslint-disable-next-line no-console
    console.warn(
      `[discourse-topic-pagination] This version of Discourse lacks ${missing.join(", ")}, which the plugin depends on. Topics are using the standard reader. See docs/compatibility.md.`
    );
    return false;
  }

  const proto = PostStreamClass.prototype;
  const original = {};
  for (const name of REQUIRED_METHODS) {
    original[name] = findDescriptor(proto, name).value;
  }
  for (const name of REQUIRED_GETTERS) {
    original[name] = findDescriptor(proto, name).get;
  }

  const method = (name, fn) => api.addModelMethod("post-stream", name, fn);
  const getter = (name, fn) => api.addModelGetter("post-stream", name, fn);

  // Suppress automatic expansion at both ends of a page, however tall the
  // viewport: core only fetches adjacent windows while these are true.
  getter("canAppendMore", function () {
    return activePager(this) ? false : original.canAppendMore.call(this);
  });
  getter("canPrependMore", function () {
    return activePager(this) ? false : original.canPrependMore.call(this);
  });

  // Consulted by core's staging paths: a full last page, or any page but the
  // last, must not receive the reader's new reply in place.
  getter("loadedAllPosts", function () {
    const pager = activePager(this);
    if (pager?.suppressEnd) {
      return false;
    }
    return original.loadedAllPosts.call(this);
  });

  method("appendMore", function () {
    return activePager(this)
      ? Promise.resolve()
      : original.appendMore.apply(this, arguments);
  });
  method("prependMore", function () {
    return activePager(this)
      ? Promise.resolve()
      : original.prependMore.apply(this, arguments);
  });

  // Initial entry, refresh, Back/Forward and every same-topic jump arrive
  // here (routes/topic/from-params.js and DiscourseURL.navigatedToPost).
  method("refresh", async function (opts) {
    const pager = pagerFor(this);
    opts ||= {};

    if (opts.cancelFilter) {
      this.cancelFilter();
      delete opts.cancelFilter;
    }

    const nearPost = opts.nearPost ? parseInt(opts.nearPost, 10) : null;

    if (!opts.forceLoad && pager.active && this.loaded && pager.eligible()) {
      await pager.jumpToPostNumber(nearPost || 1);
      return;
    }

    // Start the page lookup alongside core's own request when this stream
    // is already known to be an ordinary, unfiltered topic; otherwise wait
    // for core's response, so private messages and filtered views never
    // cause a request of ours.
    let lookupPromise = null;
    if (
      this.topic?.id &&
      this.topic.archetype === "regular" &&
      pager.eligible()
    ) {
      pager.pageSize = pager.service.pageSize;
      lookupPromise = pager.service
        .lookupPage(this.topic.id, {
          pageSize: pager.pageSize,
          postNumber: nearPost || 1,
        })
        .catch((error) => ({ error }));
    }

    const result = await original.refresh.call(this, opts);

    if (isNestedTopicResponse(result) || !pager.eligible()) {
      if (pager.active) {
        pager.deactivate();
      }
      return result;
    }

    const lookup = lookupPromise ? await lookupPromise : null;
    await pager.enter(
      nearPost || 1,
      lookup && !lookup.error ? Promise.resolve(lookup) : null
    );
    return result;
  });

  method("stagePost", function () {
    const pager = activePager(this);
    if (!pager) {
      return original.stagePost.apply(this, arguments);
    }
    pager.suppressEnd = !pager.isLastPage || pager.isFull;
    try {
      return original.stagePost.apply(this, arguments);
    } finally {
      pager.suppressEnd = false;
    }
  });

  method("commitPost", function () {
    const pager = activePager(this);
    if (!pager) {
      return original.commitPost.apply(this, arguments);
    }
    // A staged post is already counted in `posts`; anything else needs room.
    const staged = this.posts.some((p) => p.id === -1);
    pager.suppressEnd = !staged && (!pager.isLastPage || pager.isFull);
    try {
      return original.commitPost.apply(this, arguments);
    } finally {
      pager.suppressEnd = false;
    }
  });

  method("triggerNewPostsInStream", function (postIds, opts) {
    const pager = activePager(this);
    if (!pager || !postIds?.length) {
      return original.triggerNewPostsInStream.apply(this, arguments);
    }
    return pager.addNewPosts(postIds, opts);
  });

  method("triggerRecoveredPost", async function (postId) {
    const pager = activePager(this);
    if (!pager || this._identityMap[postId]) {
      return original.triggerRecoveredPost.apply(this, arguments);
    }
    // Zip the id into core's stream exactly as core does, but leave page
    // membership to the reconcile instead of appending.
    let index = 0;
    this.stream.forEach((pid) => {
      if (pid < postId) {
        index += 1;
      }
    });
    if (!this.stream.includes(postId)) {
      this.stream.splice(index, 0, postId);
    }
    pager.scheduleReconcile();
  });

  method("removePosts", function () {
    const result = original.removePosts.apply(this, arguments);
    activePager(this)?.scheduleReconcile();
    return result;
  });

  method("fillGapBefore", async function () {
    const result = await original.fillGapBefore.apply(this, arguments);
    activePager(this)?.scheduleReconcile();
    return result;
  });
  method("fillGapAfter", async function () {
    const pager = activePager(this);
    if (!pager) {
      return original.fillGapAfter.apply(this, arguments);
    }
    // Core appends the gap through appendMore, which is suppressed here; add
    // the ids to the stream and let the reconcile place them.
    const [post, gap] = arguments;
    const index = this.stream.indexOf(post.id);
    if (index !== -1) {
      this.stream.splice(
        index + 1,
        0,
        ...gap.filter((id) => !this.stream.includes(id))
      );
      delete this.gaps?.after?.[post.id];
    }
    pager.scheduleReconcile();
  });

  return true;
}
