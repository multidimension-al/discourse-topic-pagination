# frozen_string_literal: true

module ::DiscourseTopicPagination
  # One member's stored topic navigation choice, and how it resolves against
  # the site settings.
  #
  # Nothing is ever written for a member who has not chosen: an absent field
  # means "inherit", so changing a site default reaches every inheriting member
  # on their next page load. The client performs the same resolution in
  # assets/javascripts/discourse/lib/topic-pagination-preferences.js; the two
  # are kept in step by spec/lib/preference_spec.rb and the QUnit unit tests.
  class Preference
    MODE_FIELD = "topic_pagination_mode"
    SIZE_FIELD = "topic_pagination_page_size"

    INHERIT = "inherit"
    CONTINUOUS = "continuous"
    PAGINATED = "paginated"
    # Pages only for topics longer than topic_pagination_auto_threshold;
    # decided per topic when it opens, so the stored choice stays "auto".
    AUTO = "auto"
    MODES = [CONTINUOUS, PAGINATED, AUTO].freeze

    MAX_PAGE_SIZE = 100
    MAX_ALLOWED_SIZES = 20

    class LockedError < StandardError
    end

    class InvalidError < StandardError
    end

    def self.allowed_sizes
      parse_sizes(SiteSetting.topic_pagination_allowed_page_sizes)
    end

    # Returns integers, or nil if any entry is not a bounded positive integer.
    def self.parse_sizes(raw)
      entries = raw.to_s.split("|").map(&:strip).reject(&:empty?)
      return nil if entries.empty? || entries.length > MAX_ALLOWED_SIZES
      sizes = entries.map { |entry| entry.match?(/\A[1-9]\d{0,2}\z/) ? entry.to_i : nil }
      return nil if sizes.any? { |size| size.nil? || size > MAX_PAGE_SIZE }
      return nil if sizes.uniq.length != sizes.length
      sizes
    end

    def self.site_page_size
      size = SiteSetting.topic_pagination_default_page_size.to_i
      sizes = allowed_sizes || []
      return size if sizes.include?(size)
      # Unreachable through the validators; a defensive floor for a value
      # written straight into the database.
      sizes.first || 20
    end

    def self.valid_page_size?(size)
      (allowed_sizes || []).include?(size.to_i)
    end

    def initialize(user)
      @user = user
    end

    # The raw stored values, as serialized to the member's own client.
    def stored
      { mode: stored_mode || INHERIT, page_size: stored_page_size }
    end

    def stored_mode
      return nil if @user.nil?
      value = @user.custom_fields[MODE_FIELD]
      MODES.include?(value) ? value : nil
    end

    def stored_page_size
      return nil if @user.nil?
      value = @user.custom_fields[SIZE_FIELD]
      value.presence&.to_i
    end

    def resolved_mode
      if !SiteSetting.topic_pagination_allow_member_choice
        return SiteSetting.topic_pagination_default_mode
      end
      stored_mode || SiteSetting.topic_pagination_default_mode
    end

    def resolved_page_size
      size = stored_page_size
      if SiteSetting.topic_pagination_allow_member_page_size && size &&
           (self.class.allowed_sizes || []).include?(size)
        return size
      end
      self.class.site_page_size
    end

    # Validates and writes the given changes. Keys that are absent are left
    # untouched; "inherit" deletes the stored value rather than copying the
    # current default into the account.
    def update!(mode: nil, page_size: nil)
      raise InvalidError if mode.nil? && page_size.nil?

      if !mode.nil?
        raise LockedError if !SiteSetting.topic_pagination_allow_member_choice
        raise InvalidError if !(MODES + [INHERIT]).include?(mode)
      end

      if !page_size.nil?
        raise LockedError if !SiteSetting.topic_pagination_allow_member_page_size
        if page_size != INHERIT
          raise InvalidError if !page_size.to_s.match?(/\A[1-9]\d{0,2}\z/)
          raise InvalidError if !(self.class.allowed_sizes || []).include?(page_size.to_i)
        end
      end

      if !mode.nil?
        if mode == INHERIT
          @user.custom_fields.delete(MODE_FIELD)
        else
          @user.custom_fields[MODE_FIELD] = mode
        end
      end

      if !page_size.nil?
        if page_size == INHERIT
          @user.custom_fields.delete(SIZE_FIELD)
        else
          @user.custom_fields[SIZE_FIELD] = page_size.to_i
        end
      end

      @user.save_custom_fields(true)
      self
    end
  end
end
