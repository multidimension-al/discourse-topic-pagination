# Compatibility and design notes

How the plugin fits into Discourse's topic reader, which parts of core it
depends on, and what happens when core changes.

## Supported versions

The plugin requires Discourse 2026.8.0 or later (`required_version` in
`plugin.rb`). Earlier releases lack the `topic-navigation-render-timeline`
value transformer.

Builds from Discourse's `latest` branch carry a prerelease version string
such as `2026.8.0-latest.1`, which RubyGems sorts _below_ `2026.8.0`. The
earliest core the plugin activates on is therefore the 2026.8.0 release
itself.

| Discourse          | Plugin version | How it was tested                                                                                            |
| ------------------ | -------------- | ------------------------------------------------------------------------------------------------------------ |
| `latest` (2026.12) | `main`         | Request, model and system specs, QUnit unit and acceptance tests, and linting. CI repeats all of them daily. |
| 2026.11            | `main`         | Request and model specs and the QUnit suite, run on 2026.11.0. System specs run in CI.                       |
| 2026.10            | `main`         | Request and model specs and the QUnit suite, run on 2026.10.3. System specs run in CI.                       |
| 2026.9             | `main`         | Request and model specs and the QUnit suite, run on 2026.9.4. System specs run in CI.                        |
| 2026.8             | `main`         | Request and model specs and the QUnit suite, run by hand on 2026.8.2. Not in CI.                             |
| 2026.7 and earlier | not supported  |                                                                                                              |

The QUnit acceptance tests drive the real topic reader of each release, so
they exercise every core internal listed below.

## How versions are kept working

Discourse offers no supported way to limit the posts a topic shows, so the
plugin overrides post-stream internals that core is free to change. Four
things keep that manageable.

### 1. Each Discourse release gets its own branch of the plugin

A daily workflow (`.github/workflows/d-compat-branch.yml`) watches for new
Discourse releases. When one is cut, it creates a branch here named
`d-compat/<release>`, for example `d-compat/2026.12`, from the last commit
of `main` that predates the release.

Discourse checks for that branch whenever it installs or updates the plugin.
A site running 2026.12.x gets `d-compat/2026.12` automatically, and a site
following `latest` gets `main`. Nobody has to choose a version by hand.

`main` is therefore free to follow the newest Discourse. A fix that an older
release also needs is cherry-picked onto its `d-compat` branch. A pull
request against a `d-compat` branch is tested against that release.

### 2. Older releases are pinned in `.discourse-compatibility`

Releases that predate the plugin have no `d-compat` branch, so they use
`main`. When a change to `main` would stop one of them working, the same
change adds a line to `.discourse-compatibility`, pinning those releases to
the last commit that supports them:

```yaml
< 2026.12.0: 0123abc
```

Discourse reads that file the same way it looks for a `d-compat` branch.
The table above records each pin.

### 3. CI runs against every supported release, every day

`.github/workflows/discourse-plugin.yml` runs the full suite against
Discourse `latest` and against each supported release without a `d-compat`
branch. It runs on every change and once a day, so a core change that breaks
the plugin shows up as a failed run within a day, whether or not anything
changed here.

When that happens:

1. Find what changed in core. The failing test names the behaviour, and the
   tables below name the source files.
2. Fix `main` for the new core.
3. If the fix cannot also work on an older release, pin that release as
   described above and update the table.

### 4. The plugin checks core before it touches anything

At startup the plugin confirms that every post-stream member and navigation
function it overrides or calls exists with the expected shape. If one is
missing it installs nothing. Readers get the standard topic page, the
browser console names what is missing, and admins see a notice explaining
that pagination is switched off. A site is never left with a half-working
topic page between a Discourse upgrade and a plugin fix.

This catches removed or renamed members. It cannot catch a member that keeps
its name but changes its behaviour, which is what the daily CI run is for.

## How often core changes underneath the plugin

Traced through Discourse's git history on 2026-12-19 (core commit
`caa0adc8`). For each internal the plugin depends on, the table gives the
Discourse release that first shipped the most recent change to its code, and
the most recent change to its behaviour where that is older.

| Member                                                           | Last changed in    | What changed                                                                                                              |
| ---------------------------------------------------------------- | ------------------ | ------------------------------------------------------------------------------------------------------------------------- |
| `refresh`                                                        | 2026.12            | Returns early for nested-topic responses. Before that, 2026.11 (TypeScript conversion).                                   |
| `stagePost`                                                      | 2026.11            | Optimistic updates keep server shapes; TypeScript conversion.                                                             |
| `triggerNewPostsInStream`                                        | 2026.11            | TypeScript conversion.                                                                                                    |
| `triggerRecoveredPost`                                           | 2026.11            | TypeScript conversion. Behaviour last changed in 2026.10 (conflict-safe updates).                                         |
| `appendMore`, `prependMore`                                      | 2026.11            | TypeScript conversion. `prependMore` behaviour last changed in 2026.3 (scroll stability).                                 |
| `commitPost`, `appendPost`, `closestPostNumberFor`               | 2026.11            | TypeScript conversion. Behaviour last changed in 3.6 (October 2025).                                                      |
| `removePosts`, `fillGapBefore`, `fillGapAfter`, `findPostsByIds` | 2026.11            | TypeScript conversion. Behaviour last changed in 2025.12.                                                                 |
| `stream`, `posts`                                                | 2026.11            | TypeScript conversion. Array type last changed in 2026.3.                                                                 |
| `_identityMap`, `isMegaTopic`                                    | 2026.11            | TypeScript conversion. Before that, 3.6.                                                                                  |
| `canAppendMore`, `canPrependMore`                                | 2025.12            | Computed macros replaced with getters.                                                                                    |
| `loadedAllPosts`, `loadingLastPost`, filter fields               | 3.6 (October 2025) | Post-stream modernisation.                                                                                                |
| `DiscourseURL.routeTo`                                           | 2026.12            | Full page load for theme-preview and safe-mode links. Changes in most releases; its signature has not changed since 2015. |
| `DiscourseURL.jumpToPost`                                        | 2026.8             | jQuery removed.                                                                                                           |
| `DiscourseURL.pushState`                                         | 3.3 (March 2024)   |                                                                                                                           |
| `headerOffset`                                                   | 2.8 (January 2022) |                                                                                                                           |

The releases that changed these members, and how much:

| Release                        | Members changed | Cause                                                 |
| ------------------------------ | --------------- | ----------------------------------------------------- |
| 3.6 (October 2025)             | 21              | Post-stream modernisation (Ember array deprecations). |
| 2025.12                        | 12              | Model cleanup, a loading race fix, getters.           |
| 2026.3                         | 5               | Scroll stability, tracked array type, `routeTo`.      |
| 2026.5                         | 1               | `routeTo` (nested replies).                           |
| 2026.8                         | 2               | `routeTo`, `jumpToPost`.                              |
| 2026.4, 2026.6, 2026.7, 2026.9 | 0               |                                                       |
| 2026.10                        | 2               | `triggerRecoveredPost`, `routeTo`.                    |
| 2026.11                        | 18              | Conversion of the post-stream model to TypeScript.    |
| 2026.12                        | 2               | `refresh` (nested topics), `routeTo`.                 |

The file as a whole is quiet: the post-stream model had 5 commits in 2023,
5 in 2024, 21 in 2025 and 20 in 2026. Changes arrive as occasional large
refactors rather than a steady trickle, and none since 2026.8 removed or
renamed a member the plugin depends on. The plugin's code is the same for
2026.8 through 2026.12. Two differences needed handling at the edges:

- The ui-kit select component is `ui-kit/d-select` in 2026.8 and
  `ui-kit/d-native-select` in 2026.12, so the preferences page uses a native
  `<select>` carrying both class names.
- `isNestedTopicResponse` is exported from `discourse/models/topic` only in
  2026.12, so the compatibility module carries its own copy of that check.

To repeat the trace for one member, run this in a Discourse checkout:

```bash
git log -L :refresh:frontend/discourse/app/models/post-stream.ts
```

### When a release does break the plugin

1. The daily CI run fails, and the startup check switches the plugin off on
   affected sites.
2. The fix goes on `main`, written for the new core.
3. If the fixed code no longer works on an older release that has no
   `d-compat` branch yet, a line is added to `.discourse-compatibility`
   pinning that release to the last commit that worked on it.
4. The version table at the top of this document is updated.

## Design

Core loads a window of posts around the post in the URL and extends it as
the reader scrolls. The plugin keeps core's loading, navigation and rendering,
and changes two things while a topic is being read in pages:

1. The rendered posts are replaced with exactly the members of one page.
2. Core is told there is nothing more to load at either edge.

Page membership comes from a small server lookup
(`GET /topic-pagination/t/:topic_id/page.json`) that answers "which page
holds post N?" or "what is on page P?" from the reader's own authorized
stream. Opening a paginated topic costs core's usual topic request, one
lookup, and one batch request for any posts on the page that core's window
did not include. Changing page costs one lookup and one batch. Returning to
a page that is still cached costs the lookup only. Scrolling never causes a
request, and continuous mode makes no plugin requests at all.

## How core loads a topic

Paths are relative to the Discourse root, as of 2026.12.

| Step             | Source                                                                                                                                     | What happens                                                                                                                                                                                                                                                                                              |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Initial load     | `frontend/discourse/app/routes/topic/from-params.js` (`model`)                                                                             | Calls `postStream.refresh({ nearPost, forceLoad: true })`, mapping `last` to `999999999`.                                                                                                                                                                                                                 |
| Load window      | `frontend/discourse/app/models/post-stream.ts` `refresh`                                                                                   | `GET /t/:id/:near.json` returns the full ordered `stream` of ids (omitted for mega topics, `TopicView::MEGA_TOPIC_POSTS_COUNT = 10_000`, `lib/topic_view.rb`) and a window of posts around the target.                                                                                                    |
| Same-topic jumps | `frontend/discourse/app/lib/url.js` `routeTo` → `navigatedToPost`                                                                          | Calls `replaceState` and `refresh({ nearPost })`, then `jumpToPost`. Unread, last read, notification, bookmark, search, quote and timeline links all take this path.                                                                                                                                      |
| Auto-loading     | `frontend/discourse/app/components/post-stream.gjs` load-more sentinels; `controllers/topic.js` `topVisibleChanged`/`bottomVisibleChanged` | Gated by `canAppendMore`/`canPrependMore` in `post-stream.ts`, which call `appendMore`/`prependMore`.                                                                                                                                                                                                     |
| Trimming         | `frontend/discourse/app/modifiers/post-stream-viewport-tracker.js`                                                                         | Current core doesn't remove offscreen posts; it _cloaks_ them (keeps the wrapper, drops the article). Nothing to suppress.                                                                                                                                                                                |
| Batch fetch      | `post-stream.ts` `findPostsByIds`                                                                                                          | Fetches only ids missing from `_identityMap`, in one `GET /t/:id/posts.json?post_ids[]=…`.                                                                                                                                                                                                                |
| Live updates     | `controllers/topic.js` `onMessage`                                                                                                         | `created` → `triggerNewPostsInStream`; `deleted`/`destroyed`/`recovered` → `triggerDeletedPost`/`triggerDestroyedPost`/`triggerRecoveredPost` (which call `removePosts` and so on); `revised`/`rebaked` → `triggerChangedPost`. `reload_topic`/`refresh_stream` comes only from `lib/topic_publisher.rb`. |
| Own replies      | `frontend/discourse/app/services/composer.js` and `post-stream.ts` `stagePost`/`commitPost`                                                | Staged inline only if `loadedAllPosts`; otherwise `routeTo(post.url, { skipIfOnScreen: true })`.                                                                                                                                                                                                          |
| Read tracking    | `frontend/discourse/app/services/screen-track.js`, `app/models/post_timing.rb`                                                             | Times on-screen posts only. `PostTiming.process_timings` moves `topic_users.last_read_post_number` to the highest timed post.                                                                                                                                                                             |
| Visibility       | `lib/topic_view.rb` `setup_filtered_posts`, `filter_post_types`, `filter_posts_near`, `get_sort_order` (private)                           | Ignored users, filters, whispers (`Topic.visible_post_types`), deleted posts for staff, and registered default scopes.                                                                                                                                                                                    |

## Extension points used

Supported:

- Plugin outlets `topic-above-posts`, `topic-area-bottom`,
  `user-preferences-interface` and `timeline-footer-controls-after`.
- The value transformer `topic-navigation-render-timeline`, used only when
  `topic_pagination_show_timeline` is off.
- `api.addModelMethod` / `api.addModelGetter` on `post-stream`. These prepend
  to the class, can be rolled back and are reset between tests.
  (`api.modifyClass("model:…")` is deprecated since 2026.8.)
- `register_user_custom_field_type`, `add_to_serializer(:current_user, …)` and
  a Rails engine for two endpoints.

### Private dependencies, all in one place

Every override of a core post-stream member lives in
`assets/javascripts/discourse/lib/topic-pagination-compat.js`. At boot,
`missingPostStreamMembers()` and `missingUrlMembers()` check that each member
below exists with the expected shape. If any is missing, the plugin logs a
warning, sets `service.compatible = false`, leaves every topic native and
shows admins a notice. Nothing is half-installed. The check is covered by
`test/javascripts/unit/lib/topic-pagination-compat-test.js`.

| Member                                                                                                  | Kind                      | Why                                                                                                                                                                                                                                                                |
| ------------------------------------------------------------------------------------------------------- | ------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `refresh`                                                                                               | override                  | Starts the page lookup in parallel with core's load, then shows the page. Same-topic jumps on an active page go to the pager.                                                                                                                                      |
| `canAppendMore`, `canPrependMore`                                                                       | getter override           | `false` while a page is active, so core never loads past either edge.                                                                                                                                                                                              |
| `appendMore`, `prependMore`                                                                             | override                  | No-ops while a page is active, in case anything calls them directly.                                                                                                                                                                                               |
| `loadedAllPosts`                                                                                        | getter override           | Reports "not loaded" when the reader isn't on a last page with room, so a new reply is never staged onto a full page.                                                                                                                                              |
| `stagePost`, `commitPost`                                                                               | override                  | Same reason as `loadedAllPosts`.                                                                                                                                                                                                                                   |
| `triggerNewPostsInStream`                                                                               | override                  | Applies the last-page capacity rule and shows the new-page link.                                                                                                                                                                                                   |
| `triggerRecoveredPost`, `removePosts`, `fillGapBefore`, `fillGapAfter`                                  | override (calls original) | Re-reconciles page membership around the reader's position.                                                                                                                                                                                                        |
| `stream`, `posts`                                                                                       | read and mutate           | `posts.splice(0, n, …page)` renders the page; ids are spliced into `stream` so totals agree after live changes.                                                                                                                                                    |
| `_identityMap`                                                                                          | read and delete           | Prunes the post cache to the current page, the previous page and post 1.                                                                                                                                                                                           |
| `findPostsByIds`, `appendPost`, `closestPostNumberFor`, `isMegaTopic`, `loadingLastPost`, filter fields | read and call             | Batch fetching, appending into room, mapping a jump to a post, and the eligibility check.                                                                                                                                                                          |
| `DiscourseURL.pushState`, `replaceState`, `routeTo`, `jumpToPost`                                       | call                      | Page changes add one history entry, then go through core's own same-topic navigation, so highlighting, focus and scrolling stay core's.                                                                                                                            |
| `scheduledReplace` on `route:topic`                                                                     | read and cancel, optional | Core updates the address a moment after the reader stops scrolling. A pending update is cancelled before a page change, so it cannot overwrite the history entry of the new page. Not part of the startup check: if the field is absent the pager skips this step. |
| `headerOffset` (`lib/offset-calculator`)                                                                | call                      | Finds the post actually on screen when switching mode.                                                                                                                                                                                                             |

The service also listens to `popstate`. Page changes push history without a
router transition, which core's same-topic jumps never need, so Back between
two pages of one topic can land on a URL the router already considers current.
When the router doesn't start a transition, the popped URL is replayed through
`DiscourseURL.routeTo`. The listener is removed when the service is destroyed.

Server side, `lib/discourse_topic_pagination/page_lookup.rb` builds a
`TopicView` with `post_ids: [0]` so that no chunk of posts is loaded or
serialized, and reads only the public `filtered_posts` relation.
`sort_order_for` mirrors the private `TopicView#get_sort_order` with a
parameterized query. `spec/requests/pages_controller_spec.rb` compares the
lookup with core's own `/t/:id.json` stream for an admin, a member and a guest,
so a change in core's visibility rules makes that spec fail.

Not used: no core fork, no copied core templates, no global fetch, XHR,
scroll or IntersectionObserver interception, and no DOM injection into core
components.
