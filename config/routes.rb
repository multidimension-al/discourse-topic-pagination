# frozen_string_literal: true

DiscourseTopicPagination::Engine.routes.draw do
  put "/preference" => "preferences#update", :defaults => { format: :json }
  get "/t/:topic_id/page" => "pages#show",
      :defaults => {
        format: :json,
      },
      :constraints => {
        topic_id: /\d+/,
      }
end

Discourse::Application.routes.draw do
  mount ::DiscourseTopicPagination::Engine, at: "topic-pagination"
end
