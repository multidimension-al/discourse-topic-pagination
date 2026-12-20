import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { extractError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";
import {
  AUTO,
  CONTINUOUS,
  INHERIT,
  PAGINATED,
} from "../lib/topic-pagination-preferences.js";

/**
 * Preferences → Interface section. Each change is saved to the member's
 * account immediately (and only the signed-in member's own account), with
 * the outcome announced next to the control.
 */
export default class TopicPaginationPreferences extends Component {
  @service currentUser;
  @service topicPagination;

  @tracked saving = false;
  @tracked status = null;
  @tracked error = null;

  /** Admins can open other members' preferences; this edits only one's own. */
  get isOwnAccount() {
    return (
      this.currentUser &&
      this.args.outletArgs?.model?.id === this.currentUser.id
    );
  }

  get preference() {
    return this.topicPagination.preference;
  }

  get visible() {
    return (
      this.topicPagination.enabled &&
      this.isOwnAccount &&
      (this.preference.canChooseMode || this.preference.canChooseSize)
    );
  }

  get modeLabels() {
    const count = this.topicPagination.autoThreshold;
    return {
      // The short name: each mode is described by its own option below.
      [INHERIT]: i18n("topic_pagination.preferences.inherit_mode", {
        mode: i18n(`topic_pagination.switch.${this.preference.defaultMode}`),
      }),
      [CONTINUOUS]: i18n("topic_pagination.preferences.mode_continuous"),
      [PAGINATED]: i18n("topic_pagination.preferences.mode_paginated"),
      [AUTO]: i18n("topic_pagination.preferences.mode_auto", { count }),
    };
  }

  get modeOptions() {
    const labels = this.modeLabels;
    const current = this.preference.storedMode;
    return [INHERIT, AUTO, PAGINATED, CONTINUOUS].map((value) => ({
      value,
      label: labels[value],
      selected: value === current,
    }));
  }

  /** The size only matters when this member can read in pages. */
  get showSize() {
    return (
      this.preference.canChooseSize &&
      [PAGINATED, AUTO].includes(this.preference.mode)
    );
  }

  get sizeValue() {
    const stored = this.preference.storedSize;
    return stored && this.preference.allowedSizes.includes(stored)
      ? String(stored)
      : INHERIT;
  }

  get sizeOptions() {
    const current = this.sizeValue;
    return [
      {
        value: INHERIT,
        label: i18n("topic_pagination.preferences.inherit_size", {
          count: this.preference.defaultSize,
        }),
      },
      ...this.preference.allowedSizes.map((size) => ({
        value: String(size),
        label: i18n("topic_pagination.preferences.size_option", {
          count: size,
        }),
      })),
    ].map((option) => ({ ...option, selected: option.value === current }));
  }

  @action
  saveMode(event) {
    return this.#save({ mode: event.target.value || INHERIT });
  }

  @action
  saveSize(event) {
    return this.#save({ page_size: event.target.value || INHERIT });
  }

  async #save(changes) {
    this.saving = true;
    this.status = null;
    this.error = null;
    try {
      await this.topicPagination.savePreference(changes);
      this.status = i18n("topic_pagination.preferences.saved");
    } catch (e) {
      this.error = i18n("topic_pagination.preferences.save_failed", {
        reason: extractError(e),
      });
    } finally {
      this.saving = false;
    }
  }

  <template>
    {{#if this.visible}}
      <fieldset
        class="control-group topic-pagination-preferences"
        data-setting-name="topic-pagination"
      >
        <legend class="control-label">{{i18n
            "topic_pagination.preferences.title"
          }}</legend>

        {{#if this.preference.canChooseMode}}
          <div class="controls topic-pagination-preferences__mode">
            <label for="topic-pagination-mode">{{i18n
                "topic_pagination.preferences.mode_label"
              }}</label>
            {{! A native select, styled like core's, builds on every supported core:
                the ui-kit select component was renamed between releases. }}
            <select
              class="d-native-select d-select"
              disabled={{this.saving}}
              id="topic-pagination-mode"
              {{on "input" this.saveMode}}
            >
              {{#each this.modeOptions as |choice|}}
                <option
                  selected={{choice.selected}}
                  value={{choice.value}}
                >{{choice.label}}</option>
              {{/each}}
            </select>
          </div>
        {{/if}}

        {{#if this.showSize}}
          <div class="controls topic-pagination-preferences__size">
            <label for="topic-pagination-size">{{i18n
                "topic_pagination.preferences.size_label"
              }}</label>
            <select
              class="d-native-select d-select"
              disabled={{this.saving}}
              id="topic-pagination-size"
              {{on "input" this.saveSize}}
            >
              {{#each this.sizeOptions as |choice|}}
                <option
                  selected={{choice.selected}}
                  value={{choice.value}}
                >{{choice.label}}</option>
              {{/each}}
            </select>
          </div>
        {{/if}}

        <p class="instructions">{{i18n
            "topic_pagination.preferences.instructions"
          }}</p>

        <p class="topic-pagination-preferences__status" role="status">
          {{this.status}}
        </p>
        {{#if this.error}}
          <p
            class="topic-pagination-preferences__error alert alert-error"
            role="alert"
          >{{this.error}}</p>
        {{/if}}
      </fieldset>
    {{/if}}
  </template>
}
