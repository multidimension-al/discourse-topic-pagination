import Component from "@glimmer/component";
import { concat, fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import { wantsNewWindow } from "discourse/lib/intercept-click";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import I18n, { i18n } from "discourse-i18n";
import { pagerFor } from "../lib/topic-pager.js";
import { pageItems } from "../lib/topic-pagination-math.js";
import TopicPaginationJump from "./topic-pagination-jump.gjs";

const inc = (n) => n + 1;
const dec = (n) => n - 1;
const formatNumber = (n) => I18n.toNumber(n, { precision: 0 });

/**
 * Page links above (`@position="top"`) and below the posts of a paginated
 * topic, laid out like a classic forum: a quiet line of numbers at the top,
 * and at the bottom the post count, the current page and the same numbers,
 * with Reply. Links are permalinks to the first visible post of each page,
 * so they open in a new tab and survive copy and paste.
 */
export default class TopicPaginationNav extends Component {
  @service site;
  @service topicPagination;

  get topic() {
    return this.args.outletArgs?.model;
  }

  get pager() {
    return pagerFor(this.topic?.postStream, { create: false });
  }

  get position() {
    return this.args.position ?? "top";
  }

  get isTop() {
    return this.position === "top";
  }

  get linksHere() {
    const where = this.topicPagination.pageLinks;
    return where === "both" || where === this.position;
  }

  get active() {
    return !!this.pager?.active;
  }

  get showPages() {
    return this.active && this.linksHere && this.pager.totalPages > 1;
  }

  get showBar() {
    return this.showPages || this.canReply;
  }

  get showStatus() {
    return this.active && !!(this.pager.error || this.pager.loading);
  }

  get compact() {
    return this.site.mobileView;
  }

  get items() {
    const pager = this.pager;
    return pageItems(pager.page, pager.totalPages).map((page, index) =>
      page === null
        ? { gap: true, key: `gap-${index}` }
        : {
            page,
            key: `p-${page}`,
            current: page === pager.page,
            href: pager.hrefFor(page),
            label: i18n("topic_pagination.nav.page_label", { page }),
          }
    );
  }

  get previousHref() {
    return this.pager.page > 1 ? this.pager.hrefFor(this.pager.page - 1) : null;
  }

  get nextHref() {
    return this.pager.isLastPage
      ? null
      : this.pager.hrefFor(this.pager.page + 1);
  }

  // On a phone the page line is two small chevrons, which does not say
  // "there is more to read". A full-width link under the last post does.
  get showContinue() {
    return !!(
      this.active &&
      !this.isTop &&
      this.compact &&
      this.pager.totalPages > 1 &&
      this.nextHref
    );
  }

  get continueText() {
    return i18n("topic_pagination.nav.continue", {
      page: formatNumber(this.pager.page + 1),
      total: formatNumber(this.pager.totalPages),
    });
  }

  get navLabel() {
    return i18n(
      this.isTop
        ? "topic_pagination.nav.label_top"
        : "topic_pagination.nav.label_bottom"
    );
  }

  get postCountText() {
    return i18n("topic_pagination.nav.post_count", {
      count: this.pager.visibleCount,
      formattedCount: formatNumber(this.pager.visibleCount),
    });
  }

  get pageOfText() {
    return i18n("topic_pagination.nav.page_of", {
      page: formatNumber(this.pager.page),
      total: formatNumber(this.pager.totalPages),
    });
  }

  get newRepliesHref() {
    const page = this.pager?.newRepliesPage;
    return page ? this.pager.hrefFor(page) : null;
  }

  get showNewReplies() {
    return !!(
      this.active &&
      !this.isTop &&
      this.pager.newRepliesPage &&
      this.pager.newRepliesPage > this.pager.page
    );
  }

  get canReply() {
    return !!(
      !this.isTop &&
      this.active &&
      !this.pager.isLastPage &&
      this.topic?.details?.can_create_post
    );
  }

  get errorText() {
    const status = this.pager.error?.status;
    if (status === 403 || status === 404) {
      return i18n("topic_pagination.nav.error_access");
    }
    return i18n("topic_pagination.nav.error");
  }

  @action
  navigate(page, event) {
    if (event && wantsNewWindow(event)) {
      return;
    }
    event?.preventDefault();
    if (page === this.pager.page) {
      return;
    }
    this.pager.goToPage(page);
  }

  @action
  retry() {
    this.pager.retry();
  }

  @action
  reply() {
    getOwner(this).lookup("controller:topic")?.replyToPost?.();
  }

  <template>
    {{#if this.showContinue}}
      <a
        class="btn btn-primary topic-pagination-continue"
        href={{this.nextHref}}
        rel="next"
        {{on "click" (fn this.navigate (inc this.pager.page))}}
      >
        <span
          class="topic-pagination-continue__label"
        >{{this.continueText}}</span>
        {{dIcon "chevron-right"}}
      </a>
    {{/if}}

    {{#if this.showBar}}
      <div
        aria-busy={{if this.pager.loading "true" "false"}}
        class={{dConcatClass
          "topic-pagination"
          (concat "topic-pagination--" this.position)
          (if this.compact "topic-pagination--compact")
          (if this.pager.loading "topic-pagination--loading")
        }}
        data-topic-pagination={{this.position}}
      >
        {{#if this.canReply}}
          <DButton
            class="btn-primary topic-pagination__reply"
            @action={{this.reply}}
            @icon="reply"
            @label="topic_pagination.nav.reply"
          />
        {{/if}}

        {{#if this.showPages}}
          <nav aria-label={{this.navLabel}} class="topic-pagination__nav">
            {{#unless this.isTop}}
              <span class="topic-pagination__summary">
                <span
                  class="topic-pagination__post-count"
                >{{this.postCountText}}</span>
                {{#unless this.compact}}
                  <span aria-hidden="true">•</span>
                  <span
                    class="topic-pagination__page-of"
                  >{{this.pageOfText}}</span>
                {{/unless}}
              </span>
            {{/unless}}

            <ul class="topic-pagination__pages">
              {{#if this.previousHref}}
                <li class="topic-pagination__item">
                  <a
                    aria-label={{i18n "topic_pagination.nav.previous"}}
                    class="topic-pagination__link topic-pagination__prev"
                    href={{this.previousHref}}
                    rel="prev"
                    title={{i18n "topic_pagination.nav.previous"}}
                    {{on "click" (fn this.navigate (dec this.pager.page))}}
                  >{{dIcon "chevron-left"}}</a>
                </li>
              {{/if}}

              {{#if this.compact}}
                <li class="topic-pagination__item">
                  <TopicPaginationJump @pager={{this.pager}} />
                </li>
              {{else}}
                {{#each this.items key="key" as |item|}}
                  {{#if item.gap}}
                    <li
                      aria-hidden="true"
                      class="topic-pagination__item topic-pagination__gap"
                    >…</li>
                  {{else}}
                    <li class="topic-pagination__item">
                      <a
                        aria-current={{if item.current "page"}}
                        aria-label={{item.label}}
                        class={{dConcatClass
                          "topic-pagination__link topic-pagination__number"
                          (if item.current "--current")
                        }}
                        href={{item.href}}
                        {{on "click" (fn this.navigate item.page)}}
                      >{{item.page}}</a>
                    </li>
                  {{/if}}
                {{/each}}
              {{/if}}

              {{#if this.nextHref}}
                <li class="topic-pagination__item">
                  <a
                    aria-label={{i18n "topic_pagination.nav.next"}}
                    class="topic-pagination__link topic-pagination__next"
                    href={{this.nextHref}}
                    rel="next"
                    title={{i18n "topic_pagination.nav.next"}}
                    {{on "click" (fn this.navigate (inc this.pager.page))}}
                  >{{dIcon "chevron-right"}}</a>
                </li>
              {{/if}}
            </ul>
          </nav>
        {{/if}}
      </div>
    {{/if}}

    {{#if this.showStatus}}
      <div
        class={{dConcatClass
          "topic-pagination-status"
          (concat "topic-pagination-status--" this.position)
        }}
        role={{if this.pager.error "alert" "status"}}
      >
        {{#if this.pager.error}}
          <span class="topic-pagination-status__error">{{this.errorText}}</span>
          <DButton
            class="btn-default topic-pagination-status__retry"
            @action={{this.retry}}
            @label="topic_pagination.nav.retry"
          />
        {{else if this.isTop}}
          <span class="topic-pagination-status__loading">{{i18n
              "topic_pagination.nav.loading"
            }}</span>
        {{/if}}
      </div>
    {{/if}}

    {{#if this.showNewReplies}}
      <div class="topic-pagination-new-replies" role="status">
        {{#if this.newRepliesHref}}
          <a
            class="topic-pagination-new-replies__link"
            href={{this.newRepliesHref}}
            {{on "click" (fn this.navigate this.pager.newRepliesPage)}}
          >{{i18n
              "topic_pagination.nav.new_replies"
              page=this.pager.newRepliesPage
            }}</a>
        {{else}}
          <DButton
            class="btn-flat topic-pagination-new-replies__link"
            @action={{fn this.navigate this.pager.newRepliesPage null}}
            @translatedLabel={{i18n
              "topic_pagination.nav.new_replies"
              page=this.pager.newRepliesPage
            }}
          />
        {{/if}}
      </div>
    {{/if}}
  </template>
}
