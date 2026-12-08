// MR button for the tab bar: the focused space's merge request (GitLab) or pull
// request (GitHub), drawn left of Files / Changes — the herdr-app twin of
// pi-setup's pi-mr. Nothing is drawn (no gap left) when there is no repo, no
// request, or the lookup failed: stale data is never shown.
//
//   [⬤ !31681]   icon shape = request state, icon color = CI (state color without CI)
//
// The branch comes from the focused pane (`panes()[].branch`, kept live by Herdr);
// the forge is asked through `glab` / `gh` on the space's machine, so their own
// auth is reused and a remote space queries from where its checkout lives.
// Parsing and filtering live in forge.js, generated from pi-mr's forge.ts so the
// two stay identical (fork filter, default-branch history, CI fallback).
//
// Top-level names here stay clear of the `herdr` exports (no `run`): a hot reload
// once left an old top-level function shadowing the import of the same name.

import { div } from "gpui-kit";
import { h_flex } from "gpui-base";
import { exec, focused, panes, spaces, window, agents, shared, setShared } from "herdr";
import {
  ciFromGitlabCommit,
  detectForge,
  GITHUB_PR_FIELDS,
  GITHUB_REPO_FIELDS,
  githubLogin,
  githubRemoteRepos,
  githubRepoInfo,
  gitlabApiPath,
  gitlabCommitPath,
  GITLAB_PROJECT_PATH,
  gitlabRepoInfo,
  normalizeGithub,
  normalizeGitlab,
  parseRemoteUrls,
} from "./forge.js";

/** How often the focused target is re-read (no I/O: Herdr's live data). */
const TICK_MS = 2_000;
/** How long a fetched request stays fresh before being re-queried. */
const REFRESH_MS = 60_000;
/** Backoff after a failure (missing CLI, auth loss, network) or no forge. */
const RETRY_MS = 5 * 60_000;
const GIT_TIMEOUT_MS = 5_000;
const CLI_TIMEOUT_MS = 20_000;

const STATE_ICON = { opened: "⬤", draft: "◌", merged: "✔", closed: "✕" };
const STATE_TEXT = { opened: "open", draft: "draft", merged: "merged", closed: "closed" };
const CI_TEXT = { success: "CI passed", failed: "CI failed", running: "CI running" };

function parseJson(text) {
  try {
    return JSON.parse(text);
  } catch {
    return undefined;
  }
}

/** Run on the space's machine; `on` omitted for this computer. */
function mrExec(machine, cmd, args, cwd, timeout) {
  return exec(cmd, args, machine ? { cwd, on: machine, timeout } : { cwd, timeout });
}

/** Shared-state key the agents list (my-side) reads: pane id -> published request. */
export const MR_SHARED = "mr.status";

/** A pane's folder, branch and machine; null without a branch. */
function paneTarget(pane, spaceId, cwdFallback) {
  const branch = pane?.branch;
  // Detached HEAD has no branch to look up.
  if (!branch || branch === "HEAD" || branch.startsWith("(")) return null;
  const cwd = pane.cwd || cwdFallback;
  if (!cwd) return null;
  const machine = spaces().find((s) => s.id === spaceId)?.machine ?? null;
  return { pane: pane.pane, machine, cwd, branch, key: JSON.stringify([machine, cwd, branch]) };
}

/** The focused pane's target. */
function focusedTarget(all) {
  const f = focused();
  if (!f?.pane) return null;
  return paneTarget(all.find((p) => p.pane === f.pane), f.space, f.cwd);
}

// What is shown is looked up from the focused pane *at render time*: the target
// (machine, folder, branch) is read synchronously from Herdr's live data, and only
// a result recorded for that exact target is drawn. Switching spaces can't leave
// the previous space's request on screen while the new one is still being asked.
//
// Besides the focused pane, every agent's pane is watched too, and the results are
// published to shared(MR_SHARED) by pane id with the folder and branch they belong
// to, for the agents list in the sidebar (another mod, so no shared memory).
export class MrWatcher {
  constructor() {
    this.tops = new Map(); // JSON[machine, cwd] -> repo top-level folder | null
    this.repos = new Map(); // JSON[machine, top] -> { forge, facts, retryAt }
    this.requests = new Map(); // JSON[machine, top, branch] -> { info, at, retryAt }
    this.resolved = new Map(); // target key -> requests key | null (not a repo)
    this.inflight = new Set(); // target keys being refreshed
    this.querying = new Set(); // requests keys being asked of the forge (a target key can equal one)
    this.lastTarget = undefined; // target key seen by the last render
    this.published = undefined; // JSON of the last shared(MR_SHARED) write
  }

  /** Call from the view's init. */
  start(cx) {
    // shared() outlives the app: drop what an earlier run left before anything reads it.
    if (shared(MR_SHARED) !== undefined) setShared(MR_SHARED, {});
    cx.timer.every(TICK_MS, (cx) => this.tick(cx));
    this.tick(cx);
  }

  /** The request recorded for a target, or undefined. */
  infoFor(target) {
    const requestKey = target ? this.resolved.get(target.key) : undefined;
    return requestKey ? this.requests.get(requestKey)?.info : undefined;
  }

  /**
   * Call from the view's render: the request for the focused pane, or undefined
   * when there is none or it hasn't been looked up yet. A new target starts its
   * lookup right away instead of waiting for the next tick.
   */
  current(cx) {
    const target = focusedTarget(panes());
    const key = target?.key ?? null;
    if (key !== this.lastTarget) {
      this.lastTarget = key;
      if (target) cx.timer.after(0, (cx) => this.tick(cx));
    }
    const info = this.infoFor(target);
    return info ? { info, branch: target.branch } : undefined;
  }

  /** Focused pane first, then every agent's pane. */
  targets() {
    const all = panes();
    const byPane = new Map(all.map((p) => [p.pane, p]));
    const list = [];
    const first = focusedTarget(all);
    if (first) list.push(first);
    for (const a of agents()) {
      const target = paneTarget(byPane.get(a.pane), a.space, null);
      if (target) list.push(target);
    }
    return list;
  }

  tick(cx) {
    const list = this.targets();
    this.publish(list);
    const seen = new Set();
    for (const target of list) {
      if (seen.has(target.key) || this.inflight.has(target.key)) continue;
      seen.add(target.key);
      this.inflight.add(target.key);
      cx.spawn(async (cx) => {
        try {
          await this.refresh(cx, target);
        } catch (err) {
          console.log(`mr: ${err?.message ?? err}`);
        } finally {
          this.inflight.delete(target.key);
        }
      });
    }
  }

  /** Agent panes' requests for the sidebar, written only when something changed. */
  publish(list) {
    const out = {};
    for (const target of list) {
      const info = this.infoFor(target);
      if (!info) continue;
      const { ref, title, state, ci, conflicts, url } = info;
      out[target.pane] = { cwd: target.cwd, branch: target.branch, ref, title, state, ci, conflicts, url };
    }
    const json = JSON.stringify(out);
    if (json === this.published) return;
    this.published = json;
    setShared(MR_SHARED, out);
  }

  async refresh(cx, target) {
    const top = await this.topLevel(target);
    const key = top ? JSON.stringify([target.machine, top, target.branch]) : null;
    if (this.resolved.get(target.key) !== key) {
      this.resolved.set(target.key, key);
      this.changed(cx);
    }
    if (!key) return;

    const now = Date.now();
    const entry = this.requests.get(key);
    if (entry && now < entry.retryAt) return;
    if (entry && now - entry.at < REFRESH_MS) return;
    // Don't poll the forge for a window nobody can see; a focus change still refreshes.
    if (entry && window()?.visible === false) return;
    // Two targets in one checkout (two panes, same branch) share one lookup.
    if (this.querying.has(key)) return;
    this.querying.add(key);
    try {
      const repo = await this.repository(target.machine, top);
      if (!repo.forge) {
        this.requests.set(key, { info: undefined, at: now, retryAt: repo.retryAt });
        return this.changed(cx);
      }
      try {
        const checkout = { branch: target.branch, ...repo.facts };
        const info = await this.query(target.machine, top, repo.forge, checkout);
        this.requests.set(key, { info, at: Date.now(), retryAt: 0 });
      } catch (err) {
        // Hide rather than show something stale or wrong.
        console.log(`mr: ${target.branch}: ${err?.message ?? err}`);
        this.requests.set(key, { info: undefined, at: Date.now(), retryAt: Date.now() + RETRY_MS });
      }
      this.changed(cx);
    } finally {
      this.querying.delete(key);
    }
  }

  changed(cx) {
    this.publish(this.targets());
    cx.notify();
  }

  async topLevel({ machine, cwd }) {
    const k = JSON.stringify([machine, cwd]);
    if (this.tops.has(k)) return this.tops.get(k);
    let top = null;
    try {
      const res = await mrExec(machine, "git", ["rev-parse", "--show-toplevel"], cwd, GIT_TIMEOUT_MS);
      if (res.code === 0) top = res.stdout.trim() || null;
    } catch {
      // Unreachable machine or no git: nothing to show (asked again next start).
    }
    this.tops.set(k, top);
    return top;
  }

  /** Forge and repository facts, once per checkout (retried after a failure). */
  async repository(machine, top) {
    const k = JSON.stringify([machine, top]);
    const known = this.repos.get(k);
    if (known && (known.forge || Date.now() < known.retryAt)) return known;

    let urls = [];
    let forge;
    try {
      const res = await mrExec(machine, "git", ["config", "--get-regexp", "^remote\\..*\\.url$"], top, GIT_TIMEOUT_MS);
      if (res.code === 0) {
        urls = parseRemoteUrls(res.stdout);
        forge = detectForge(urls);
      }
    } catch {
      // No remotes, or the machine went away.
    }
    const facts = forge ? await this.describe(machine, top, forge, urls) : {};
    const repo = { forge, facts, retryAt: forge ? 0 : Date.now() + RETRY_MS };
    this.repos.set(k, repo);
    return repo;
  }

  /** Default branch, and on GitHub which repositories count as this checkout's. Best effort. */
  async describe(machine, top, forge, urls) {
    try {
      if (forge === "gitlab") {
        const res = await mrExec(machine, "glab", ["api", GITLAB_PROJECT_PATH], top, CLI_TIMEOUT_MS);
        return res.code === 0 ? gitlabRepoInfo(parseJson(res.stdout)) : {};
      }
      const [repoRes, loginRes] = await Promise.all([
        mrExec(machine, "gh", ["repo", "view", "--json", GITHUB_REPO_FIELDS], top, CLI_TIMEOUT_MS),
        mrExec(machine, "gh", ["config", "get", "-h", "github.com", "user"], top, GIT_TIMEOUT_MS),
      ]);
      return {
        repos: githubRemoteRepos(urls),
        ...(repoRes.code === 0 ? githubRepoInfo(parseJson(repoRes.stdout)) : {}),
        ...(loginRes.code === 0 ? { login: githubLogin(loginRes.stdout) } : {}),
      };
    } catch {
      return forge === "github" ? { repos: githubRemoteRepos(urls) } : {};
    }
  }

  async query(machine, top, forge, checkout) {
    if (forge === "gitlab") {
      const res = await mrExec(machine, "glab", ["api", gitlabApiPath(checkout.branch)], top, CLI_TIMEOUT_MS);
      if (res.code !== 0) throw new Error(res.stderr.trim() || `glab exited ${res.code}`);
      const info = normalizeGitlab(parseJson(res.stdout), checkout);
      // Self-hosted GitLab leaves head_pipeline null; the head commit still knows.
      if (info && info.ci === "none" && info.sha) {
        try {
          const ci = await mrExec(machine, "glab", ["api", gitlabCommitPath(info.sha)], top, CLI_TIMEOUT_MS);
          if (ci.code === 0) info.ci = ciFromGitlabCommit(parseJson(ci.stdout));
        } catch {
          // Keep ci: "none"; the request is still worth showing.
        }
      }
      return info;
    }
    const res = await mrExec(
      machine,
      "gh",
      ["pr", "list", "--head", checkout.branch, "--state", "all", "--limit", "5", "--json", GITHUB_PR_FIELDS],
      top,
      CLI_TIMEOUT_MS,
    );
    if (res.code !== 0) throw new Error(res.stderr.trim() || `gh exited ${res.code}`);
    return normalizeGithub(parseJson(res.stdout), checkout);
  }
}

/** Width the tab bar should reserve for the button: padding, icon, gap, ~7.5 px a character. */
export function mrButtonWidth(info) {
  return info ? 18 + 11 + 6 + info.ref.length * 7.5 + (info.conflicts ? 18 : 0) : 0;
}

/** The button, with the same metrics as the Files / Changes panel buttons. */
export function mrButton(info, branch, t) {
  const good = t.ansi2 ?? t.done;
  const bad = t.ansi1 ?? t.blocked;
  const warn = t.ansi3 ?? t.working;
  const stateColor = { opened: good, draft: t.dim, merged: t.accent, closed: bad }[info.state];
  const ciColor = { success: good, failed: bad, running: warn }[info.ci];
  // Shape says the state; for a live request the color says CI, the thing to act on.
  const live = info.state === "opened" || info.state === "draft";
  const iconColor = live && ciColor ? ciColor : stateColor;
  const facts = [info.ref, STATE_TEXT[info.state], CI_TEXT[info.ci], info.conflicts ? "conflicts" : null];
  const tip = [facts.filter(Boolean).join(" · "), info.title, `branch ${branch}`].filter(Boolean).join("\n");

  return h_flex().id("panel-mr").h(28).px(9).gap(6).flex_none().items_center().rounded(7)
    .text_size(12.5).text_color(t.muted).hover((s) => s.bg(t.hover).text_color(t.foreground))
    .accessibility_label(`Merge request ${info.ref}`).tooltip(tip)
    .on_mouse_down("left", (_e, cx) => cx.stop_propagation())
    .on_click((_e, cx) => {
      if (info.url) cx.open_url(info.url);
    })
    .child(div().flex_none().text_size(11).text_color(iconColor).child(STATE_ICON[info.state]))
    .child(div().flex_none().child(info.ref))
    .when(info.conflicts, (el) => el.child(div().flex_none().text_color(warn).child("⚠")));
}
