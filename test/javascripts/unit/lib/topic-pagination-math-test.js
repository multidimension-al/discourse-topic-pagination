import { module, test } from "qunit";
import {
  clampPage,
  linkedPages,
  pageForIndex,
  pageItems,
  pageSlice,
  totalPages,
  visibleRange,
} from "discourse/plugins/discourse-topic-pagination/discourse/lib/topic-pagination-math";

module("Unit | Lib | topic-pagination-math", function () {
  test("page = floor(index / size) + 1 with the opening post at index 0", function (assert) {
    assert.strictEqual(pageForIndex(0, 20), 1, "opening post is on page 1");
    assert.strictEqual(pageForIndex(19, 20), 1, "20th post closes page 1");
    assert.strictEqual(pageForIndex(20, 20), 2, "21st post opens page 2");
    assert.strictEqual(pageForIndex(42, 20), 3, "post 43 is on page 3");
    assert.strictEqual(pageForIndex(-5, 20), 1, "negative index clamps");
  });

  test("totals across page boundaries", function (assert) {
    const cases = {
      0: 1,
      1: 1,
      19: 1,
      20: 1,
      21: 2,
      40: 2,
      41: 3,
      65: 4,
      1284: 65,
    };
    for (const [count, pages] of Object.entries(cases)) {
      assert.strictEqual(
        totalPages(Number(count), 20),
        pages,
        `${count} posts make ${pages} page(s)`
      );
    }
  });

  test("slices are half-open and the last page holds the remainder", function (assert) {
    assert.deepEqual(pageSlice(3, 20, 65), { start: 40, end: 60 }, "page 3");
    assert.deepEqual(pageSlice(4, 20, 65), { start: 60, end: 65 }, "page 4");
    assert.deepEqual(
      pageSlice(65, 20, 1284),
      { start: 1280, end: 1284 },
      "last of 1,284 has 4"
    );
    assert.deepEqual(pageSlice(1, 20, 0), { start: 0, end: 0 }, "empty");
    assert.deepEqual(
      pageSlice(9, 20, 65),
      { start: 65, end: 65 },
      "out of range is empty"
    );
  });

  test("visible ranges are one-based and empty when nothing is visible", function (assert) {
    assert.deepEqual(visibleRange(3, 20, 65), { first: 41, last: 60 });
    assert.deepEqual(visibleRange(4, 20, 65), { first: 61, last: 65 });
    assert.deepEqual(visibleRange(1, 20, 0), { first: 0, last: 0 });
  });

  test("clampPage rejects junk and clamps to the last page", function (assert) {
    assert.strictEqual(clampPage("abc", 5), 1);
    assert.strictEqual(clampPage(0, 5), 1);
    assert.strictEqual(clampPage(9, 5), 5);
    assert.strictEqual(clampPage("3", 5), 3);
    assert.strictEqual(clampPage(4, 0), 1, "empty topic has one page");
  });

  test("pageItems shows first, last, neighbours and ellipses", function (assert) {
    assert.deepEqual(pageItems(1, 1), [], "single page has no items");
    assert.deepEqual(pageItems(1, 4), [1, 2, 3, 4]);
    assert.deepEqual(pageItems(10, 65), [1, null, 8, 9, 10, 11, 12, null, 65]);
    assert.deepEqual(
      pageItems(4, 10),
      [1, 2, 3, 4, 5, 6, null, 10],
      "a single hidden page is shown instead of an ellipsis"
    );
  });

  test("linkedPages covers rendered numbers plus previous and next", function (assert) {
    assert.deepEqual(linkedPages(10, 65), [1, 8, 9, 10, 11, 12, 65]);
    assert.deepEqual(linkedPages(1, 1), []);
  });
});
