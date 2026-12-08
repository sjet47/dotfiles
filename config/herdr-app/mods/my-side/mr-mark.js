// MR mark for agent rows: the merge request of the branch each agent's pane is on.
//
// The lookups run in my-tabs (mr.js, MrWatcher), which publishes shared("mr.status")
// as pane id -> { cwd, branch, ref, title, state, ci, conflicts, url }. An entry is
// only used while the pane is still in that folder on that branch, so a `git switch`
// never leaves the old request on the row. Same glyphs and colors as the tab-bar
// button: shape = request state, color = CI for a live request (state color without CI).
//
// Top-level names stay clear of the `herdr` exports (no `run`): a hot reload once
// left an old top-level function shadowing the import of the same name.

import { div } from "gpui-kit";
import { panes, shared } from "herdr";

const MR_SHARED = "mr.status"; // keep in sync with my-tabs/mr.js
const STATE_ICON = { opened: "⬤", draft: "◌", merged: "✔", closed: "✕" };
const STATE_TEXT = { opened: "open", draft: "draft", merged: "merged", closed: "closed" };
const CI_TEXT = { success: "CI passed", failed: "CI failed", running: "CI running" };

/** pane id -> published request, only for panes still on the folder and branch it was asked for. */
export function mrEntries() {
  const published = shared(MR_SHARED);
  const out = new Map();
  if (!published || typeof published !== "object") return out;
  for (const pane of panes()) {
    const entry = published[pane.pane];
    if (entry && entry.cwd === pane.cwd && entry.branch === pane.branch) out.set(pane.pane, entry);
  }
  return out;
}

/** The mark: the state glyph, hover for the details, click opens the request. */
export function mrMark(entry, address, t) {
  const good = t.ansi2 ?? t.done;
  const bad = t.ansi1 ?? t.blocked;
  const warn = t.ansi3 ?? t.working;
  const stateColor = { opened: good, draft: t.dim, merged: t.accent, closed: bad }[entry.state] ?? t.dim;
  const ciColor = { success: good, failed: bad, running: warn }[entry.ci];
  const live = entry.state === "opened" || entry.state === "draft";
  const facts = [entry.ref, STATE_TEXT[entry.state], CI_TEXT[entry.ci], entry.conflicts ? "conflicts" : null];
  const tip = [facts.filter(Boolean).join(" · "), entry.title, `branch ${entry.branch}`].filter(Boolean).join("\n");
  return div().id(`agent-mr-${address}`).flex_none().text_size(9.5)
    .text_color(live && ciColor ? ciColor : stateColor)
    .tooltip(tip)
    .on_click((_e, cx) => {
      cx.stop_propagation();
      if (entry.url) cx.open_url(entry.url);
    })
    .child(STATE_ICON[entry.state] ?? "?");
}
