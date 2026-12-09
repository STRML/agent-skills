#!/usr/bin/env python3
"""Fetch open PR metadata, reviews, comments, CI checks, and git refs for PR swarm triage.

Writes:
  <out_dir>/index.json     - list of PR summaries
  <out_dir>/pr-<N>.json    - full PR metadata (body, comments, reviews, checks, files)
And fetches git refs:
  origin/<base> + refs/pr/<N> for every selected PR.
"""
import argparse
import concurrent.futures
import json
import os
import subprocess
import sys

PR_FIELDS = (
    "number,title,body,author,isDraft,state,baseRefName,headRefName,headRefOid,"
    "maintainerCanModify,mergeable,mergeStateStatus,reviewDecision,additions,"
    "deletions,changedFiles,updatedAt,createdAt,url,labels,reviews,comments,"
    "statusCheckRollup,files"
)


def run(cmd, cwd=None, check=True):
    res = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    if check and res.returncode != 0:
        raise RuntimeError(f"cmd failed ({res.returncode}): {' '.join(cmd)}\n{res.stderr.strip()}")
    return res.stdout


def fetch_pr_json(repo, num, out_dir):
    raw = run(["gh", "pr", "view", str(num), "--repo", repo, "--json", PR_FIELDS])
    data = json.loads(raw)
    path = os.path.join(out_dir, f"pr-{num}.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
    return data


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", required=True, help="owner/repo")
    ap.add_argument("--workspace", default=".", help="git repository path")
    ap.add_argument("--out-dir", default=".tmp/pr-triage", help="output directory for JSON snapshots")
    ap.add_argument("--remote", default="origin", help="git remote name")
    ap.add_argument("--base", default="main", help="base branch name on remote")
    ap.add_argument("--prs", nargs="*", type=int, help="specific PR numbers (default: all open PRs)")
    ap.add_argument("--workers", type=int, default=8, help="concurrent gh fetchers")
    args = ap.parse_args()

    out_dir = os.path.abspath(os.path.join(args.workspace, args.out_dir)) if not os.path.isabs(args.out_dir) else args.out_dir
    os.makedirs(out_dir, exist_ok=True)

    if args.prs:
        pr_nums = sorted(set(args.prs))
    else:
        raw = run([
            "gh", "pr", "list", "--repo", args.repo, "--state", "open", "--limit", "100",
            "--json", "number",
        ])
        pr_nums = sorted(item["number"] for item in json.loads(raw))

    if not pr_nums:
        print("No open PRs found.", file=sys.stderr)
        return 0

    # 1. Fetch base branch + all PR head refs in one git fetch call
    refspecs = [f"+refs/heads/{args.base}:refs/remotes/{args.remote}/{args.base}"]
    refspecs += [f"+refs/pull/{n}/head:refs/pr/{n}" for n in pr_nums]
    print(f"Fetching {args.remote}/{args.base} and {len(pr_nums)} PR refs...", file=sys.stderr)
    run(["git", "fetch", "--no-tags", args.remote, *refspecs], cwd=args.workspace)

    # 2. Fetch full JSON metadata in parallel
    print(f"Fetching GitHub metadata for {len(pr_nums)} PRs...", file=sys.stderr)
    summaries = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
        futs = {pool.submit(fetch_pr_json, args.repo, n, out_dir): n for n in pr_nums}
        for fut in concurrent.futures.as_completed(futs):
            n = futs[fut]
            data = fut.result()
            checks = data.get("statusCheckRollup") or []
            failing = [c.get("name") or c.get("context") for c in checks if (c.get("conclusion") or c.get("state")) in ("FAILURE", "ERROR", "TIMED_OUT", "ACTION_REQUIRED")]
            pending = [c.get("name") or c.get("context") for c in checks if (c.get("status") or c.get("state")) in ("IN_PROGRESS", "QUEUED", "PENDING")]
            summaries.append({
                "number": data["number"],
                "title": data["title"],
                "author": (data.get("author") or {}).get("login", ""),
                "isDraft": data.get("isDraft", False),
                "maintainerCanModify": data.get("maintainerCanModify", False),
                "mergeable": data.get("mergeable", ""),
                "mergeStateStatus": data.get("mergeStateStatus", ""),
                "reviewDecision": data.get("reviewDecision", ""),
                "headRefOid": data.get("headRefOid", ""),
                "additions": data.get("additions", 0),
                "deletions": data.get("deletions", 0),
                "changedFiles": data.get("changedFiles", 0),
                "updatedAt": data.get("updatedAt", ""),
                "failingChecks": failing,
                "pendingChecks": pending,
                "reviewCount": len(data.get("reviews") or []),
                "commentCount": len(data.get("comments") or []),
                "url": data.get("url", ""),
            })

    summaries.sort(key=lambda x: x["number"], reverse=True)
    index_path = os.path.join(out_dir, "index.json")
    with open(index_path, "w", encoding="utf-8") as f:
        json.dump(summaries, f, indent=2)

    print(f"Wrote {len(summaries)} PR snapshots to {out_dir}")
    for s in summaries:
        flags = []
        if s["isDraft"]:
            flags.append("DRAFT")
        if s["mergeable"] == "CONFLICTING":
            flags.append("CONFLICT")
        if s["failingChecks"]:
            flags.append(f"CI_FAIL({len(s['failingChecks'])})")
        elif s["pendingChecks"]:
            flags.append(f"CI_PEND({len(s['pendingChecks'])})")
        if s["reviewDecision"]:
            flags.append(s["reviewDecision"])
        flag_s = " [" + ",".join(flags) + "]" if flags else ""
        print(f"#{s['number']} ({s['author']}, +{s['additions']}/-{s['deletions']}){flag_s}: {s['title']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
