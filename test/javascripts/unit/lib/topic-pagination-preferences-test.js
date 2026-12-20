import { module, test } from "qunit";
import {
  autoThreshold,
  parseAllowedSizes,
  resolvePreference,
  sitePageSize,
} from "discourse/plugins/discourse-topic-pagination/discourse/lib/topic-pagination-preferences";

const settings = (overrides = {}) => ({
  topic_pagination_enabled: true,
  topic_pagination_default_mode: "continuous",
  topic_pagination_allow_member_choice: true,
  topic_pagination_default_page_size: 20,
  topic_pagination_allowed_page_sizes: "10|15|20|25|50|100",
  topic_pagination_allow_member_page_size: true,
  ...overrides,
});

module("Unit | Lib | topic-pagination-preferences", function () {
  test("parseAllowedSizes keeps bounded positive integers once", function (assert) {
    assert.deepEqual(parseAllowedSizes("10|15|20"), [10, 15, 20]);
    assert.deepEqual(
      parseAllowedSizes("0|-5|abc|101|20|20|05| 25 "),
      [20, 25],
      "junk, zero, >100, leading zeros and duplicates are dropped"
    );
    assert.deepEqual(parseAllowedSizes(undefined), []);
  });

  test("a site size missing from the list falls back to the first allowed", function (assert) {
    assert.strictEqual(sitePageSize(settings()), 20);
    assert.strictEqual(
      sitePageSize(settings({ topic_pagination_default_page_size: 30 })),
      10
    );
  });

  test("guests and missing preferences inherit the site default", function (assert) {
    const guest = resolvePreference(
      settings({ topic_pagination_default_mode: "paginated" }),
      null,
      false
    );
    assert.strictEqual(guest.mode, "paginated");
    assert.strictEqual(guest.pageSize, 20);
    assert.false(guest.canChooseMode, "guests cannot choose");

    const member = resolvePreference(settings(), {}, true);
    assert.strictEqual(member.storedMode, "inherit", "missing means inherit");
    assert.strictEqual(member.mode, "continuous");
  });

  test("explicit choices win and survive default changes", function (assert) {
    const stored = { mode: "paginated", page_size: 50 };
    for (const mode of ["continuous", "paginated", "auto"]) {
      const resolved = resolvePreference(
        settings({ topic_pagination_default_mode: mode }),
        stored,
        true
      );
      assert.strictEqual(resolved.mode, "paginated", `default ${mode}`);
      assert.strictEqual(resolved.pageSize, 50);
    }
  });

  test("locks apply the site values without discarding the stored ones", function (assert) {
    const stored = { mode: "continuous", page_size: 50 };
    const resolved = resolvePreference(
      settings({
        topic_pagination_default_mode: "paginated",
        topic_pagination_allow_member_choice: false,
        topic_pagination_allow_member_page_size: false,
      }),
      stored,
      true
    );
    assert.strictEqual(resolved.mode, "paginated");
    assert.strictEqual(resolved.pageSize, 20);
    assert.strictEqual(resolved.storedMode, "continuous", "stored mode kept");
    assert.strictEqual(resolved.storedSize, 50, "stored size kept");
  });

  test("retired or invalid sizes fall back to the site size", function (assert) {
    const resolved = resolvePreference(
      settings({ topic_pagination_allowed_page_sizes: "10|20" }),
      { mode: "paginated", page_size: 50 },
      true
    );
    assert.strictEqual(resolved.pageSize, 20);
  });

  test("a disabled plugin always resolves to continuous", function (assert) {
    const resolved = resolvePreference(
      settings({ topic_pagination_enabled: false }),
      { mode: "paginated" },
      true
    );
    assert.strictEqual(resolved.mode, "continuous");
    assert.false(resolved.enabled);
  });

  test("auto is a choice members can store, and the fallback default", function (assert) {
    assert.strictEqual(
      resolvePreference(settings(), { mode: "auto" }, true).mode,
      "auto"
    );
    assert.strictEqual(
      resolvePreference(
        settings({ topic_pagination_default_mode: "sideways" }),
        null,
        false
      ).mode,
      "auto",
      "an unknown default falls back to auto"
    );
  });

  test("autoThreshold reads the setting and falls back to 100", function (assert) {
    assert.strictEqual(
      autoThreshold({ topic_pagination_auto_threshold: 30 }),
      30
    );
    assert.strictEqual(
      autoThreshold({ topic_pagination_auto_threshold: "250" }),
      250
    );
    assert.strictEqual(
      autoThreshold({ topic_pagination_auto_threshold: 0 }),
      100
    );
    assert.strictEqual(autoThreshold({}), 100);
  });
});
