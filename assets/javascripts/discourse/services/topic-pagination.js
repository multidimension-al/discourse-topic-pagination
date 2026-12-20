import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import { next } from "@ember/runloop";
import Service, { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import DiscourseURL from "discourse/lib/url";
import { pagerFor } from "../lib/topic-pager.js";
import {
  AUTO,
  autoThreshold,
  PAGINATED,
  resolvePreference,
} from "../lib/topic-pagination-preferences.js";

export const PREFERENCE_CHANNEL = "/topic-pagination/preference";

const sameStored = (a, b) =>
  (a?.mode ?? null) === (b?.mode ?? null) &&
  (a?.page_size ?? null) === (b?.page_size ?? null);

/**
 * Owns the reader's resolved topic navigation preference and the single
 * active pager, so the in-topic switch, the preferences page and the post
 * stream integration all read and write the same state.
 */
export default class TopicPaginationService extends Service {
  @service currentUser;
  @service messageBus;
  @service router;
  @service siteSettings;

  /** The pager attached to the topic currently on screen, if any. */
  @tracked activePager = null;

  /** False when the installed core lacks a hook the reader depends on. */
  @tracked compatible = true;

  #poppedPath = null;

  // Page changes push history without a router transition (core's same-topic
  // jumps never do), so Back/Forward between two pages of one topic can land
  // on a URL the router already considers current and nothing reloads. When
  // the router does not start a transition for the popped entry, replay it
  // through core's own same-topic navigation.
  #onPopstate = () => {
    if (!this.activePager?.active) {
      return;
    }
    const path = window.location.pathname + window.location.search;
    this.#poppedPath = path;
    next(() => {
      if (this.#poppedPath !== path) {
        return;
      }
      this.#poppedPath = null;
      const pager = this.activePager;
      if (pager?.active && pager.ownsPath(window.location.pathname)) {
        DiscourseURL.routeTo(path, { keepFilter: true, skipIfOnScreen: false });
      }
    });
  };

  // Each tab reads the preference once at boot. When the member changes it
  // in another tab (or device), the server publishes the new stored values
  // to their own channel, and the topic on screen switches at once, so a
  // later reload can never change the reading mode by surprise.
  #onPreferenceMessage = (data) => {
    const stored = data?.preference ?? null;
    if (sameStored(stored, this._stored)) {
      return;
    }
    this.#store(stored);

    const topic = this.router.currentRouteName?.startsWith("topic.")
      ? getOwner(this).lookup("controller:topic")?.model
      : null;
    if (topic?.postStream?.loaded) {
      pagerFor(topic.postStream).applyPreference();
    }
  };

  @tracked _stored = this.currentUser?.topic_pagination ?? null;

  constructor() {
    super(...arguments);
    this.router.on("routeWillChange", this, this.#routeWillChange);
    window.addEventListener("popstate", this.#onPopstate);
    if (this.currentUser) {
      this.messageBus.subscribe(PREFERENCE_CHANNEL, this.#onPreferenceMessage);
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.messageBus.unsubscribe(PREFERENCE_CHANNEL, this.#onPreferenceMessage);
    this.router.off("routeWillChange", this, this.#routeWillChange);
    window.removeEventListener("popstate", this.#onPopstate);
    this.activePager?.cancel();
    this.activePager = null;
  }

  get preference() {
    return resolvePreference(
      this.siteSettings,
      this._stored,
      !!this.currentUser
    );
  }

  get enabled() {
    return this.preference.enabled && this.compatible;
  }

  get autoThreshold() {
    return autoThreshold(this.siteSettings);
  }

  get pageSize() {
    return this.preference.pageSize;
  }

  get showTopicSwitch() {
    return (
      this.enabled &&
      this.preference.canChooseMode &&
      !!this.siteSettings.topic_pagination_show_topic_switch
    );
  }

  /** Where page links go: "both", "top" or "bottom". */
  get pageLinks() {
    return this.siteSettings.topic_pagination_page_links || "both";
  }

  /**
   * Whether this reader reads this topic in pages: always in Pages mode,
   * and in Auto mode when the topic has more visible posts than the
   * threshold. Before core has loaded the stream, the topic's own post
   * count stands in.
   */
  paginates(postStream) {
    if (!this.enabled) {
      return false;
    }
    const mode = this.preference.mode;
    if (mode === PAGINATED) {
      return true;
    }
    if (mode !== AUTO || !postStream) {
      return false;
    }
    const count = postStream.loaded
      ? postStream.filteredPostsCount
      : postStream.topic?.posts_count;
    return count > this.autoThreshold;
  }

  /**
   * The topic is one this plugin could paginate for some reader: an ordinary
   * topic read without filters. Private messages, nested views and filtered
   * streams always stay continuous.
   */
  isEligibleTopic(topic) {
    const ps = topic?.postStream;
    return !!(
      this.enabled &&
      topic &&
      !topic.isPrivateMessage &&
      !topic.is_nested_view &&
      ps?.loaded &&
      ps.hasNoFilters &&
      !ps.filterRepliesToPostNumber &&
      !ps.filterUpwardsPostID
    );
  }

  /**
   * Saves through the plugin's endpoint. The previous preference stays in
   * effect until the server confirms; on failure the error propagates for
   * the caller to show.
   *
   * @param {{mode?: string, page_size?: string|number}} changes
   */
  async savePreference(changes) {
    const result = await ajax("/topic-pagination/preference.json", {
      type: "PUT",
      data: changes,
    });
    this.#store(result.preference);
    return this.preference;
  }

  /**
   * Bounded, permission-checked membership lookup against the viewer's own
   * stream. Exactly one of `postNumber` and `page` is used.
   */
  lookupPage(topicId, { pageSize, postNumber, page, background = false }) {
    const data = { per_page: pageSize };
    // A post numbered 0 is a real anchor (it maps to page 1), not a missing one.
    if (postNumber != null) {
      data.post_number = postNumber;
    } else {
      data.page = page;
    }

    return ajax(`/topic-pagination/t/${topicId}/page.json`, {
      data,
      headers: background ? { "Discourse-Background": "true" } : {},
    });
  }

  #store(stored) {
    this._stored = stored;
    this.currentUser?.set("topic_pagination", stored);
  }

  #routeWillChange(transition) {
    this.#poppedPath = null;
    if (!transition.to?.name?.startsWith("topic.")) {
      this.activePager?.cancel();
    }
  }
}
