import { cloneJSON } from "discourse/lib/object";
import topicFixtures from "discourse/tests/fixtures/topic";
import {
  linkedPages,
  totalPages,
} from "discourse/plugins/discourse-topic-pagination/discourse/lib/topic-pagination-math";

export const TOPIC_ID = 9065;
export const SLUG = "synthetic-topic";
export const idFor = (postNumber) => 100000 + postNumber;

/**
 * A synthetic regular topic plus a pretender-backed server for core's topic
 * endpoints and the plugin's page lookup, mirroring the server's semantics.
 * Requests are recorded so tests can assert what was fetched.
 */
export function syntheticTopic({ count = 65, archetype = "regular" } = {}) {
  const base = cloneJSON(topicFixtures["/t/280/1.json"]);
  const postTemplate = base.post_stream.posts[1];
  const state = {
    numbers: Array.from({ length: count }, (_, i) => i + 1),
    requests: [],
    delays: {},
    failures: {},
    archetype,
  };

  const post = (n) => ({
    ...cloneJSON(postTemplate),
    id: idFor(n),
    post_number: n,
    topic_id: TOPIC_ID,
    topic_slug: SLUG,
    cooked: `<p>Synthetic post ${n}</p>`,
    read: true,
    reply_to_post_number: null,
    username: `writer${n % 5}`,
  });

  const topicView = (near) => {
    const t = cloneJSON(base);
    const { numbers } = state;
    const index = Math.max(
      0,
      numbers.findIndex((n) => n >= near)
    );
    const start = Math.max(0, Math.min(index - 5, numbers.length - 20));
    Object.assign(t, {
      id: TOPIC_ID,
      slug: SLUG,
      title: "Synthetic topic",
      fancy_title: "Synthetic topic",
      archetype: state.archetype,
      posts_count: numbers.length,
      highest_post_number: numbers.at(-1) ?? 0,
      last_read_post_number: 0,
      suggested_topics: [],
      chunk_size: 20,
    });
    t.details = {
      ...t.details,
      allowed_users: [],
      allowed_groups: [],
      participants: [],
    };
    t.post_stream = {
      stream: numbers.map(idFor),
      posts: numbers.slice(start, start + 20).map(post),
    };
    return t;
  };

  const lookup = (params) => {
    const perPage = Number(params.per_page);
    const { numbers } = state;
    const total = totalPages(numbers.length, perPage);
    let page;
    if (params.post_number) {
      const target = Number(params.post_number);
      let index = numbers.filter((n) => n < target).length;
      index = Math.min(index, Math.max(numbers.length - 1, 0));
      page = Math.floor(index / perPage) + 1;
    } else {
      page = Math.min(Math.max(Number(params.page), 1), total);
    }
    const members = numbers.slice((page - 1) * perPage, page * perPage);
    const pageLinks = {};
    for (const p of linkedPages(page, total)) {
      pageLinks[p] = numbers[(p - 1) * perPage];
    }
    return {
      page,
      per_page: perPage,
      total_pages: total,
      visible_count: numbers.length,
      post_ids: members.map(idFor),
      target_post_id: members[0] ? idFor(members[0]) : null,
      target_post_number: members[0] ?? null,
      page_links: pageLinks,
    };
  };

  const respond = async (key, helper, body) => {
    if (state.delays[key]) {
      await state.delays[key];
    }
    if (state.failures[key]) {
      state.failures[key]--;
      return helper.response(500, { errors: ["synthetic failure"] });
    }
    return helper.response(body());
  };

  function install(server, helper) {
    const record = (request) =>
      state.requests.push(
        `${request.method} ${request.url.replace(/^https?:\/\/[^/]+/, "")}`
      );

    server.get(`/t/${TOPIC_ID}.json`, (request) => {
      record(request);
      return helper.response(topicView(1));
    });
    server.get(`/t/${TOPIC_ID}/:near.json`, (request) => {
      record(request);
      const near = Number(request.url.match(/\/t\/\d+\/(\d+)\.json/)?.[1]);
      return helper.response(topicView(near || 1));
    });
    server.get(`/t/${TOPIC_ID}/posts.json`, (request) => {
      record(request);
      const ids = [].concat(
        request.queryParams["post_ids[]"] ?? request.queryParams.post_ids ?? []
      );
      return respond("posts", helper, () => ({
        post_stream: {
          posts: ids
            .map(Number)
            .map((id) => id - 100000)
            .filter((n) => state.numbers.includes(n))
            .map(post),
        },
      }));
    });
    server.get(`/topic-pagination/t/${TOPIC_ID}/page.json`, async (request) => {
      record(request);
      return respond("page", helper, () => lookup(request.queryParams));
    });
    server.post("/topics/timings", () => helper.response(200, {}));
  }

  return {
    state,
    install,
    post,
    url: (n) => `/t/${SLUG}/${TOPIC_ID}${n ? `/${n}` : ""}`,
    plugin: () => state.requests.filter((r) => r.includes("topic-pagination")),
    batches: () => state.requests.filter((r) => r.includes("/posts.json")),
    clear: () => (state.requests.length = 0),
  };
}

export function renderedPostNumbers() {
  return [
    ...new Set(
      [...document.querySelectorAll(".post-stream [data-post-number]")].map(
        (e) => Number(e.dataset.postNumber)
      )
    ),
  ];
}

export function range(first, last) {
  return Array.from({ length: last - first + 1 }, (_, i) => first + i);
}

export function idsIn(request) {
  return [...request.matchAll(/post_ids%5B%5D=(\d+)|post_ids\[\]=(\d+)/g)].map(
    (m) => Number(m[1] ?? m[2])
  );
}
