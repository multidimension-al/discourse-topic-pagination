# frozen_string_literal: true

# name: discourse-topic-pagination
# about: Lets members read ordinary topics as numbered pages with a definite end, or with the standard continuous stream, each by their own preference.
# version: 0.1.0
# authors: Multidimension.al
# url: https://github.com/multidimension-al/discourse-topic-pagination
# required_version: 2026.8.0

enabled_site_setting :topic_pagination_enabled

register_asset "stylesheets/topic-pagination.scss"

register_svg_icon "book-open"
register_svg_icon "bars-staggered"
register_svg_icon "check"
register_svg_icon "chevron-left"
register_svg_icon "chevron-right"

module ::DiscourseTopicPagination
  PLUGIN_NAME = "discourse-topic-pagination"
end

require_relative "lib/discourse_topic_pagination/engine"
require_relative "lib/discourse_topic_pagination/preference"
require_relative "lib/discourse_topic_pagination/validators"

# `required_version` names a release, and builds from `latest` carry a
# prerelease version string ("2026.8.0-latest.1") that RubyGems sorts below
# it, so the earliest core this activates on is the 2026.8.0 release itself.
# See docs/compatibility.md.

after_initialize do
  require_relative "lib/discourse_topic_pagination/page_lookup"
  require_relative "app/controllers/discourse_topic_pagination/preferences_controller"
  require_relative "app/controllers/discourse_topic_pagination/pages_controller"

  # Typed so a stray value written through some other path is coerced, and so
  # core never treats these as editable through PUT /u/:username: the only
  # write path is PreferencesController, which validates.
  register_user_custom_field_type(DiscourseTopicPagination::Preference::MODE_FIELD, :string)
  register_user_custom_field_type(DiscourseTopicPagination::Preference::SIZE_FIELD, :integer)

  # Only the signed-in member's own stored choices, and only the raw stored
  # values: the client resolves them against the (already public) site
  # settings, so a default change applies on the member's next page load
  # without rewriting any account.
  add_to_serializer(
    :current_user,
    :topic_pagination,
    include_condition: -> { SiteSetting.topic_pagination_enabled },
  ) { DiscourseTopicPagination::Preference.new(object).stored }

  # Ids of posts numbered below 1 in the viewer's stream, which take no page
  # slot. Empty for almost every topic; one indexed lookup otherwise.
  add_to_serializer(
    :topic_view,
    :topic_pagination_unpaged_post_ids,
    include_condition: -> { SiteSetting.topic_pagination_enabled },
  ) { object.filtered_posts.where("posts.post_number < 1").pluck(:id) }
end
