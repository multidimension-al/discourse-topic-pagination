import {
  click,
  currentURL,
  fillIn,
  settled,
  visit,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import {
  acceptance,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";
import { setReconcileDelayForTesting } from "discourse/plugins/discourse-topic-pagination/discourse/lib/topic-pager";
import {
  idFor,
  idsIn,
  range,
  renderedPostNumbers,
  syntheticTopic,
  TOPIC_ID,
} from "../helpers/synthetic-topic.js";

const SETTINGS = {
  topic_pagination_enabled: true,
  topic_pagination_default_mode: "continuous",
  topic_pagination_allow_member_choice: true,
  topic_pagination_default_page_size: 20,
  topic_pagination_allowed_page_sizes: "10|15|20|25|50|100",
  topic_pagination_allow_member_page_size: true,
  topic_pagination_show_timeline: true,
  topic_pagination_show_topic_switch: true,
  topic_pagination_page_links: "both",
  topic_pagination_auto_threshold: 100,
};

const TOP = ".topic-pagination--top";
const BOTTOM = ".topic-pagination--bottom";
const TIMELINE = ".topic-pagination-timeline";

function deferred() {
  let resolve;
  const promise = new Promise((r) => (resolve = r));
  return { promise, resolve };
}

acceptance("Topic pagination | paginated reader", function (needs) {
  const topic = syntheticTopic({ count: 65 });

  needs.user({ topic_pagination: { mode: "paginated", page_size: null } });
  needs.settings(SETTINGS);
  needs.pretender((server, helper) => topic.install(server, helper));
  needs.hooks.beforeEach(() => {
    topic.clear();
    topic.state.numbers = range(1, 65);
    topic.state.delays = {};
    topic.state.failures = {};
    setReconcileDelayForTesting(0);
  });
  needs.hooks.afterEach(() => setReconcileDelayForTesting());

  test("opening post 43 renders exactly posts 41–60", async function (assert) {
    await visit(topic.url(43));

    assert.deepEqual(renderedPostNumbers(), range(41, 60), "page 3 members");
    assert
      .dom(`${BOTTOM} .topic-pagination__summary`)
      .hasText("65 posts • Page 3 of 4");
    assert
      .dom(`${TOP} .topic-pagination__number.--current`)
      .hasText("3")
      .hasAttribute("aria-current", "page");

    assert.strictEqual(topic.plugin().length, 1, "one page lookup");
    const batches = topic.batches();
    assert.strictEqual(batches.length, 1, "one batch for missing posts");
    assert.deepEqual(
      idsIn(batches[0]),
      range(58, 60).map(idFor),
      "only posts the topic view did not include are fetched"
    );
  });

  test("core cannot auto-load beyond the page edges", async function (assert) {
    await visit(topic.url(43));
    const stream = this.owner.lookup("controller:topic").model.postStream;
    assert.false(stream.canAppendMore, "no bottom auto-load");
    assert.false(stream.canPrependMore, "no top auto-load");

    topic.clear();
    await stream.appendMore();
    await stream.prependMore();
    assert.deepEqual(topic.state.requests, [], "no requests at either edge");
    assert.deepEqual(renderedPostNumbers(), range(41, 60), "page unchanged");
  });

  test("Previous loads 21–40 and records history", async function (assert) {
    await visit(topic.url(43));
    topic.clear();

    await click(`${TOP} .topic-pagination__prev`);

    assert.deepEqual(renderedPostNumbers(), range(21, 40));
    assert.true(
      currentURL().endsWith(`/${TOPIC_ID}/21`),
      "URL is page 2's anchor"
    );
    assert.strictEqual(topic.batches().length, 1, "one batch request");
  });

  test("Next from page 3 loads 61–65 and disables Next", async function (assert) {
    await visit(topic.url(43));
    await click(`${TOP} .topic-pagination__next`);

    assert.deepEqual(renderedPostNumbers(), range(61, 65));
    assert
      .dom(`${BOTTOM} .topic-pagination__summary`)
      .hasText("65 posts • Page 4 of 4");
    assert.dom(`${TOP} .topic-pagination__next`).doesNotExist("no Next");
    assert
      .dom(`${BOTTOM} .topic-pagination__reply`)
      .doesNotExist("composer's own Reply on the last page");
  });

  test("page links point at the first post of each page", async function (assert) {
    await visit(topic.url(43));
    const hrefs = [
      ...document.querySelectorAll(`${TOP} a.topic-pagination__number`),
    ].map((a) => [a.textContent.trim(), new URL(a.href).pathname]);
    assert.deepEqual(hrefs, [
      ["1", `/t/synthetic-topic/${TOPIC_ID}/1`],
      ["2", `/t/synthetic-topic/${TOPIC_ID}/21`],
      ["3", `/t/synthetic-topic/${TOPIC_ID}/41`],
      ["4", `/t/synthetic-topic/${TOPIC_ID}/61`],
    ]);
  });

  test("the top shows only page links and the bottom adds the post count and current page", async function (assert) {
    await visit(topic.url(43));

    assert
      .dom(`${TOP} .topic-pagination__summary`)
      .doesNotExist("top: links only");
    assert.dom(`${TOP} .topic-pagination__reply`).doesNotExist();
    assert
      .dom(`${BOTTOM} .topic-pagination__reply`)
      .exists("Reply before the last page");
    assert
      .dom(".topic-pagination__jump-input")
      .doesNotExist("no permanent jump form");
  });

  test("the timeline jump box validates and moves", async function (assert) {
    await visit(topic.url(1));
    assert
      .dom(`${TIMELINE} .topic-pagination-jump__trigger`)
      .hasText("Page 1 of 4");

    await click(`${TIMELINE} .topic-pagination-jump__trigger`);
    await fillIn(".topic-pagination-jump__input", "9");
    await click(".topic-pagination-jump__go");
    assert
      .dom(".topic-pagination-jump__error")
      .hasText("Enter a page number from 1 to 4.", "out of range rejected");
    assert.deepEqual(renderedPostNumbers(), range(1, 20), "still on page 1");

    await fillIn(".topic-pagination-jump__input", "4");
    await click(".topic-pagination-jump__go");
    assert.deepEqual(renderedPostNumbers(), range(61, 65));
    assert.dom(".topic-pagination-jump").doesNotExist("popover closed");
    assert
      .dom(`${TIMELINE} .topic-pagination-jump__trigger`)
      .hasText("Page 4 of 4");
  });

  test("the timeline Previous and Next move a page", async function (assert) {
    await visit(topic.url(43));
    await click(`${TIMELINE} a.topic-pagination-timeline__next`);
    assert.deepEqual(renderedPostNumbers(), range(61, 65));
    assert.dom(`${TIMELINE} a.topic-pagination-timeline__next`).doesNotExist();
    await click(`${TIMELINE} a.topic-pagination-timeline__prev`);
    assert.deepEqual(renderedPostNumbers(), range(41, 60));
  });

  test("page links can be limited to the bottom", async function (assert) {
    this.siteSettings.topic_pagination_page_links = "bottom";
    await visit(topic.url(43));
    assert.dom(`${TOP} .topic-pagination__pages`).doesNotExist();
    assert.dom(`${BOTTOM} .topic-pagination__pages`).exists();
  });

  test("the old page stays until the new one loads and stale responses are ignored", async function (assert) {
    await visit(topic.url(43));
    const gate = deferred();
    topic.state.delays.posts = gate.promise;
    topic.clear();

    const toNext = click(`${TOP} .topic-pagination__next`);
    await waitUntil(() => topic.batches().length === 1);
    assert.deepEqual(renderedPostNumbers(), range(41, 60), "old page kept");
    assert.dom(TOP).hasAttribute("aria-busy", "true");

    const toPrev = click(`${TOP} .topic-pagination__prev`);
    gate.resolve();
    await Promise.all([toNext, toPrev]);
    await settled();

    assert.deepEqual(renderedPostNumbers(), range(21, 40), "last request wins");
    assert.true(currentURL().endsWith(`/${TOPIC_ID}/21`));
  });

  test("a failed load keeps the page and offers retry", async function (assert) {
    await visit(topic.url(43));
    topic.state.failures.posts = 1;

    await click(`${TOP} .topic-pagination__next`);
    assert.deepEqual(renderedPostNumbers(), range(41, 60), "old page kept");
    assert.dom(".topic-pagination-status__error").exists();

    await click(".topic-pagination-status__retry");
    assert.deepEqual(renderedPostNumbers(), range(61, 65), "retry succeeds");
    assert.dom(".topic-pagination-status__error").doesNotExist();
  });

  test("a live reply on an earlier page updates totals without moving", async function (assert) {
    await visit(topic.url(43));
    topic.state.numbers.push(66);

    await publishToMessageBus(`/topic/${TOPIC_ID}`, {
      type: "created",
      id: idFor(66),
      post_number: 66,
      user_id: 999,
      username: "writer1",
    });
    await settled();

    assert.deepEqual(renderedPostNumbers(), range(41, 60), "reader not moved");
    assert
      .dom(`${BOTTOM} .topic-pagination__summary`)
      .hasText("66 posts • Page 3 of 4");
  });

  test("a live reply fills room on the last page but never overflows it", async function (assert) {
    topic.state.numbers = range(1, 59);
    await visit(topic.url(43));
    assert.deepEqual(renderedPostNumbers(), range(41, 59));

    topic.state.numbers.push(60);
    await publishToMessageBus(`/topic/${TOPIC_ID}`, {
      type: "created",
      id: idFor(60),
      post_number: 60,
      user_id: 999,
      username: "writer1",
    });
    await settled();
    assert.deepEqual(
      renderedPostNumbers(),
      range(41, 60),
      "appended into room"
    );

    topic.state.numbers.push(61);
    await publishToMessageBus(`/topic/${TOPIC_ID}`, {
      type: "created",
      id: idFor(61),
      post_number: 61,
      user_id: 999,
      username: "writer1",
    });
    await settled();
    assert.deepEqual(
      renderedPostNumbers(),
      range(41, 60),
      "page stays at capacity"
    );
    assert
      .dom(".topic-pagination-new-replies__link")
      .exists("new page offered");

    await click(".topic-pagination-new-replies__link");
    assert.deepEqual(renderedPostNumbers(), [61]);
  });

  test("deleting the only post on the last page clamps to the new last page", async function (assert) {
    topic.state.numbers = range(1, 61);
    await visit(topic.url(61));
    assert.deepEqual(renderedPostNumbers(), [61]);

    topic.state.numbers = range(1, 60);
    const stream = this.owner.lookup("controller:topic").model.postStream;
    await stream.removePosts([stream.findLoadedPost(idFor(61))]);
    await settled();

    assert.deepEqual(renderedPostNumbers(), range(41, 60));
    assert
      .dom(`${BOTTOM} .topic-pagination__summary`)
      .hasText("60 posts • Page 3 of 3");
  });

  test("filtered streams stay native", async function (assert) {
    await visit(`${topic.url()}?username_filters=writer1`);
    assert.dom(TOP).doesNotExist("no page nav");
    assert.deepEqual(topic.plugin(), [], "no page lookups");
  });

  test("a change made in another tab applies to the open topic", async function (assert) {
    await visit(topic.url(43));
    assert.dom(TOP).exists();

    await publishToMessageBus("/topic-pagination/preference", {
      preference: { mode: "continuous", page_size: null },
    });
    await settled();

    assert.dom(TOP).doesNotExist("pages gone");
    assert
      .dom(`${TIMELINE} .topic-pagination-mode__trigger`)
      .hasText("Continuous");
    assert.strictEqual(
      this.owner.lookup("service:current-user").topic_pagination.mode,
      "continuous"
    );
  });

  test("an echo of the tab's own preference changes nothing", async function (assert) {
    await visit(topic.url(43));
    const lookups = topic.plugin().length;

    await publishToMessageBus("/topic-pagination/preference", {
      preference: { mode: "paginated", page_size: null },
    });
    await settled();

    assert.deepEqual(renderedPostNumbers(), range(41, 60), "same page");
    assert.strictEqual(topic.plugin().length, lookups, "no new lookup");
  });
});

acceptance("Topic pagination | native modes", function (needs) {
  const topic = syntheticTopic({ count: 65 });
  let preferenceResponse;

  needs.user({ topic_pagination: { mode: "continuous", page_size: null } });
  needs.settings(SETTINGS);
  needs.pretender((server, helper) => {
    topic.install(server, helper);
    server.put("/topic-pagination/preference.json", () =>
      preferenceResponse(helper)
    );
  });
  needs.hooks.beforeEach(() => {
    topic.clear();
    topic.state.archetype = "regular";
    preferenceResponse = (helper) =>
      helper.response({
        preference: { mode: "paginated", page_size: null },
        resolved: { mode: "paginated", page_size: 20 },
      });
  });

  test("choosing pages in another tab paginates the open topic", async function (assert) {
    await visit(topic.url(43));
    assert.dom(TOP).doesNotExist();

    await publishToMessageBus("/topic-pagination/preference", {
      preference: { mode: "paginated", page_size: null },
    });
    await settled();

    assert.dom(TOP).exists("pages shown");
    assert.true(renderedPostNumbers().length <= 20, "one page rendered");
    assert.dom(`${TIMELINE} .topic-pagination-mode__trigger`).hasText("Pages");
  });

  test("continuous mode makes no extra requests", async function (assert) {
    await visit(topic.url(43));
    assert.dom(TOP).doesNotExist();
    assert.deepEqual(topic.plugin(), []);
    const stream = this.owner.lookup("controller:topic").model.postStream;
    assert.true(stream.canAppendMore, "native loading is untouched");
  });

  test("no page bar is shown to continuous readers", async function (assert) {
    await visit(topic.url(43));
    assert.dom(BOTTOM).doesNotExist();
    assert.dom(`${TIMELINE} .topic-pagination-timeline__pages`).doesNotExist();
    assert
      .dom(`${TIMELINE} .topic-pagination-mode__trigger`)
      .hasText("Continuous", "only the reading mode menu");
  });

  test("the reading mode menu saves the same preference and applies at once", async function (assert) {
    await visit(topic.url(43));
    await click(`${TIMELINE} .topic-pagination-mode__trigger`);
    assert
      .dom(".topic-pagination-mode__hint")
      .hasText("Applies to all topics. Also in Preferences → Interface.");
    assert
      .dom(".topic-pagination-mode__option[data-mode=continuous]")
      .hasAttribute("aria-pressed", "true");

    await click(".topic-pagination-mode__option[data-mode=paginated]");

    assert.dom(TOP).exists("pages shown");
    assert.dom(".topic-pagination-mode").doesNotExist("menu closed");
    assert.true(renderedPostNumbers().length <= 20, "one page rendered");
    assert.strictEqual(
      this.owner.lookup("service:current-user").topic_pagination.mode,
      "paginated",
      "account preference updated"
    );
  });

  test("a failed save keeps the previous preference and explains why", async function (assert) {
    preferenceResponse = (helper) =>
      helper.response(403, { errors: ["Locked"], error_type: "locked" });
    await visit(topic.url(43));

    await click(`${TIMELINE} .topic-pagination-mode__trigger`);
    await click(".topic-pagination-mode__option[data-mode=paginated]");

    assert.dom(".topic-pagination-mode__error").exists("menu stays open");
    assert.dom(TOP).doesNotExist("still continuous");
    assert
      .dom(".topic-pagination-mode__option[data-mode=continuous]")
      .hasAttribute("aria-pressed", "true");
  });
});

acceptance("Topic pagination | auto mode", function (needs) {
  const topic = syntheticTopic({ count: 65 });

  needs.user({ topic_pagination: { mode: "auto", page_size: null } });
  needs.settings(SETTINGS);
  needs.pretender((server, helper) => topic.install(server, helper));
  needs.hooks.beforeEach(() => {
    topic.clear();
    topic.state.numbers = range(1, 65);
    topic.state.archetype = "regular";
    setReconcileDelayForTesting(0);
  });
  needs.hooks.afterEach(() => setReconcileDelayForTesting());

  test("a topic at or under the threshold scrolls", async function (assert) {
    this.siteSettings.topic_pagination_auto_threshold = 65;
    await visit(topic.url(43));

    assert.dom(TOP).doesNotExist("no pages");
    assert.deepEqual(topic.plugin(), [], "no page lookups");
    assert
      .dom(`${TIMELINE} .topic-pagination-mode__trigger`)
      .hasText("Auto", "the choice is still auto");
  });

  test("a topic over the threshold opens in pages", async function (assert) {
    this.siteSettings.topic_pagination_auto_threshold = 64;
    await visit(topic.url(43));

    assert.deepEqual(renderedPostNumbers(), range(41, 60), "page 3");
    assert
      .dom(`${BOTTOM} .topic-pagination__summary`)
      .hasText("65 posts • Page 3 of 4");
    assert
      .dom(`${TIMELINE} .topic-pagination-mode__trigger`)
      .hasText("Auto", "still auto: only this topic is in pages");
    assert.strictEqual(
      this.owner.lookup("service:current-user").topic_pagination.mode,
      "auto",
      "nothing saved"
    );
  });

  test("the menu offers auto with the threshold", async function (assert) {
    this.siteSettings.topic_pagination_auto_threshold = 64;
    await visit(topic.url(43));
    await click(`${TIMELINE} .topic-pagination-mode__trigger`);

    assert
      .dom(".topic-pagination-mode__option[data-mode=auto]")
      .hasAttribute("aria-pressed", "true")
      .includesText("Pages for topics over 64 posts");
    assert.dom(".topic-pagination-mode__option").exists({ count: 3 });
  });
});

acceptance("Topic pagination | private messages", function (needs) {
  const topic = syntheticTopic({ count: 65, archetype: "private_message" });
  needs.user({ topic_pagination: { mode: "paginated", page_size: null } });
  needs.settings(SETTINGS);
  needs.pretender((server, helper) => topic.install(server, helper));

  test("private messages stay native", async function (assert) {
    await visit(topic.url(43));
    assert.dom(TOP).doesNotExist();
    assert.deepEqual(topic.plugin(), []);
  });
});

acceptance("Topic pagination | guest with paginated default", function (needs) {
  const topic = syntheticTopic({ count: 65 });
  needs.settings({ ...SETTINGS, topic_pagination_default_mode: "paginated" });
  needs.pretender((server, helper) => topic.install(server, helper));

  test("guests get the site default and no switch", async function (assert) {
    await visit(topic.url(43));
    assert.deepEqual(renderedPostNumbers(), range(41, 60));
    assert.dom(".topic-pagination-mode__trigger").doesNotExist();
  });
});

acceptance("Topic pagination | disabled", function (needs) {
  const topic = syntheticTopic({ count: 65 });
  needs.user({ topic_pagination: { mode: "paginated", page_size: null } });
  needs.settings({ ...SETTINGS, topic_pagination_enabled: false });
  needs.pretender((server, helper) => topic.install(server, helper));

  test("a disabled plugin leaves topics native", async function (assert) {
    await visit(topic.url(43));
    assert.dom(TOP).doesNotExist();
    assert.dom(".topic-pagination-mode__trigger").doesNotExist();
    assert.deepEqual(topic.plugin(), []);
  });
});
