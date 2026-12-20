# Changelog

## 0.1.0

First public release.

- Three reading modes for ordinary topics: *Pages*, *Continuous* and *Auto*
  (pages only for topics longer than a configurable threshold).
- Site settings for the default mode, the Auto threshold, the default and
  allowed page sizes, and whether members may choose their own mode and size.
- Member preferences under Preferences → Interface, and a reading mode menu
  in the topic timeline that changes the same preference. A change reaches
  the member's other open tabs and devices at once.
- Page links above and below the posts, with the post count and current page
  below. Placement is configurable.
- Page controls in the topic timeline, on desktop and mobile, with a Go to
  page box.
- Permission-checked page lookup that follows each reader's own view of the
  topic, so hidden posts never shift page boundaries.
- Live replies, edits, deletes and restores reconciled without moving the
  reader.
- A startup compatibility check: if a Discourse update changes something the
  plugin depends on, it switches itself off, topics use the standard reader,
  and admins see a notice.
- Tested daily against the current Discourse and each release from 2026.9 on
  (2026.8 is supported but tested by hand).
- Posts numbered below 1, which another plugin may place before the opening
  post, are shown above page 1 and take no page slot.
- On phones, a full-width "Continue to page X of Y" button follows the last
  post of every page except the last.
- Fixed: after changing page, Forward could return to the page just left
  when the change happened right after scrolling.
- Fixed: a post numbered 0 is accepted as the anchor of a page lookup.
