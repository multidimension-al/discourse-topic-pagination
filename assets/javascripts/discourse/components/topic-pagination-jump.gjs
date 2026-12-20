import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import I18n, { i18n } from "discourse-i18n";

let nextId = 0;
const formatNumber = (n) => I18n.toNumber(n, { precision: 0 });

/**
 * "Page X of Y" that opens a small Go to page box, so the jump is one tap
 * away without a permanent form on the page.
 *
 * @param {TopicPager} pager
 * @param {string} [placement] float-kit placement of the popover
 */
export default class TopicPaginationJump extends Component {
  @tracked value = "";
  @tracked error = null;

  id = `topic-pagination-jump-${++nextId}`;

  get pager() {
    return this.args.pager;
  }

  get label() {
    return i18n("topic_pagination.nav.page_of", {
      page: formatNumber(this.pager.page),
      total: formatNumber(this.pager.totalPages),
    });
  }

  @action
  reset() {
    this.value = "";
    this.error = null;
  }

  @action
  update(event) {
    this.value = event.target.value;
    this.error = null;
  }

  @action
  submit(close, event) {
    event.preventDefault();
    const total = this.pager.totalPages;
    const value = String(this.value).trim();
    const page = /^\d+$/.test(value) ? Number.parseInt(value, 10) : NaN;

    if (!(page >= 1 && page <= total)) {
      this.error = i18n("topic_pagination.nav.jump_invalid", { total });
      return;
    }

    close();
    if (page !== this.pager.page) {
      this.pager.goToPage(page);
    }
  }

  <template>
    <DMenu
      aria-current="page"
      @autofocus={{true}}
      @identifier="topic-pagination-jump"
      @label={{this.label}}
      @modalForMobile={{true}}
      @onClose={{this.reset}}
      @placement={{if @placement @placement "bottom"}}
      @title={{i18n "topic_pagination.nav.jump_title"}}
      @triggerClass="btn-flat btn-small topic-pagination-jump__trigger"
    >
      <:content as |menu|>
        <form
          class="topic-pagination-jump"
          novalidate
          {{on "submit" (fn this.submit menu.close)}}
        >
          <label class="topic-pagination-jump__label" for={{this.id}}>
            {{i18n "topic_pagination.nav.jump_label"}}
          </label>
          <div class="topic-pagination-jump__row">
            <input
              aria-describedby="{{this.id}}-hint"
              aria-invalid={{if this.error "true" "false"}}
              class="topic-pagination-jump__input"
              id={{this.id}}
              inputmode="numeric"
              max={{this.pager.totalPages}}
              min="1"
              placeholder={{formatNumber this.pager.page}}
              type="number"
              value={{this.value}}
              {{on "input" this.update}}
            />
            <DButton
              class="btn-primary topic-pagination-jump__go"
              type="submit"
              @label="topic_pagination.nav.go"
            />
          </div>
          {{#if this.error}}
            <p
              class="topic-pagination-jump__error"
              id="{{this.id}}-hint"
              role="alert"
            >{{this.error}}</p>
          {{else}}
            <p class="topic-pagination-jump__hint" id="{{this.id}}-hint">
              {{i18n
                "topic_pagination.nav.jump_hint"
                total=this.pager.totalPages
              }}
            </p>
          {{/if}}
        </form>
      </:content>
    </DMenu>
  </template>
}
