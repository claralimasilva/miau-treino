"""Fail-closed, read-only check for a GitHub-attested Flutter PR result."""
import io
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

WORKFLOW = ".github/workflows/quality-checks.yml"
PROOF = "flutter-quality-proof.json"
SHA = re.compile(r"[0-9a-f]{40}")
REQUIRED = {"Install dependencies", "Check Dart formatting and dependency lockfile",
            "Analyze Dart code", "Run Flutter tests"}


class NoProof(ValueError):
    pass


def require(ok, reason):
    if not ok:
        raise NoProof(reason)


def command(*args):
    return subprocess.run(args, check=True, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, timeout=15).stdout


def git(*args):
    return command("git", *args).decode().strip()


def verify(repo, repo_id, before, after, *, api, obj, workflow_unchanged, attest):
    """Return the verified run ID, or raise without granting reuse."""
    require(SHA.fullmatch(before) and SHA.fullmatch(after), "invalid push SHAs")
    current = obj(after)
    parents = [p["sha"] for p in current["parents"]]
    require(len(parents) == 2 and parents[0] == before, "not a single merge commit")
    head = parents[1]
    require(SHA.fullmatch(head), "invalid PR head")
    tree = current["tree"]["sha"]
    require(SHA.fullmatch(tree), "invalid main tree")
    require(workflow_unchanged(), "CI definition changed in this merge")

    prs = api(f"commits/{after}/pulls")
    matches = [p for p in prs if p["merge_commit_sha"] == after and
               p["merged_at"] and p["base"]["ref"] == "main" and
               p["base"]["repo"]["id"] == repo_id and
               p["head"]["repo"]["id"] == repo_id and p["head"]["sha"] == head]
    require(len(matches) == 1, "no unique same-repository merged PR")
    pr = matches[0]["number"]
    require(type(pr) is int and pr > 0, "invalid PR number")

    path = WORKFLOW.rsplit("/", 1)[1]
    runs = api(f"actions/workflows/{path}/runs?event=pull_request&head_sha={head}&per_page=1")
    require(len(runs["workflow_runs"]) == 1, "no canonical PR run")
    run = runs["workflow_runs"][0]
    require(run["event"] == "pull_request" and run["path"] == WORKFLOW and
            run["status"] == "completed" and run["conclusion"] == "success" and
            run["head_sha"] == head and run["run_attempt"] == 1 and
            run["repository"]["id"] == repo_id and run["head_repository"]["id"] == repo_id,
            "PR run is not an eligible first-attempt success")
    run_id = run["id"]
    require(type(run_id) is int and run_id > 0, "invalid run ID")
    jobs = api(f"actions/runs/{run_id}/attempts/1/jobs?per_page=100")["jobs"]
    for name, steps in (("quality", REQUIRED), ("quality-proof", {"Sign Flutter tree proof", "Verify Flutter tree proof"})):
        selected = [j for j in jobs if j["name"] == name]
        require(len(selected) == 1 and selected[0]["conclusion"] == "success" and
                steps <= {s["name"] for s in selected[0]["steps"] if s["conclusion"] == "success"},
                f"required {name} steps did not run successfully")

    artifacts = api(f"actions/runs/{run_id}/artifacts?name=flutter-quality-proof")
    allowed = [a for a in artifacts["artifacts"] if a["name"] == "flutter-quality-proof"]
    require(len(allowed) == 1 and not allowed[0]["expired"] and
            0 < allowed[0]["size_in_bytes"] <= 32768, "proof artifact missing or ambiguous")
    artifact_id = allowed[0]["id"]
    require(type(artifact_id) is int and artifact_id > 0, "invalid artifact ID")
    archive = api(f"actions/artifacts/{artifact_id}/zip", raw=True)
    require(len(archive) <= 32768, "oversize proof archive")
    with zipfile.ZipFile(io.BytesIO(archive)) as z:
        require(z.namelist() == [PROOF] and z.getinfo(PROOF).file_size <= 4096,
                "unexpected proof archive contents")
        data = z.read(PROOF)

    receipt = json.loads(data)
    tested = receipt["tested"]
    require(isinstance(tested, str) and SHA.fullmatch(tested), "invalid tested SHA")
    require(receipt == {"schema": 1, "repo": repo, "run": run_id, "attempt": 1,
                        "pr": pr, "base": before, "head": head, "tested": tested,
                        "tree": tree}, "signed receipt fields do not match the merge")
    tested_commit = obj(tested)
    require(tested_commit["tree"]["sha"] == tree and
            [p["sha"] for p in tested_commit["parents"]] == parents,
            "tested Git object has different content or parents")
    attest(data, tested, pr)
    return run_id


def main():
    env = os.environ
    try:
        repo = env["GITHUB_REPOSITORY"]
        before, after = env["PUSH_BEFORE"], env["GITHUB_SHA"]
        require(env["GITHUB_EVENT_NAME"] == "push" and env["GITHUB_REF"] == "refs/heads/main",
                "only pushes to main are eligible")
        require(after == git("rev-parse", "HEAD"), "unexpected main checkout")
        def api(path, *, raw=False):
            result = command("gh", "api", f"repos/{repo}/{path}")
            return result if raw else json.loads(result)
        def obj(sha):
            result = api(f"git/commits/{sha}")
            require(result["sha"] == sha, "Git object lookup returned a different SHA")
            return result
        def unchanged():
            paths = (WORKFLOW, "scripts/ci_flutter_reuse.py")
            return all(git("rev-parse", f"{before}:{path}") == git("rev-parse", f"{after}:{path}")
                       for path in paths)
        def attest(data, tested, pr):
            with tempfile.TemporaryDirectory() as tmp:
                path = Path(tmp) / PROOF
                path.write_bytes(data)
                command("gh", "attestation", "verify", str(path), "--repo", repo,
                        "--signer-workflow", f"{repo}/{WORKFLOW}",
                        "--signer-digest", tested, "--source-digest", tested,
                        "--source-ref", f"refs/pull/{pr}/merge", "--deny-self-hosted-runners")
        run = verify(repo, int(env["GITHUB_REPOSITORY_ID"]), before, after, api=api,
                     obj=obj, workflow_unchanged=unchanged, attest=attest)
    except NoProof as e:
        note = f"Running all checks: {e}."
    except (OSError, ValueError, TypeError, KeyError, IndexError, subprocess.SubprocessError,
            zipfile.BadZipFile):
        note = "Running all checks: GitHub evidence could not be fully verified."
    else:
        enabled = env.get("REUSE_ENABLED") == "true"
        if enabled:
            with open(env["GITHUB_OUTPUT"], "a") as output:
                print("reuse=true", file=output)
        note = f"PR run {run} verified for the exact main tree."
        note += " Reusing analyze and Flutter tests." if enabled else " Shadow mode: still running all checks."
    print(note)
    with open(env["GITHUB_STEP_SUMMARY"], "a") as summary:
        print(note, file=summary)


if __name__ == "__main__":
    main()
