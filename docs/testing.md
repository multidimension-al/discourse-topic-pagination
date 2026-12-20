# Testing

## Running the suites

From a Discourse checkout with the plugin in `plugins/discourse-topic-pagination`:

```bash
LOAD_PLUGINS=1 bin/rspec plugins/discourse-topic-pagination/spec
```

```bash
bin/qunit --target discourse-topic-pagination
```

```bash
bin/lint plugins/discourse-topic-pagination
```

To run the linters the way CI does, from the plugin directory:

```bash
pnpm install --frozen-lockfile && pnpm lint
```

```bash
bundle install && bundle exec rubocop . && bundle exec stree check Gemfile $(git ls-files '*.rb')
```

CI uses Discourse's shared plugin workflow
(`.github/workflows/discourse-plugin.yml`), which runs all of the above
against the current Discourse on every push and pull request, and once a day
on a schedule. A second job runs the specs and QUnit tests against Discourse
releases 2026.9 to 2026.11. See [compatibility.md](compatibility.md) for
why.

## What is covered

| Suite | Files | Covers |
| --- | --- | --- |
| Request and model specs | `spec/requests`, `spec/lib` | The page lookup and preference endpoints, setting validation, and preference resolution. |
| System specs | `spec/system` | The reader in a real browser against a real server. |
| QUnit unit tests | `test/javascripts/unit` | Page arithmetic, preference resolution, and the core compatibility check. |
| QUnit acceptance tests | `test/javascripts/acceptance` | The reader against a generated 65-post topic, with every request recorded. |

All test data is generated. Nothing is copied from a real site.

| Scenario | Suites |
| --- | --- |
| A link to post 43 at 20 per page shows exactly posts 41–60; Previous, Next and Go to page move between pages | system, acceptance |
| Nothing is loaded past either edge of a page, however far the reader scrolls | system, acceptance |
| Page counts and slices at 0, 1, 19, 20, 21, 40 and 41 posts, and a 1,284-post topic | request, unit |
| Deleted posts: pages count positions, not post numbers, and agree with core's own stream for staff, members and guests | request |
| Whispers are never disclosed to members, by id or by count | request, system |
| Restricted topics return 403 or 404 with no detail; private messages are not served | request |
| Ignored users are excluded as core excludes them | request |
| The lookup records no visit and no read state | request |
| Skipped pages are not marked as read | system |
| Direct links, Back and Forward between pages | system |
| A slow or failed page load keeps the current page, ignores stale responses and offers Retry | acceptance |
| A live reply on an earlier page updates the totals without moving the reader | acceptance |
| A live reply on the last page fills the page but never overflows it, then offers the new page | acceptance |
| Deleting the only post on the last page moves the reader to the new last page | acceptance |
| Auto mode pages only topics over the threshold, and stores nothing | unit, acceptance |
| Guests and members who have not chosen follow the site default | request, system, unit, acceptance |
| A member's choice survives a change of default, and a lock; unlocking restores it | request, system, unit |
| Invalid or locked preference changes are refused and change nothing | request |
| A preference can only be changed by its own member, and not through core's user update endpoint | request |
| A change made in another tab applies to the open topic | request, acceptance |
| The reading mode menu saves the preference and applies it at once; a failed save keeps the old mode | system, acceptance |
| The timeline shows the page, changes pages, and stays usable at the end of a topic; it can be hidden | system, acceptance |
| Private messages and filtered views use the standard reader | acceptance |
| Continuous mode makes no plugin requests | acceptance |
| A disabled plugin leaves topics alone, removes its endpoints and its serialized data | request, system, acceptance |
| Mega topics (10,000 or more posts), where core sends no stream | request |

## Manual checklist

Useful on a staging site before a Discourse upgrade. You need a topic with at
least 65 posts, a test member and a second account. The post numbers below
assume 20 posts per page.

1. As the member, open Preferences → Interface and set *Read topics as* to
   *Pages*. "Saved" appears.
2. Open a link to post 43. Posts 41–60 are shown, page 3 is current in the
   page links, and the line below the posts reads "N posts • Page 3 of …".
3. Scroll to the very bottom and the very top. No posts are added at either
   edge.
4. Click Previous (posts 21–40), then Next twice, then the browser's Back and
   Forward. Each shows the right page, and a refresh keeps it.
5. In the timeline, drag the handle, click the end date, use Previous and
   Next, and click *Page X of Y* to go to a page by number. Each lands on the
   right page.
6. From the second account, reply to the topic. On an earlier page only the
   totals change. On a last page with room, the reply appears.
7. Choose *Continuous* in the timeline's reading mode menu. The page links
   disappear and posts load as you scroll again.
8. Open a private message. It uses the standard reader.
9. Turn off `topic pagination enabled`. Every topic uses the standard reader.

## Not covered by automated tests

These paths are implemented but are only exercised by hand, or not at all.
Reports are welcome.

- Mega topics in a browser. Only the server lookup is covered.
- Posts moved into or out of a topic while it is open. They are reconciled on
  the next page lookup.
- Gaps left by ignored users (`fillGapBefore`, `fillGapAfter`) on the client.
- Each entry point on its own (unread, last read, notification, bookmark,
  search result, quote). They all share core's post-URL path, which is
  covered by direct links, same-topic jumps and the timeline.
- A member's own reply posted from a full last page.
- Moderation actions other than delete and restore (hide, unlist, change
  owner).
- Real phones and screen readers. Mobile is tested by emulation, and
  accessibility by checking roles, labels and focus in the DOM.
