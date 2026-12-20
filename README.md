# Discourse Topic Pagination

Numbered pages for Discourse topics. Members choose how they read: classic
pages with a definite end, Discourse's continuous stream, or pages only for
long topics.

Pages are a view over the topic, not a change to it. Nothing is split, copied
or migrated in the database, and posts, permissions, permalinks and read
tracking all stay Discourse's own.

![Page links above the posts, and page controls in the topic timeline](docs/screenshots/desktop-top.png)

| Bottom of a page | Dark mode | Mobile |
| --- | --- | --- |
| ![Reply, post count, current page and page links below the posts](docs/screenshots/desktop-bottom.png) | ![A paginated topic in a dark colour scheme](docs/screenshots/desktop-dark.png) | ![Mobile: post count and Page X of Y below the posts](docs/screenshots/mobile-bottom.png) |

More screenshots: [Go to page](docs/screenshots/go-to-page.png),
[reading mode menu](docs/screenshots/reading-mode-menu.png),
[member preferences](docs/screenshots/preferences.png),
[mobile timeline](docs/screenshots/mobile-timeline.png).

## Features

- **Three reading modes.**
  - *Pages* shows a fixed number of posts per page (20 by default, counting
    the opening post). Scrolling stops at the top and bottom of the page.
  - *Continuous* is the standard Discourse stream, untouched.
  - *Auto*, the default, shows pages only for topics with more posts than a
    threshold you set (100 by default), and scrolls shorter ones.
- **Each member chooses.** The site sets the defaults, and members can pick
  their own mode and page size in their preferences or from the topic
  timeline. Either choice can be locked site-wide.
- **Familiar page controls.** A line of page links above the posts
  (‹ 1 … 10 11 12 13 14 … 65 ›), and below them Reply, "1,284 posts • Page
  12 of 65" and the same links. The topic timeline gains ‹ *Page X of Y* ›, and
  clicking *Page X of Y* opens a Go to page box. On phones, where the
  links collapse to ‹ *Page X of Y* ›, a full-width "Continue to page 13 of
  65" button follows the last post of every page but the last.
- **Links keep working.** Page links are ordinary post permalinks, so they
  open in a new tab, can be shared, and work on subfolder installs. Unread,
  last read, notifications, bookmarks, search results, quotes and the
  timeline all open the page that holds the post. Back, Forward and refresh
  behave as expected.
- **Pages respect permissions.** A page is built from the posts the reader
  is allowed to see. Deleted posts, whispers and ignored users never shift
  page boundaries, and never leak a post id or a count.
- **Live updates.** A reply on an earlier page updates the totals without
  moving the reader. On the last page, new replies appear while there is
  room, and then a link to the new page is offered. Edits, deletes and
  restores are reconciled in place.
- **Light on the server.** Changing page costs one small lookup and one
  request for the posts that are not already loaded. In continuous mode the
  plugin makes no requests at all.
- **Mobile, dark mode and custom colour schemes.** The controls use core
  components and colour variables only.

Personal messages and filtered views (top replies, posts by one user, replies
to a post, nested views) always use the standard reader. Topic lists, search
and every other page are untouched.

## Installation

Follow the standard [plugin installation guide](https://meta.discourse.org/t/install-a-plugin/19157):
add the repository to your `app.yml` and rebuild.

```yaml
hooks:
  after_code:
    - exec:
        cd: $home/plugins
        cmd:
          - git clone https://github.com/multidimension-al/discourse-topic-pagination.git
```

```bash
cd /var/discourse
```

```bash
./launcher rebuild app
```

The plugin is enabled as soon as it is installed, in Auto mode. It adds no
database tables or migrations. Member preferences are stored as two user
custom fields.

## Settings

Admin → Plugins → Topic pagination, or search the site settings for
`topic pagination`.

| Setting | Default | Description |
| --- | --- | --- |
| `topic pagination enabled` | on | Master switch. Off restores the standard reader for everyone. |
| `topic pagination default mode` | `auto` | Mode for guests and for members who have not chosen: `auto`, `paginated` or `continuous`. |
| `topic pagination auto threshold` | 100 | In Auto mode, topics with more posts than this open in pages. Counts the posts the reader can see. |
| `topic pagination allow member choice` | on | Members may choose their own mode. Off applies the default mode to everyone. Saved choices are kept and return when it is turned back on. |
| `topic pagination default page size` | 20 | Posts per page, counting the opening post. Must be one of the allowed sizes. |
| `topic pagination allowed page sizes` | `10\|15\|20\|25\|50\|100` | Sizes members may pick from. Whole numbers from 1 to 100, at most 20 entries, and the list must include the default. |
| `topic pagination allow member page size` | on | Members may choose their own page size. Off uses the default size for everyone. |
| `topic pagination page links` | `both` | Where page links appear: `both` (above and below the posts), `top` or `bottom`. |
| `topic pagination show topic switch` | on | Show the reading mode menu in the topic timeline to members who may choose their mode. |
| `topic pagination show timeline` | on | Keep the topic timeline on paginated topics, with page controls. Off shows the compact progress control instead. |

### Common setups

- **Pages for everyone, like a classic forum.** Set the default mode to
  `paginated` and turn off `topic pagination allow member choice`.
- **Match the forum you migrated from.** Add its posts-per-page to the
  allowed sizes, make it the default size, and turn off
  `topic pagination allow member page size` so page numbers mean the same
  thing for every reader.
- **Opt-in only.** Set the default mode to `continuous`. Nothing changes
  until a member chooses Pages or Auto.

### Member preferences

Members find their options under Preferences → Interface → *Topic
navigation*:

- **Read topics as:** *Site default*, *Auto*, *Pages* or *Continuous*.
  "Site default" stores nothing, so the member follows any later change to
  the site's default.
- **Posts per page:** shown when the member reads in pages and personal
  sizes are allowed.

Changes save immediately and apply on all of the member's devices. Other
open tabs switch at once. The reading mode menu in the topic timeline
changes the same preference.

## Compatibility

Requires Discourse **2026.8.0** or later. The test suite runs every day
against the current Discourse and against each release from 2026.9 on.

Discourse has no supported extension point for limiting the posts a topic
shows, so the plugin overrides a small set of post-stream internals, which
Discourse is free to change. Three things keep that safe:

- **A startup check.** The overrides live in one module that verifies
  everything it depends on before touching anything. If a Discourse update
  changes one of them, the plugin switches itself off, every topic uses the
  standard reader, and admins see a notice. Nothing is left half-working.
- **A branch per Discourse release.** Discourse automatically installs the
  version of the plugin that matches the release you run, so a fix for the
  newest Discourse never reaches a site on an older one.
- **Daily tests.** A Discourse change that affects the plugin shows up as a
  failed test run within a day.

You do not need to do anything to benefit from this: install from the
default branch and Discourse picks the right version.
[docs/compatibility.md](docs/compatibility.md) has the details, the tested
versions, and the full list of internals the plugin depends on.

## Limitations

- **Read tracking is Discourse's.** Posts are marked read only when they
  are on screen, so skipped pages stay unread. Discourse's per-topic "last
  read" position still moves to the furthest post read, exactly as it does
  after a jump with the timeline. After skipping from page 1 to page 5,
  topic lists treat the topic as read up to page 5.
- **The timeline scrubber is not divided into pages.** Page boundaries
  appear as *Page X of Y* beneath it.
- **Search engines see the standard pages.** Discourse's crawler view has
  its own pagination, which the plugin does not change.
- Not included: page links in topic lists, and pagination for private
  messages.

## Uninstalling

- **To turn it off,** disable `topic pagination enabled`. Every topic
  returns to the standard reader at once. Member preferences are kept in
  case you enable it again.
- **To remove it,** delete the `git clone` line from `app.yml` and rebuild.
  Nothing in your topics or posts needs restoring. To also delete the
  stored member preferences:

  ```bash
  cd /var/discourse
  ```

  ```bash
  ./launcher enter app
  ```

  ```bash
  rails runner 'UserCustomField.where(name: %w[topic_pagination_mode topic_pagination_page_size]).delete_all'
  ```

## Development

From a Discourse checkout with the plugin in `plugins/`:

```bash
LOAD_PLUGINS=1 bin/rspec plugins/discourse-topic-pagination/spec
```

```bash
bin/qunit --target discourse-topic-pagination
```

```bash
bin/lint plugins/discourse-topic-pagination
```

[docs/testing.md](docs/testing.md) describes what the suites cover and
includes a manual checklist. [docs/compatibility.md](docs/compatibility.md)
explains how the plugin fits into Discourse's topic reader.

Bug reports and pull requests are welcome on
[GitHub](https://github.com/multidimension-al/discourse-topic-pagination/issues).

## License

[MIT](LICENSE)
