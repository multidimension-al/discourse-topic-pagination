import { module, test } from "qunit";
import DiscourseURL from "discourse/lib/url";
import PostStream from "discourse/models/post-stream";
import {
  missingPostStreamMembers,
  missingUrlMembers,
} from "discourse/plugins/discourse-topic-pagination/discourse/lib/topic-pagination-compat";

module("Unit | Lib | topic-pagination-compat", function () {
  test("the running core exposes every member the reader relies on", function (assert) {
    assert.deepEqual(missingPostStreamMembers(PostStream), []);
    assert.deepEqual(missingUrlMembers(DiscourseURL), []);
  });

  test("missing members are reported so the plugin can fall back", function (assert) {
    class Partial {
      get canAppendMore() {
        return true;
      }

      refresh() {}
    }
    const missing = missingPostStreamMembers(Partial);
    assert.true(missing.includes("appendMore"), "method reported");
    assert.true(missing.includes("canPrependMore"), "getter reported");
    assert.false(missing.includes("refresh"), "present method not reported");
    assert.deepEqual(missingPostStreamMembers(null), ["PostStream"]);
    assert.deepEqual(missingUrlMembers({ routeTo() {} }), [
      "DiscourseURL.pushState",
      "DiscourseURL.replaceState",
      "DiscourseURL.jumpToPost",
    ]);
  });
});
