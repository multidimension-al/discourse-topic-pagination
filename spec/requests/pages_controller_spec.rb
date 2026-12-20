# frozen_string_literal: true

RSpec.describe DiscourseTopicPagination::PagesController do
  fab!(:user)
  fab!(:admin)
  fab!(:topic)
  fab!(:posts) do
    (1..65).map { |n| Fabricate(:post, topic:, post_number: n, raw: "Synthetic post number #{n}") }
  end

  before do
    enable_current_plugin
    topic.update_columns(posts_count: 65, highest_post_number: 65)
  end

  def lookup(params)
    get "/topic-pagination/t/#{topic.id}/page.json", params: { per_page: 20 }.merge(params)
    response.parsed_body
  end

  def ids_for(numbers)
    numbers.map { |n| posts[n - 1].id }
  end

  it "returns the containing page for a post, as the half-open slice of visible positions" do
    body = lookup(post_number: 43)

    expect(response.status).to eq(200)
    expect(body["page"]).to eq(3)
    expect(body["total_pages"]).to eq(4)
    expect(body["visible_count"]).to eq(65)
    expect(body["post_ids"]).to eq(ids_for(41..60))
    expect(body["target_post_id"]).to eq(posts[42].id)
    expect(body["target_post_number"]).to eq(43)
    expect(body["page_links"]).to eq("1" => 1, "2" => 21, "3" => 41, "4" => 61)
  end

  it "links pages by the first visible post number, which differs from the position after deletions" do
    posts[1..5].each { |p| p.trash! }
    body = lookup(page: 2)
    expect(body["page_links"]).to eq("1" => 1, "2" => 26, "3" => 46)
  end

  it "returns a final short page and clamps an out-of-range page" do
    expect(lookup(page: 4)["post_ids"]).to eq(ids_for(61..65))
    body = lookup(page: 99)
    expect(body["page"]).to eq(4)
    expect(body["post_ids"]).to eq(ids_for(61..65))
  end

  it "resolves a post number past the end to the last visible post" do
    body = lookup(post_number: 999_999_999)
    expect(body["page"]).to eq(4)
    expect(body["target_post_id"]).to eq(posts.last.id)
  end

  it "counts positions, not post numbers, across deleted posts" do
    # Removing posts 2..6 shifts post 43 from position 42 to position 37,
    # which is still page 2 at size 20 — not page 3.
    posts[1..5].each { |p| p.trash! }

    body = lookup(post_number: 43)
    expect(body["page"]).to eq(2)
    expect(body["visible_count"]).to eq(60)
    expect(body["post_ids"]).not_to include(*ids_for(2..6))
    expect(body["total_pages"]).to eq(3)
  end

  it "resolves a deleted post number to the next visible post, like core's near-post rule" do
    posts[40].trash!
    body = lookup(post_number: 41)
    expect(body["target_post_number"]).to eq(42)
  end

  it "agrees with core's own stream for each viewer when posts are deleted" do
    posts[1..5].each { |p| p.trash!(admin) }

    [admin, user, nil].each do |viewer|
      viewer ? sign_in(viewer) : delete("/session/#{user.username}")
      get "/t/#{topic.id}.json"
      native_stream = response.parsed_body["post_stream"]["stream"]

      body = lookup(page: 1)
      expect(body["visible_count"]).to eq(native_stream.length), "viewer #{viewer&.username}"
      expect(body["post_ids"]).to eq(native_stream.first(20))
    end

    sign_in(user)
    expect(lookup(page: 1)["post_ids"]).to eq(ids_for([1] + (7..25).to_a))
  end

  it "never leaks whispers to members, by id or by count" do
    SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
    whisper = Fabricate(:post, topic:, post_number: 66, post_type: Post.types[:whisper])

    sign_in(user)
    body = lookup(page: 4)
    expect(body["visible_count"]).to eq(65)
    expect(body["post_ids"]).not_to include(whisper.id)
    expect(lookup(post_number: 66)["target_post_id"]).not_to eq(whisper.id)

    sign_in(admin)
    expect(lookup(page: 4)["post_ids"]).to include(whisper.id)
  end

  it "excludes ignored users' posts from the member's stream, as core does" do
    ignored = posts[9].user
    Fabricate(:ignored_user, user:, ignored_user: ignored)
    sign_in(user)

    body = lookup(page: 1)
    expect(body["post_ids"]).not_to include(posts[9].id)
  end

  it "refuses topics the viewer cannot see, without disclosing anything" do
    category = Fabricate(:private_category, group: Fabricate(:group))
    topic.update!(category:)

    sign_in(user)
    body = lookup(page: 1)
    expect(response.status).to eq(403)
    expect(body.keys).not_to include("post_ids", "visible_count")

    get "/topic-pagination/t/#{topic.id}/page.json", params: { per_page: 20, page: 1 }
    expect(response.status).to eq(403)
  end

  it "answers guests on public topics" do
    body = lookup(page: 2)
    expect(response.status).to eq(200)
    expect(body["post_ids"]).to eq(ids_for(21..40))
  end

  it "does not serve private messages" do
    pm = Fabricate(:private_message_topic, user:, recipient: admin)
    Fabricate(:post, topic: pm)
    sign_in(user)
    get "/topic-pagination/t/#{pm.id}/page.json", params: { per_page: 20, page: 1 }
    expect(response.status).to eq(404)
  end

  it "validates parameters" do
    [
      { per_page: 30, page: 1 },
      { per_page: 0, page: 1 },
      { per_page: 1000, page: 1 },
      { per_page: 20 },
      { per_page: 20, page: 0 },
      { per_page: 20, post_number: -1 },
    ].each do |params|
      get "/topic-pagination/t/#{topic.id}/page.json", params: params
      expect(response.status).to eq(400), "expected 400 for #{params.inspect}"
    end
  end

  it "does not record a visit or any read state" do
    sign_in(user)
    expect { lookup(post_number: 43) }.not_to change {
      TopicUser.count + PostTiming.count + TopicViewItem.count
    }
  end

  it "is unavailable when the plugin is disabled" do
    SiteSetting.topic_pagination_enabled = false
    lookup(page: 1)
    expect(response.status).to eq(404)
  end

  describe "page boundaries" do
    fab!(:big_topic, :topic)

    it "computes boundaries for edge counts via the model directly" do
      [0, 1, 19, 20, 21, 40, 41].each do |count|
        Post.where(topic: big_topic).delete_all
        count.times { |i| Fabricate(:post, topic: big_topic, post_number: i + 1) }
        lookup =
          DiscourseTopicPagination::PageLookup.new(topic_id: big_topic.id, user: nil, per_page: 20)
        last = lookup.for_page(999)

        expected_pages = count.zero? ? 1 : (count / 20.0).ceil
        expect(last.total_pages).to eq(expected_pages), "count #{count}"
        expect(last.visible_count).to eq(count)
        expected_last = count.zero? ? 0 : count - ((expected_pages - 1) * 20)
        expect(last.post_ids.length).to eq(expected_last), "count #{count}"
      end
    end

    it "puts four posts on the last page of a 1,284-post topic" do
      Post.where(topic: big_topic).delete_all
      now = Time.zone.now
      first = Fabricate(:post, topic: big_topic, post_number: 1)
      rows =
        (2..1284).map do |n|
          {
            topic_id: big_topic.id,
            user_id: first.user_id,
            post_number: n,
            sort_order: n,
            raw: "Synthetic #{n}",
            cooked: "<p>Synthetic #{n}</p>",
            post_type: Post.types[:regular],
            created_at: now,
            updated_at: now,
            baked_at: now,
            last_version_at: now,
          }
        end
      Post.insert_all(rows)
      big_topic.update_columns(posts_count: 1284, highest_post_number: 1284)

      lookup =
        DiscourseTopicPagination::PageLookup.new(topic_id: big_topic.id, user: nil, per_page: 20)
      last = lookup.for_page(65)
      expect(last.total_pages).to eq(65)
      expect(last.post_ids.length).to eq(4)
      expect(Post.where(id: last.post_ids).order(:post_number).pluck(:post_number)).to eq(
        [1281, 1282, 1283, 1284],
      )
      expect(lookup.for_post_number(1281).page).to eq(65)
      expect(lookup.for_post_number(1280).page).to eq(64)
    end

    it "uses the same lookup for mega topics, where core omits the stream" do
      stub_const(TopicView, :MEGA_TOPIC_POSTS_COUNT, 10) do
        get "/topic-pagination/t/#{topic.id}/page.json", params: { per_page: 20, post_number: 43 }
        expect(response.parsed_body["post_ids"]).to eq(ids_for(41..60))

        get "/t/#{topic.id}.json"
        expect(response.parsed_body["post_stream"]).not_to have_key("stream")
      end
    end
  end

  context "with a post numbered below 1" do
    fab!(:unnumbered) do
      Fabricate(
        :post,
        topic:,
        post_number: 0,
        sort_order: 0,
        post_type: Post.types[:small_action],
        action_code: "pinned_summary",
        user: Discourse.system_user,
        raw: "Placed before the opening post",
      )
    end

    it "shows it ahead of page 1 without taking a page slot" do
      body = lookup(page: 1)
      expect(body["post_ids"]).to eq([unnumbered.id] + ids_for(1..20))
      expect(body["unpaged_post_ids"]).to eq([unnumbered.id])
      expect(body["visible_count"]).to eq(65)
      expect(body["total_pages"]).to eq(4)
      expect(body["page_links"]["1"]).to eq(1)
    end

    it "leaves later pages and post lookups unchanged" do
      expect(lookup(page: 2)["post_ids"]).to eq(ids_for(21..40))
      expect(lookup(page: 2)["unpaged_post_ids"]).to eq([])
      body = lookup(post_number: 21)
      expect(body["page"]).to eq(2)
      expect(body["target_post_number"]).to eq(21)
    end

    it "resolves its own number to page 1" do
      body = lookup(post_number: 0)
      expect(body["page"]).to eq(1)
      expect(body["post_ids"].first).to eq(unnumbered.id)
      expect(body["target_post_number"]).to eq(1)
    end

    it "omits it when the viewer cannot see it" do
      unnumbered.trash!
      body = lookup(page: 1)
      expect(body["post_ids"]).to eq(ids_for(1..20))
      expect(body["unpaged_post_ids"]).to eq([])
    end

    it "lists it in the topic view for the client" do
      SiteSetting.topic_pagination_enabled = true
      get "/t/#{topic.id}.json"
      expect(response.parsed_body["topic_pagination_unpaged_post_ids"]).to eq([unnumbered.id])
    end
  end
end
