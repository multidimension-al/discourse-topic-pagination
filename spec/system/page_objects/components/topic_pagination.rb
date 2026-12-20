# frozen_string_literal: true

module PageObjects
  module Components
    class TopicPagination < PageObjects::Components::Base
      TOP = ".topic-pagination--top"
      BOTTOM = ".topic-pagination--bottom"

      def post_numbers
        all(".post-stream [data-post-number]", visible: :all)
          .map { |e| e["data-post-number"].to_i }
          .uniq
      end

      def has_posts?(numbers)
        has_css?(".post-stream [data-post-number='#{numbers.first}']", visible: :all) &&
          has_css?(".post-stream [data-post-number='#{numbers.last}']", visible: :all) &&
          has_no_css?(TOP + "[aria-busy='true']") && post_numbers == numbers.to_a
      end

      # The bottom line: "65 posts • Page 3 of 4".
      def has_summary?(text)
        pattern = Regexp.new(text.split(/\s+/).map { |w| Regexp.escape(w) }.join("\\s*"))
        has_css?("#{BOTTOM} .topic-pagination__summary", text: pattern)
      end

      def has_nav?
        has_css?(TOP)
      end

      def has_no_nav?
        has_no_css?(TOP)
      end

      def click_previous
        find("#{TOP} a.topic-pagination__prev").click
      end

      def click_next
        find("#{TOP} a.topic-pagination__next").click
      end

      # "Page X of Y" opens the Go to page box: in the timeline on desktop,
      # in the page line on phones.
      def jump_to(page_number)
        first(".topic-pagination-jump__trigger").click
        find(".topic-pagination-jump__input").fill_in(with: page_number.to_s)
        find(".topic-pagination-jump__go").click
      end

      def choose_mode(mode)
        find(".topic-pagination-mode__trigger").click
        find(".topic-pagination-mode__option[data-mode='#{mode}']").click
      end

      def has_switch?
        has_css?(".topic-pagination-mode__trigger")
      end

      def has_no_switch?
        has_no_css?(".topic-pagination-mode__trigger")
      end
    end
  end
end
