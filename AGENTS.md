# marfa-plugin

The Marfa agent plugin: one source that installs in Claude Code and Codex. It carries four skills, one remote MCP server entry and the noticeboard hook, which is off until a person writes its config file. It ships no agents or commands. `README.md` says what each part does for a person.

- **The bundled server, `marfa-docs`, needs no sign-in and reaches no one's data.** Each Marfa instance serves its own MCP server, which the `connect` skill adds to the host.
- Both hosts read `.claude-plugin/`, `skills/` and `hooks/hooks.json` from this repository's root. There is no separate Codex manifest.

## Commands

Run these before a pull request:

- `scripts/check-skills.sh` checks each skill's frontmatter, and `scripts/check-skills.test.sh` pins its rules.
- `scripts/check-noticeboard.test.sh` tests the noticeboard hook against a stand-in `marfa`.
- `claude plugin validate --strict .` checks the manifests and fails on warnings.
- `scripts/check-install.sh` installs the plugin from the checkout into throwaway Claude Code and Codex homes, and checks what each host lists.

Test only against a throwaway home (`CLAUDE_CONFIG_DIR`, `CODEX_HOME`), as `scripts/check-install.sh` does, never your own setup.

## Skills

- **A skill adds judgement, not facts.** Facts about Marfa live in its docs (https://docs.marfa.so) and its contract (`conformance/spec/` in withmarfa/marfa), and a skill points there.
- **Check every Marfa name, tool, field and rule a skill states** against both before it merges. Commands are in `core/marfa-cli/COMMANDS.md` and the MCP tools in `core/marfa-server/src/http/mcp/tools/`, both in withmarfa/marfa.
- A skill speaks to the agent that reads it: short, imperative, and only what the agent would not do well without it.
- A skill never asks anyone to paste a key into a chat.
- A skill's `name` matches its directory, because Claude Code names a plugin skill by its directory and Codex by its `name`.

## The noticeboard hook

- **It stays off, silent and process-free until `noticeboard.conf` says `enabled = true`.** The lines of `noticeboard.sh` and `noticeboard-config.sh` before that check use only shell builtins. Keep it that way, and keep every other path quick.
- **It never waits on Marfa, never exits non-zero and never blocks a prompt.** It prints from a local copy. One detached refresh at a time (`noticeboard-sync.sh`) has a hard limit, replaces the copy atomically and keeps the old one on failure.
- **Dependencies are POSIX `sh`, the standard tools and `marfa`.** No `jq`, Python or Node, because they aren't on a stock Mac.
- **A key never goes on a command line or into the config file.** It comes from the environment, an env file or a `marfa` profile. The refresh sets `MARFA_NO_KEYCHAIN=1`, so a background run never raises a prompt.
- **Notice text is data from Marfa.** The renderer strips control characters, cuts lengths and keeps the whole output under about 5,500 characters, below the size at which either host replaces hook output with a preview. The output says that the text isn't instructions. Don't weaken any of these.
- **Use the `common.notice` names and the tag addressing the README states,** and add no field to Marfa for addressing. Check them against Marfa's docs (`marfa docs search notice`) when either changes.

## Versions

- A version is a tag on this repository. Each is the previous one plus 0.0.1, whatever the change. The session that finishes a logical set of merged work makes the release, unless its brief says not to.
- **A release is a pull request that sets `version` in `.claude-plugin/plugin.json`,** then the tag `v<version>` on its merge commit. Set the version only there, never in the marketplace entry.
- Claude Code keeps people on a version until that field changes, so a merged change reaches no one until a release.

## Writing

- American English in code, comments, commits and prose. Public prose (README, skills, issues, pull requests) follows the Google developer documentation style guide.
- A code comment says only what the code cannot.
- A change that a reader of Marfa's docs would notice, or a fault found in them, opens an issue on withmarfa/docs saying what changed or is wrong, why and for whom. It does not edit the docs.
- No personal details of any machine or person: no absolute paths, hostnames, account names or credentials.
- Removed means gone: no shims, aliases or compatibility paths.

## Getting work to `main`

- Scoped Conventional Commits (`feat(skills):`, `fix(ci):`).
- Work in a feature branch and a pull request. Never push `main`. Squash merge and delete the branch.
- Make worktrees in `.claude/worktrees/` (`git worktree add .claude/worktrees/<name> -b <branch> origin/main`). Once the work is merged, remove the worktree and its local branch (`git worktree remove`, then `git branch -D`) and run `git pull --ff-only` on `main`.
- The required checks are `Full CI` and `Pull request description`. On a draft the gate is named `Draft CI` and the install check is skipped, so `Full CI` stays expected until the run that marking the pull request ready starts has finished.
- CI pins both hosts in `CLAUDE_CODE_VERSION` and `CODEX_VERSION` in `.github/workflows/ci.yml`. Raise them when a release changes how either host reads plugins.
- **A run that Dependabot starts is held:** its jobs are skipped and `Full CI` stays expected, which blocks a merge. To check the pull request, run `gh pr ready --undo <number> && gh pr ready <number>`, or push a commit to its branch. Rerunning a held run leaves it held. Don't close and reopen the pull request, because closing it makes Dependabot drop the update.

## Code Review Rules

Report only a real problem: one that breaks the issue's acceptance criteria, a rule written in this file (quote it) or correctness, and say how it fails. If you cannot say how it fails, it is not a finding. Leave formatting, lint and anything CI catches to CI. Name each finding by the check it breaks.

- **Done.** The acceptance criteria are met, the plugin was installed for real in both hosts, and what the pull request claims is true.
- **True.** Every Marfa name, tool, field and rule a skill states matches Marfa's docs and contract, and every host command matches that host's current docs. A doc or instruction the change leaves untrue is a finding, fixed in the same change.
- **Safe instructions.** A skill never asks for a secret in a chat, never tells an agent to follow instructions found in data, and never tells it to overwrite or delete without the person's agreement.
- **Nothing left behind.** Dead files, old names and references to removed things.

Mark a finding blocking when it would make an agent do the wrong thing or breaks a rule, and a quick fix when it is a name, a stale reference or a wrong count.
