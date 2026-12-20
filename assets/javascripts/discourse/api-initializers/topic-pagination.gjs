import { apiInitializer } from "discourse/lib/api";
import DiscourseURL from "discourse/lib/url";
import PostStream from "discourse/models/post-stream";
import { i18n } from "discourse-i18n";
import TopicPaginationNav from "../components/topic-pagination-nav.gjs";
import TopicPaginationPreferences from "../components/topic-pagination-preferences.gjs";
import TimelinePages from "../components/topic-pagination-timeline-pages.gjs";
import { pagerFor } from "../lib/topic-pager.js";
import { installPostStreamCompat } from "../lib/topic-pagination-compat.js";

const TopNav = <template>
  <TopicPaginationNav @outletArgs={{@outletArgs}} @position="top" />
</template>;

const BottomNav = <template>
  <TopicPaginationNav @outletArgs={{@outletArgs}} @position="bottom" />
</template>;

export default apiInitializer((api) => {
  const siteSettings = api.container.lookup("service:site-settings");
  if (!siteSettings.topic_pagination_enabled) {
    return;
  }

  const service = api.container.lookup("service:topic-pagination");
  service.compatible = installPostStreamCompat(api, PostStream, DiscourseURL);
  if (!service.compatible) {
    // Readers simply get the standard topic page. Admins are told, so the
    // plugin is never switched off without anyone knowing.
    if (api.getCurrentUser()?.admin) {
      api.addGlobalNotice(
        i18n("topic_pagination.incompatible_notice"),
        "topic-pagination-incompatible",
        { level: "warning", dismissable: true, persistentDismiss: false }
      );
    }
    return;
  }

  // The timeline's scrubber, dates and jump prompt already land on the right
  // page through core's jump path, so it stays and shows page boundaries.
  // Sites can hide it in paginated mode, leaving core's compact progress
  // control (which still offers the timeline when expanded).
  api.registerValueTransformer(
    "topic-navigation-render-timeline",
    ({ value, context }) => {
      if (siteSettings.topic_pagination_show_timeline) {
        return value;
      }
      const pager = pagerFor(context?.topic?.postStream, { create: false });
      return pager?.active ? false : value;
    }
  );
  api.renderInOutlet("timeline-footer-controls-after", TimelinePages);

  api.renderInOutlet("topic-above-posts", TopNav);
  api.renderInOutlet("topic-area-bottom", BottomNav);
  api.renderInOutlet("user-preferences-interface", TopicPaginationPreferences);
});
