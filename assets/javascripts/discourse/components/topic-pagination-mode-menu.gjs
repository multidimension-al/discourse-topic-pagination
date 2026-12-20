import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import { extractError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import { pagerFor } from "../lib/topic-pager.js";
import {
  AUTO,
  CONTINUOUS,
  PAGINATED,
} from "../lib/topic-pagination-preferences.js";

/**
 * Reading mode menu in the topic timeline. It writes the member's account
 * preference, the same one Preferences → Interface edits, so the choice
 * applies to every topic, and the menu says so.
 *
 * @param {Topic} topic
 */
export default class TopicPaginationModeMenu extends Component {
  @service topicPagination;

  @tracked saving = false;
  @tracked error = null;

  get mode() {
    return this.topicPagination.preference.mode;
  }

  /** This topic is on screen in pages, which in Auto mode depends on its length. */
  get isPaginated() {
    return !!pagerFor(this.args.topic?.postStream, { create: false })?.active;
  }

  get label() {
    return i18n(`topic_pagination.switch.${this.mode}`);
  }

  get title() {
    return i18n("topic_pagination.switch.title", { mode: this.label });
  }

  get options() {
    return [AUTO, PAGINATED, CONTINUOUS].map((mode) => ({
      mode,
      selected: this.mode === mode,
      label: i18n(`topic_pagination.switch.${mode}`),
      description: i18n(`topic_pagination.switch.${mode}_description`, {
        count: this.topicPagination.autoThreshold,
      }),
    }));
  }

  @action
  clearError() {
    this.error = null;
  }

  @action
  async choose(mode, close) {
    if (this.saving) {
      return;
    }
    if (mode === this.mode) {
      close();
      return;
    }

    this.saving = true;
    this.error = null;
    try {
      await this.topicPagination.savePreference({ mode });
    } catch (e) {
      // The previous preference is still in effect: nothing was applied.
      this.error = i18n("topic_pagination.switch.save_failed", {
        reason: extractError(e),
      });
      return;
    } finally {
      this.saving = false;
    }

    close();
    await pagerFor(this.args.topic.postStream).applyPreference();
  }

  <template>
    <DMenu
      data-mode={{this.mode}}
      @icon={{if this.isPaginated "book-open" "bars-staggered"}}
      @identifier="topic-pagination-mode"
      @label={{this.label}}
      @modalForMobile={{true}}
      @onClose={{this.clearError}}
      @placement="left"
      @title={{this.title}}
      @triggerClass="btn-flat btn-small topic-pagination-mode__trigger"
    >
      <:content as |menu|>
        <div class="topic-pagination-mode">
          <DDropdownMenu
            aria-label={{i18n "topic_pagination.switch.label"}}
            as |dropdown|
          >
            {{#each this.options key="mode" as |option|}}
              <dropdown.item>
                <DButton
                  aria-pressed={{if option.selected "true" "false"}}
                  class="btn-transparent topic-pagination-mode__option
                    {{if option.selected '--selected'}}"
                  data-mode={{option.mode}}
                  @action={{fn this.choose option.mode menu.close}}
                  @disabled={{this.saving}}
                >
                  <span class="topic-pagination-mode__check">
                    {{#if option.selected}}{{dIcon "check"}}{{/if}}
                  </span>
                  <span class="topic-pagination-mode__text">
                    <span
                      class="topic-pagination-mode__name"
                    >{{option.label}}</span>
                    <span
                      class="topic-pagination-mode__description"
                    >{{option.description}}</span>
                  </span>
                </DButton>
              </dropdown.item>
            {{/each}}
          </DDropdownMenu>
          {{#if this.error}}
            <p class="topic-pagination-mode__error" role="alert">
              {{this.error}}
            </p>
          {{else}}
            <p class="topic-pagination-mode__hint">
              {{i18n "topic_pagination.switch.applies_everywhere"}}
            </p>
          {{/if}}
        </div>
      </:content>
    </DMenu>
  </template>
}
