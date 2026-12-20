import { select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const SETTINGS = {
  topic_pagination_enabled: true,
  topic_pagination_default_mode: "continuous",
  topic_pagination_allow_member_choice: true,
  topic_pagination_default_page_size: 20,
  topic_pagination_allowed_page_sizes: "10|15|20|25|50|100",
  topic_pagination_allow_member_page_size: true,
  topic_pagination_show_timeline: true,
};

acceptance("Topic pagination | preferences", function (needs) {
  let saved;
  needs.user({ topic_pagination: { mode: "inherit", page_size: null } });
  needs.settings(SETTINGS);
  needs.pretender((server, helper) => {
    server.put("/topic-pagination/preference.json", (request) => {
      saved = Object.fromEntries(new URLSearchParams(request.requestBody));
      return helper.response({
        preference: { mode: saved.mode ?? "inherit", page_size: null },
        resolved: { mode: saved.mode ?? "continuous", page_size: 20 },
      });
    });
  });
  needs.hooks.beforeEach(() => (saved = null));

  test("inherit shows the resolved default and size appears only when relevant", async function (assert) {
    await visit("/u/eviltrout/preferences/interface");

    assert
      .dom(".topic-pagination-preferences__mode option:first-child")
      .includesText("Site default — Continuous");
    assert.dom(".topic-pagination-preferences__size").doesNotExist();

    await select(".topic-pagination-preferences__mode select", "paginated");

    assert.deepEqual(
      saved,
      { mode: "paginated" },
      "only the changed field is sent"
    );
    assert.dom(".topic-pagination-preferences__size").exists();
  });

  test("other members' preference pages do not show the controls", async function (assert) {
    await visit("/u/charlie/preferences/interface");
    assert.dom(".topic-pagination-preferences").doesNotExist();
  });
});
