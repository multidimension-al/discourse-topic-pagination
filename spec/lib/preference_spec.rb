# frozen_string_literal: true

RSpec.describe DiscourseTopicPagination::Preference do
  fab!(:user)

  before { enable_current_plugin }

  def store(mode: nil, size: nil)
    user.custom_fields[described_class::MODE_FIELD] = mode if mode
    user.custom_fields[described_class::SIZE_FIELD] = size if size
    user.save_custom_fields
    user.reload
  end

  it "inherits both defaults for a member who never chose, and follows later default changes" do
    pref = described_class.new(user)
    expect(pref.stored).to eq(mode: "inherit", page_size: nil)
    expect(pref.resolved_mode).to eq("auto")
    expect(pref.resolved_page_size).to eq(20)

    SiteSetting.topic_pagination_default_mode = "paginated"
    SiteSetting.topic_pagination_default_page_size = 50
    expect(pref.resolved_mode).to eq("paginated")
    expect(pref.resolved_page_size).to eq(50)
    expect(UserCustomField.where(user_id: user.id)).to be_empty
  end

  it "keeps an explicit choice across a default change" do
    store(mode: "continuous", size: 10)
    SiteSetting.topic_pagination_default_mode = "paginated"
    pref = described_class.new(user)
    expect(pref.resolved_mode).to eq("continuous")
    expect(pref.resolved_page_size).to eq(10)
  end

  it "applies the site mode to everyone while locked, and restores the saved choice on unlock" do
    store(mode: "paginated")
    SiteSetting.topic_pagination_allow_member_choice = false
    expect(described_class.new(user).resolved_mode).to eq("auto")

    SiteSetting.topic_pagination_allow_member_choice = true
    expect(described_class.new(user).resolved_mode).to eq("paginated")
  end

  it "uses the site size when personal sizes are off, or the stored size was retired" do
    store(size: 50)
    SiteSetting.topic_pagination_allow_member_page_size = false
    expect(described_class.new(user).resolved_page_size).to eq(20)

    SiteSetting.topic_pagination_allow_member_page_size = true
    SiteSetting.topic_pagination_allowed_page_sizes = "10|20"
    expect(described_class.new(user).resolved_page_size).to eq(20)
  end

  it "treats a malformed stored mode as inherit" do
    store(mode: "sideways")
    expect(described_class.new(user).stored[:mode]).to eq("inherit")
  end

  it "resolves guests to the site defaults" do
    SiteSetting.topic_pagination_default_mode = "paginated"
    expect(described_class.new(nil).resolved_mode).to eq("paginated")
    expect(described_class.new(nil).resolved_page_size).to eq(20)
  end

  describe "setting validation" do
    it "rejects malformed or unbounded size lists" do
      [
        "",
        "0|20",
        "20|abc",
        "20|101",
        "20|20",
        "20|-5",
        "20|1.5",
        (1..21).to_a.join("|"),
      ].each do |value|
        expect { SiteSetting.topic_pagination_allowed_page_sizes = value }.to raise_error(
          Discourse::InvalidParameters,
        ),
        "expected #{value.inspect} to be rejected"
      end
    end

    it "keeps the default size within the allowed list in both directions" do
      expect { SiteSetting.topic_pagination_allowed_page_sizes = "10|50" }.to raise_error(
        Discourse::InvalidParameters,
      )
      expect { SiteSetting.topic_pagination_default_page_size = 30 }.to raise_error(
        Discourse::InvalidParameters,
      )

      SiteSetting.topic_pagination_allowed_page_sizes = "10|20|30"
      SiteSetting.topic_pagination_default_page_size = 30
      expect(described_class.site_page_size).to eq(30)
    end
  end
end

RSpec.describe DiscourseTopicPagination::PageLookup do
  it "links the same pages as the client's numbered navigation" do
    expect(described_class.linked_pages(1, 1)).to eq([1])
    expect(described_class.linked_pages(1, 10)).to eq([1, 2, 3, 10])
    expect(described_class.linked_pages(5, 10)).to eq([1, 2, 3, 4, 5, 6, 7, 10])
    expect(described_class.linked_pages(6, 65)).to eq([1, 4, 5, 6, 7, 8, 65])
    expect(described_class.linked_pages(65, 65)).to eq([1, 63, 64, 65])
  end
end
