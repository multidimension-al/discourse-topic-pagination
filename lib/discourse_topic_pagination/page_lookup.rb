# frozen_string_literal: true

module ::DiscourseTopicPagination
  # Resolves page membership against the viewer's own authorized post stream.
  #
  # The stream comes from core's TopicView, so every visibility rule core
  # applies to the topic page — whispers, deleted posts, ignored users, custom
  # default scopes registered by other plugins — applies here unchanged. Only
  # identifiers from that stream, and its length, are ever returned: a post the
  # viewer cannot see contributes neither an id nor a count.
  #
  # Posts numbered below 1 (a plugin can place a post before the opening post,
  # for example a pinned summary) sit before page 1 and take no page slot:
  # they are returned with page 1 as `unpaged_post_ids`, ahead of its members,
  # and are left out of every count and position.
  #
  # The client asks once per page change rather than slicing the stream core
  # sent it: that stream goes stale as posts are deleted, restored or moved,
  # and core omits it altogether for topics at or above
  # TopicView::MEGA_TOPIC_POSTS_COUNT.
  class PageLookup
    Result =
      Struct.new(
        :page,
        :per_page,
        :total_pages,
        :visible_count,
        :post_ids,
        :target_post_id,
        :target_post_number,
        :page_links,
        :unpaged_post_ids,
        keyword_init: true,
      )

    # Must match NEARBY_PAGES in assets/javascripts/discourse/lib/topic-pagination-math.js.
    NEARBY_PAGES = 2

    def self.linked_pages(current, total)
      pages = [1, total, current - 1, current + 1]
      ((current - NEARBY_PAGES)..(current + NEARBY_PAGES)).each { |p| pages << p }
      # pageItems shows a lone elided page rather than an ellipsis for it.
      pages << 2 if current - NEARBY_PAGES == 3
      pages << total - 1 if current + NEARBY_PAGES == total - 2
      pages.select { |p| p.between?(1, total) }.uniq.sort
    end

    def initialize(topic_id:, user:, per_page:)
      @per_page = per_page
      # `post_ids: [0]` keeps TopicView from loading and serializing a chunk of
      # posts we would discard: only its filtered scope is used.
      @topic_view =
        TopicView.new(
          topic_id.to_i,
          user,
          post_ids: [0],
          include_suggested: false,
          include_related: false,
        )
    end

    def topic
      @topic_view.topic
    end

    def for_post_number(post_number)
      scope = paged_posts
      sort_order = post_number.to_i < 1 ? nil : sort_order_for(post_number.to_i)

      index = sort_order ? scope.where("posts.sort_order < ?", sort_order).count : 0
      count = scope.count
      # Core's own near-post rule (TopicView#filter_posts_near): the first
      # visible post at or after the requested one, else the last visible.
      index = count - 1 if index >= count
      index = 0 if index.negative?
      build(count:, page: count.zero? ? 1 : (index / @per_page) + 1, target_index: index)
    end

    def for_page(page)
      count = paged_posts.count
      total = total_pages(count)
      page = page.to_i.clamp(1, total)
      build(count:, page:, target_index: (page - 1) * @per_page)
    end

    def unpaged_post_ids
      @unpaged_post_ids ||= @topic_view.filtered_posts.where("posts.post_number < 1").pluck(:id)
    end

    private

    def paged_posts
      @topic_view.filtered_posts.where("posts.post_number >= 1")
    end

    def total_pages(count)
      count.zero? ? 1 : (count.to_f / @per_page).ceil
    end

    def build(count:, page:, target_index:)
      ids =
        if count.zero?
          []
        else
          paged_posts.offset((page - 1) * @per_page).limit(@per_page).pluck(:id)
        end
      target_id = ids[target_index - ((page - 1) * @per_page)] || ids.first
      target_number = target_id ? Post.where(id: target_id).pick(:post_number) : nil

      total = total_pages(count)
      Result.new(
        page_links: count.zero? ? {} : page_links(self.class.linked_pages(page, total)),
        page:,
        per_page: @per_page,
        total_pages: total,
        visible_count: count,
        post_ids: page == 1 ? unpaged_post_ids + ids : ids,
        unpaged_post_ids: page == 1 ? unpaged_post_ids : [],
        target_post_id: target_id,
        target_post_number: target_number,
      )
    end

    # First visible post number of each requested page, in one pass.
    def page_links(pages)
      positions = pages.map { |p| ((p - 1) * @per_page) + 1 }
      numbered =
        paged_posts.select(
          "posts.post_number, ROW_NUMBER() OVER (ORDER BY posts.sort_order) AS position",
        )
      rows = DB.query(<<~SQL, positions:)
        SELECT position, post_number
          FROM (#{numbered.to_sql}) numbered
         WHERE position IN (:positions)
      SQL
      by_position = rows.to_h { |row| [row.position, row.post_number] }
      pages.each_with_object({}) do |p, links|
        number = by_position[((p - 1) * @per_page) + 1]
        links[p] = number if number
      end
    end

    # Mirrors TopicView#get_sort_order, which is private: the sort order of
    # the post with that number, else of the nearest-numbered post. It is used
    # only as a position boundary and never returned.
    def sort_order_for(post_number)
      DB.query_single(<<~SQL, topic_id: topic.id, post_number:).first
        SELECT sort_order
          FROM posts
         WHERE topic_id = :topic_id AND post_number >= 1
         ORDER BY (post_number <> :post_number), ABS(post_number - :post_number)
         LIMIT 1
      SQL
    end
  end
end
