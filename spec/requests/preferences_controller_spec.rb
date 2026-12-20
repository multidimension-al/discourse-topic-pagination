# frozen_string_literal: true

RSpec.describe DiscourseTopicPagination::PreferencesController do
  fab!(:user)
  fab!(:other_user, :user)

  let(:mode_field) { DiscourseTopicPagination::Preference::MODE_FIELD }
  let(:size_field) { DiscourseTopicPagination::Preference::SIZE_FIELD }

  before { enable_current_plugin }

  def put_preference(params)
    put "/topic-pagination/preference.json", params:
  end

  it "requires a signed-in member" do
    put_preference(mode: "paginated")
    expect(response.status).to eq(403)
  end

  context "when signed in" do
    before { sign_in(user) }

    it "stores an explicit mode on the member's own account only" do
      put_preference(mode: "paginated")

      expect(response.status).to eq(200)
      expect(response.parsed_body["preference"]).to eq("mode" => "paginated", "page_size" => nil)
      expect(response.parsed_body["resolved"]).to eq("mode" => "paginated", "page_size" => 20)
      expect(user.reload.custom_fields[mode_field]).to eq("paginated")
      expect(other_user.reload.custom_fields[mode_field]).to be_nil
    end

    it "tells only the member's own other tabs about the change" do
      messages =
        MessageBus.track_publish(DiscourseTopicPagination::PreferencesController::CHANNEL) do
          put_preference(mode: "paginated")
        end

      expect(response.status).to eq(200)
      expect(messages.size).to eq(1)
      expect(messages.first.user_ids).to eq([user.id])
      expect(messages.first.data[:preference]).to eq(mode: "paginated", page_size: nil)
    end

    it "publishes nothing when the change is refused" do
      messages =
        MessageBus.track_publish(DiscourseTopicPagination::PreferencesController::CHANNEL) do
          put_preference(mode: "sideways")
        end

      expect(response.status).to eq(400)
      expect(messages).to be_empty
    end

    it "ignores any attempt to name another account" do
      put "/topic-pagination/preference.json",
          params: {
            mode: "paginated",
            user_id: other_user.id,
            username: other_user.username,
          }

      expect(response.status).to eq(200)
      expect(other_user.reload.custom_fields[mode_field]).to be_nil
      expect(user.reload.custom_fields[mode_field]).to eq("paginated")
    end

    it "stores auto as an explicit choice" do
      put_preference(mode: "auto")
      expect(response.status).to eq(200)
      expect(user.reload.custom_fields[mode_field]).to eq("auto")
    end

    it "deletes the stored value on inherit instead of copying the default" do
      user.custom_fields[mode_field] = "continuous"
      user.custom_fields[size_field] = 50
      user.save_custom_fields

      put_preference(mode: "inherit", page_size: "inherit")

      expect(response.status).to eq(200)
      expect(UserCustomField.where(user_id: user.id, name: [mode_field, size_field])).to be_empty
      expect(response.parsed_body["preference"]).to eq("mode" => "inherit", "page_size" => nil)
    end

    it "stores an allowed page size" do
      put_preference(page_size: "50")
      expect(response.status).to eq(200)
      expect(user.reload.custom_fields[size_field]).to eq(50)
    end

    it "rejects values outside the allowed set without changing anything" do
      user.custom_fields[mode_field] = "continuous"
      user.save_custom_fields

      [
        { mode: "infinite" },
        { mode: "" },
        { page_size: "30" },
        { page_size: "0" },
        { page_size: "-20" },
        { page_size: "20.5" },
        { page_size: "1e2" },
        { page_size: "1000" },
        { mode: "paginated", page_size: "7" },
        {},
      ].each do |params|
        put_preference(params)
        expect(response.status).to eq(400), "expected 400 for #{params.inspect}"
        expect(response.parsed_body["error_type"]).to eq("invalid")
      end

      expect(user.reload.custom_fields[mode_field]).to eq("continuous")
      expect(user.custom_fields[size_field]).to be_nil
    end

    it "refuses a mode change when member choice is locked, keeping the saved choice" do
      user.custom_fields[mode_field] = "paginated"
      user.save_custom_fields
      SiteSetting.topic_pagination_allow_member_choice = false

      put_preference(mode: "continuous")

      expect(response.status).to eq(403)
      expect(response.parsed_body["error_type"]).to eq("locked")
      expect(user.reload.custom_fields[mode_field]).to eq("paginated")
    end

    it "refuses a size change when personal sizes are off" do
      SiteSetting.topic_pagination_allow_member_page_size = false
      put_preference(page_size: "50")
      expect(response.status).to eq(403)
      expect(user.reload.custom_fields[size_field]).to be_nil
    end

    it "cannot be bypassed through the core user update endpoint" do
      put "/u/#{user.username}.json", params: { custom_fields: { mode_field => "paginated" } }
      expect(user.reload.custom_fields[mode_field]).to be_nil
    end

    it "is unavailable when the plugin is disabled" do
      SiteSetting.topic_pagination_enabled = false
      put_preference(mode: "paginated")
      expect(response.status).to eq(404)
      expect(user.reload.custom_fields[mode_field]).to be_nil
    end
  end

  describe "current user serialization" do
    it "exposes only the member's own stored values, and nothing to guests" do
      user.custom_fields[mode_field] = "paginated"
      user.save_custom_fields
      sign_in(user)

      get "/session/current.json"
      expect(response.parsed_body["current_user"]["topic_pagination"]).to eq(
        "mode" => "paginated",
        "page_size" => nil,
      )

      get "/u/#{user.username}.json"
      expect(response.parsed_body["user"].to_s).not_to include("topic_pagination")
    end

    it "reports inherit for a member who never chose" do
      sign_in(user)
      get "/session/current.json"
      expect(response.parsed_body["current_user"]["topic_pagination"]).to eq(
        "mode" => "inherit",
        "page_size" => nil,
      )
    end

    it "is omitted when the plugin is disabled" do
      SiteSetting.topic_pagination_enabled = false
      sign_in(user)
      get "/session/current.json"
      expect(response.parsed_body["current_user"]).not_to have_key("topic_pagination")
    end
  end
end
