# frozen_string_literal: true

module ::DiscourseTopicPagination
  # Read-only page membership lookup. Access is decided by core's TopicView
  # constructor, which raises the same NotFound / InvalidAccess the topic page
  # itself would for this viewer.
  class PagesController < ::ApplicationController
    requires_plugin PLUGIN_NAME

    def show
      per_page = params.require(:per_page).to_i
      raise Discourse::InvalidParameters.new(:per_page) if !Preference.valid_page_size?(per_page)

      if params[:post_number].present?
        post_number = params[:post_number].to_i
        raise Discourse::InvalidParameters.new(:post_number) if post_number.negative?
      elsif params[:page].present?
        page = params[:page].to_i
        raise Discourse::InvalidParameters.new(:page) if page < 1
      else
        raise Discourse::InvalidParameters.new(:post_number)
      end

      lookup = PageLookup.new(topic_id: params[:topic_id], user: current_user, per_page:)
      # Private messages, and any non-regular archetype, stay on the native
      # reader; there is nothing for this endpoint to answer.
      raise Discourse::NotFound if !lookup.topic.regular?

      result = post_number ? lookup.for_post_number(post_number) : lookup.for_page(page)
      render json: result.to_h
    end
  end
end
