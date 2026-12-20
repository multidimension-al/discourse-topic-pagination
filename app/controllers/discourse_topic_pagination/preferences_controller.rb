# frozen_string_literal: true

module ::DiscourseTopicPagination
  # The only write path for the stored preference. It always acts on the
  # signed-in member: there is no user parameter to point at anyone else.
  class PreferencesController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    requires_login

    CHANNEL = "/topic-pagination/preference"

    def update
      RateLimiter.new(current_user, "topic-pagination-preference", 30, 1.minute).performed!

      mode = params[:mode].nil? ? nil : params[:mode].to_s
      page_size = params[:page_size].nil? ? nil : params[:page_size].to_s
      preference = Preference.new(current_user)

      begin
        preference.update!(mode:, page_size:)
      rescue Preference::LockedError
        return(
          render_json_error(I18n.t("topic_pagination.errors.locked"), status: 403, type: "locked")
        )
      rescue Preference::InvalidError
        return(
          render_json_error(I18n.t("topic_pagination.errors.invalid"), status: 400, type: "invalid")
        )
      end

      # The member's other open tabs read the preference once at boot; tell
      # them, so a later reload can't switch their reading mode by surprise.
      MessageBus.publish(CHANNEL, { preference: preference.stored }, user_ids: [current_user.id])

      render json: {
               preference: preference.stored,
               resolved: {
                 mode: preference.resolved_mode,
                 page_size: preference.resolved_page_size,
               },
             }
    end
  end
end
