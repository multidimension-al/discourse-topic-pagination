# frozen_string_literal: true

module ::DiscourseTopicPagination
  # Every entry a bounded positive integer, no duplicates, and the current
  # default kept among them, so the site size is always one a member could
  # also pick.
  class AllowedPageSizesValidator
    def initialize(opts = {})
      @opts = opts
    end

    def valid_value?(value)
      @error = nil
      sizes = Preference.parse_sizes(value)
      if sizes.nil?
        @error = :invalid
        return false
      end
      if !sizes.include?(SiteSetting.topic_pagination_default_page_size.to_i)
        @error = :default_missing
        return false
      end
      true
    end

    def error_message
      if @error == :default_missing
        I18n.t(
          "site_settings.errors.topic_pagination_allowed_sizes_missing_default",
          size: SiteSetting.topic_pagination_default_page_size,
        )
      else
        I18n.t(
          "site_settings.errors.topic_pagination_allowed_sizes_invalid",
          max: Preference::MAX_PAGE_SIZE,
          count: Preference::MAX_ALLOWED_SIZES,
        )
      end
    end
  end

  class DefaultPageSizeValidator
    def initialize(opts = {})
      @opts = opts
    end

    def valid_value?(value)
      (Preference.allowed_sizes || []).include?(value.to_i)
    end

    def error_message
      I18n.t(
        "site_settings.errors.topic_pagination_default_size_not_allowed",
        sizes: SiteSetting.topic_pagination_allowed_page_sizes.to_s.split("|").join(", "),
      )
    end
  end
end
