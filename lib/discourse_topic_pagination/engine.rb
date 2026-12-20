# frozen_string_literal: true

module ::DiscourseTopicPagination
  class Engine < ::Rails::Engine
    engine_name PLUGIN_NAME
    isolate_namespace DiscourseTopicPagination
  end
end
