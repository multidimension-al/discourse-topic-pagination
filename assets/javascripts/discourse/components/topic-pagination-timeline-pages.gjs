import Component from "@glimmer/component";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { wantsNewWindow } from "discourse/lib/intercept-click";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import { pagerFor } from "../lib/topic-pager.js";
import TopicPaginationJump from "./topic-pagination-jump.gjs";
import TopicPaginationModeMenu from "./topic-pagination-mode-menu.gjs";

/**
 * The topic's page controls inside core's timeline, on desktop beside the
 * posts and on mobile in the panel the progress bar opens: Previous, a
 * "Page X of Y" that opens Go to page, Next, and the reading mode menu.
 */
export default class TopicPaginationTimelinePages extends Component {
  @service topicPagination;

  get topic() {
    return this.args.outletArgs?.model;
  }

  get pager() {
    return pagerFor(this.topic?.postStream, { create: false });
  }

  get showPages() {
    return !!(this.pager?.active && this.pager.totalPages > 1);
  }

  get showModeMenu() {
    return (
      this.topicPagination.showTopicSwitch &&
      this.topicPagination.isEligibleTopic(this.topic)
    );
  }

  get show() {
    return this.showPages || this.showModeMenu;
  }

  get previousHref() {
    return this.pager.page > 1 ? this.pager.hrefFor(this.pager.page - 1) : null;
  }

  get nextHref() {
    return this.pager.isLastPage
      ? null
      : this.pager.hrefFor(this.pager.page + 1);
  }

  @action
  navigate(delta, event) {
    if (event && wantsNewWindow(event)) {
      return;
    }
    event?.preventDefault();
    this.pager.goToPage(this.pager.page + delta);
  }

  <template>
    {{#if this.show}}
      <div class="topic-pagination-timeline">
        {{#if this.showPages}}
          <nav
            aria-busy={{if this.pager.loading "true" "false"}}
            aria-label={{i18n "topic_pagination.nav.label_timeline"}}
            class="topic-pagination-timeline__pages"
          >
            {{#if this.previousHref}}
              <a
                aria-label={{i18n "topic_pagination.nav.previous"}}
                class="btn btn-default btn-small btn-icon no-text topic-pagination-timeline__prev"
                href={{this.previousHref}}
                rel="prev"
                title={{i18n "topic_pagination.nav.previous"}}
                {{on "click" (fn this.navigate -1)}}
              >{{dIcon "chevron-left"}}</a>
            {{else}}
              <span
                aria-hidden="true"
                class="btn btn-default btn-small btn-icon no-text topic-pagination-timeline__prev --disabled"
              >{{dIcon "chevron-left"}}</span>
            {{/if}}
            <TopicPaginationJump @pager={{this.pager}} @placement="left" />
            {{#if this.nextHref}}
              <a
                aria-label={{i18n "topic_pagination.nav.next"}}
                class="btn btn-default btn-small btn-icon no-text topic-pagination-timeline__next"
                href={{this.nextHref}}
                rel="next"
                title={{i18n "topic_pagination.nav.next"}}
                {{on "click" (fn this.navigate 1)}}
              >{{dIcon "chevron-right"}}</a>
            {{else}}
              <span
                aria-hidden="true"
                class="btn btn-default btn-small btn-icon no-text topic-pagination-timeline__next --disabled"
              >{{dIcon "chevron-right"}}</span>
            {{/if}}
          </nav>
        {{/if}}
        {{#if this.showModeMenu}}
          <TopicPaginationModeMenu @topic={{this.topic}} />
        {{/if}}
      </div>
    {{/if}}
  </template>
}
