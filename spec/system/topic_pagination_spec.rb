# frozen_string_literal: true

require_relative "page_objects/components/topic_pagination"

describe "Topic pagination" do
  fab!(:member) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:admin)
  fab!(:topic) { Fabricate(:topic, user: admin) }
  fab!(:posts) { 65.times.map { Fabricate(:post, topic: topic) } }

  let(:pager) { PageObjects::Components::TopicPagination.new }

  def paginate(user, mode: "paginated", size: nil)
    user.custom_fields[DiscourseTopicPagination::Preference::MODE_FIELD] = mode
    user.custom_fields[DiscourseTopicPagination::Preference::SIZE_FIELD] = size if size
    user.save_custom_fields(true)
  end

  def url_for(post_number)
    "/t/#{topic.slug}/#{topic.id}/#{post_number}"
  end

  before { SiteSetting.topic_pagination_enabled = true }

  context "with a member who chose pages" do
    before do
      paginate(member)
      sign_in(member)
    end

    it "opens post 43 on exactly posts 41–60 and moves between pages" do
      visit(url_for(43))
      expect(pager).to have_posts(41..60)
      expect(pager).to have_summary("65 posts • Page 3 of 4")
      expect(page).to have_no_css(".topic-pagination-continue")

      pager.click_previous
      expect(pager).to have_posts(21..40)
      expect(page).to have_current_path(url_for(21))

      pager.jump_to(3)
      expect(pager).to have_posts(41..60)
      pager.click_next
      expect(pager).to have_posts(61..65)
      expect(page).to have_no_css(
        "#{PageObjects::Components::TopicPagination::TOP} .topic-pagination__next",
      )
    end

    it "keeps the page at both scroll edges" do
      visit(url_for(43))
      expect(pager).to have_posts(41..60)

      page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
      expect(page).to have_no_css(".post-stream [data-post-number='61']", visible: :all)
      page.execute_script("window.scrollTo(0, 0)")
      expect(page).to have_no_css(".post-stream [data-post-number='40']", visible: :all)
      expect(pager).to have_posts(41..60)
    end

    it "keeps the timeline, shows the page and lets it change pages" do
      visit(url_for(43))
      expect(pager).to have_posts(41..60)
      expect(page).to have_css(
        ".timeline-container .topic-pagination-timeline",
        text: "Page 3 of 4",
      )

      find(".topic-pagination-timeline__next").click
      expect(pager).to have_posts(61..65)
      expect(page).to have_css(".topic-pagination-timeline", text: "Page 4 of 4")
      expect(page).to have_no_css("a.topic-pagination-timeline__next")

      find(".timeline-container .start-date").click
      expect(pager).to have_posts(1..20)
      expect(page).to have_css(".topic-pagination-timeline", text: "Page 1 of 4")
    end

    it "keeps the timeline's page controls when core docks it at the end" do
      paginate(member, size: 25)
      visit(url_for(51))
      expect(pager).to have_posts(51..65)

      # Core adds this class when the reader scrolls past the last post; set
      # it directly, since its scroll measurement depends on window size.
      page.execute_script(
        "document.querySelector('.timeline-container').classList.add('timeline-docked-bottom')",
      )
      expect(page).to have_css(".timeline-container.timeline-docked-bottom")

      footer_opacity =
        page.evaluate_script(
          "getComputedStyle(document.querySelector('.timeline-footer-controls')).opacity",
        )
      core_reply_opacity =
        page.evaluate_script(
          "getComputedStyle(document.querySelector('.timeline-footer-controls .reply-to-post')).opacity",
        )
      expect(footer_opacity).to eq("1")
      expect(core_reply_opacity).to eq("0")
      find(".topic-pagination-timeline__prev").click
      expect(pager).to have_posts(26..50)
    end

    it "can hide the timeline in paginated mode" do
      SiteSetting.topic_pagination_show_timeline = false
      visit(url_for(43))
      expect(pager).to have_posts(41..60)
      expect(page).to have_no_css(".timeline-container")
      expect(page).to have_css("#topic-progress-wrapper")
    end

    it "supports Back and Forward between pages" do
      visit(url_for(43))
      expect(pager).to have_posts(41..60)
      pager.click_next
      expect(pager).to have_posts(61..65)

      page.go_back
      expect(pager).to have_posts(41..60)
      page.go_forward
      expect(pager).to have_posts(61..65)
    end

    it "does not mark skipped pages as read" do
      visit(url_for(1))
      expect(pager).to have_posts(1..20)
      pager.jump_to(4)
      expect(pager).to have_posts(61..65)

      try_until_success do
        expect(
          PostTiming.where(topic_id: topic.id, user_id: member.id).pluck(:post_number),
        ).to include(61)
      end
      read = PostTiming.where(topic_id: topic.id, user_id: member.id).pluck(:post_number)
      expect(read & (21..60).to_a).to be_empty
    end

    it "shows whispers only to those who may see them" do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
      whisper = Fabricate(:post, topic: topic, post_type: Post.types[:whisper])
      Topic.reset_highest(topic.id)

      visit(url_for(61))
      expect(pager).to have_posts(61..65)
      expect(pager).to have_summary("65 posts")
      expect(page).to have_no_css("[data-post-number='#{whisper.post_number}']", visible: :all)
    end

    it "keeps the explicit choice through a lock and restores it afterwards" do
      SiteSetting.topic_pagination_allow_member_choice = false
      visit(url_for(43))
      expect(pager).to have_no_nav
      expect(pager).to have_no_switch

      SiteSetting.topic_pagination_allow_member_choice = true
      visit(url_for(43))
      expect(pager).to have_posts(41..60)
    end
  end

  context "with a member who has not chosen" do
    before { sign_in(member) }

    it "switches mode in the topic, applying the preference account-wide" do
      visit(url_for(43))
      expect(pager).to have_no_nav
      expect(pager).to have_switch

      pager.choose_mode("paginated")
      expect(pager).to have_nav
      try_until_success do
        expect(member.reload.custom_fields[DiscourseTopicPagination::Preference::MODE_FIELD]).to eq(
          "paginated",
        )
      end

      # a fresh session sees the stored choice
      using_session(:another) do
        sign_in(member)
        visit(url_for(43))
        expect(pager).to have_posts(41..60)
      end
    end
  end

  context "as a guest when the site defaults to pages" do
    before { SiteSetting.topic_pagination_default_mode = "paginated" }

    it "uses the site default without a switch" do
      visit(url_for(43))
      expect(pager).to have_posts(41..60)
      expect(pager).to have_no_switch
    end

    it "leaves topics native when the plugin is disabled" do
      SiteSetting.topic_pagination_enabled = false
      visit(url_for(43))
      expect(pager).to have_no_nav
    end
  end

  context "with a 100-post page" do
    fab!(:more) { 60.times.map { Fabricate(:post, topic: topic) } }

    before do
      paginate(member, size: 100)
      sign_in(member)
    end

    it "renders a full page and the remainder" do
      visit(url_for(1))
      expect(pager).to have_posts(1..100)
      pager.click_next
      expect(pager).to have_posts(101..125)
    end
  end

  context "with a member who chose pages, on a phone", mobile: true do
    before do
      paginate(member)
      sign_in(member)
    end

    it "offers the next page under the last post, except on the last page" do
      visit(url_for(43))
      expect(pager).to have_posts(41..60)

      find(".topic-pagination-continue", text: "Continue to page 4 of 4").click
      expect(pager).to have_posts(61..65)
      expect(page).to have_current_path(url_for(61))
      expect(page).to have_no_css(".topic-pagination-continue")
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

    before do
      paginate(member)
      sign_in(member)
    end

    it "shows it above page 1 without taking a page slot" do
      visit(url_for(1))
      expect(pager).to have_posts(0..20)
      expect(pager).to have_summary("65 posts • Page 1 of 4")

      pager.click_next
      expect(pager).to have_posts(21..40)
      expect(pager).to have_summary("65 posts • Page 2 of 4")

      pager.click_previous
      expect(pager).to have_posts(0..20)
    end

    it "shows a live reply in the last free slot of the page" do
      34.times { Fabricate(:post, topic:) }
      paginate(member, size: 100)
      visit(url_for(1))
      expect(pager).to have_posts(0..99)

      PostCreator.create!(admin, topic_id: topic.id, raw: "The hundredth numbered post")
      expect(pager).to have_posts(0..100)
    end

    it "opens the last page on the same posts as without it" do
      visit(url_for(65))
      expect(pager).to have_posts(61..65)
      expect(pager).to have_summary("65 posts • Page 4 of 4")
    end
  end
end
