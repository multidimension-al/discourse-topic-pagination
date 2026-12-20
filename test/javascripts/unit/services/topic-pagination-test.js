import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Unit | Service | topic-pagination", function (hooks) {
  setupTest(hooks);

  test("lookupPage sends a post numbered 0 as an anchor", async function (assert) {
    let params;
    pretender.get("/topic-pagination/t/7/page.json", (request) => {
      params = request.queryParams;
      return response({ page: 1, post_ids: [] });
    });

    const service = getOwner(this).lookup("service:topic-pagination");
    await service.lookupPage(7, { pageSize: 20, postNumber: 0 });

    assert.strictEqual(params.post_number, "0");
    assert.strictEqual(params.page, undefined);
  });

  test("lookupPage falls back to the page without an anchor", async function (assert) {
    let params;
    pretender.get("/topic-pagination/t/7/page.json", (request) => {
      params = request.queryParams;
      return response({ page: 3, post_ids: [] });
    });

    const service = getOwner(this).lookup("service:topic-pagination");
    await service.lookupPage(7, { pageSize: 20, page: 3 });

    assert.strictEqual(params.page, "3");
    assert.strictEqual(params.post_number, undefined);
  });
});
