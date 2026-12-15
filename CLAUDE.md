# CLAUDE.md

Guidance for AI coding agents working in this repository.

## What this is

**Typo of Theseus** — the Rails blogging engine originally released in 2005, carried
forward to **Rails 8.0.4 on Ruby 3.4**. It runs [tom.hastings.dev](https://tom.hastings.dev).
Version string is `6.1.0` (`lib/typo_version.rb`).

The history matters when you read the code. Roughly two-thirds of it was written against
Rails 2/3 conventions and then made to work under Rails 8; the rest is new. Expect to find
both, sometimes in the same file. Before you "clean up" something that looks archaic, check
whether it is load-bearing — the plugin systems in particular depend on metaprogramming
that a modern idiom would break.

`README.textile` is **stale** — it documents the Rails 3.0.10 / Ruby 1.9.2 install. Do not
follow it, and do not cite it as current. Same for `metrics/overview.md` and
`docs/CI_TEST_FIXES.md`, whose spec counts predate the current suite.

## Commands

```bash
bundle exec rspec                      # 844 examples · ~30s · must stay at 0 failures
bundle exec rspec spec/models          # narrow while iterating
RAILS_ENV=test bundle exec rake db:test:prepare   # after any schema change
rubocop _1.93.0_                       # lint — match the version CI pins, see "CI" below
bundle exec rails server               # dev server
bundle exec rails db:schema:load db:seed          # fresh dev database
```

Two environment traps on Arch-like setups:

- If `bundle install` fails with `Bundler::PermissionError`, bundler is targeting the
  system gem dir. Prefix commands with `GEM_HOME=~/.local/share/gem/ruby/3.4.0`.
- If boot dies on `Could not open library .../sassc/libsass.so`, the native extension built
  into `extensions/` but was not copied into `gems/sassc-2.4.0/lib/sassc/`. Copy it there.

A fresh `db:seed` leaves `Blog#configured?` false (it never sets `blog_name`), so every
page redirects to `/setup`. That is intentional — the setup wizard is the entry point — but
it means a seeded database is not immediately browsable. Set `blog_name` and `base_url` to
skip the wizard.

## Architecture

**Content is single-table inheritance.** `contents` holds `Content` → `Article`, `Page`.
`feedback` holds `Feedback` → `Comment`, `Trackback`. Article publication runs through a
hand-rolled state machine (`lib/stateful.rb`, `app/models/article/states.rb`) with states
`new → draft → publication_pending → just_published → published → just_withdrawn →
withdrawn`. The `just_*` states are transient: their `enter_hook` sets a flag and
immediately transitions onward. Setting `published` or `published_at` does not assign an
attribute — it asks the current state object what to do.

**Configuration lives in the database, not in Rails config.** `Blog` is a singleton row
whose ~60 settings are YAML-serialized into one column, declared with the `setting` macro
from `ConfigManager`. `User` and `Sidebar` use the same pattern. If you are looking for
where a behavior is switched on, look for a `setting` declaration in `app/models/blog.rb`
before you look in `config/`.

**Five extension systems**, all predating Rails engines. Adding to any of them is the
easy, well-trodden path; changing how they work is not.

| System | Lives in | Registers via |
|---|---|---|
| Text filters | `vendor/plugins/typo_textfilter_*` | `TextFilterPlugin.inherited` → `@@filter_map` |
| Sidebars | `vendor/plugins/*_sidebar` + `sidebars` table (STI) | `to_prepare` block in `config/initializers/sidebars.rb` |
| Themes | `themes/<name>/views` | `prepend_view_path` per request |
| Access control | `config/initializers/access_rules.rb` | `AccessControl.map` DSL |
| XML-RPC APIs | `app/apis/` | vendored `action_web_service` |

The text-filter pipeline is `macropre → markup → macropost → filters`. Markup is Kramdown
with the GFM parser. The access-control DSL is doing double duty: it defines both
authorization *and* the admin sidebar navigation, so adding an admin controller without a
`map.permission` or `project_module` entry leaves it unreachable and invisible.

The `_()` translation helper (`vendor/plugins/localization`) returns `html_safe` text, so
it escapes every argument that is not already safe. To substitute markup, pass a `link_to`
or a string you have marked `.html_safe` yourself; a plain string of HTML will show as text.
Before this, arguments went in raw, which made every caller passing user data an XSS.

`config/routes.rb` is 287 lines of mostly hand-written non-RESTful routes ending in a
catch-all `get '*from'`. Adding a route near the bottom may be shadowed; check placement.

## Landmines

Verified against the running application, not inferred:

1. **Observers are never registered.** `EmailNotifier` and `WebNotifier` are
   `ActiveRecord::Observer` subclasses, but nothing sets `config.active_record.observers`.
   They never fire. Article notifications work only because `Article` has a real
   `after_save :send_notifications`; comment notifications have no such hook.
2. **`Comment#interested_users` raises in production.** `app/models/comment.rb:23` calls
   `User.find_all_by_notify_on_comments(true)` — removed in Rails 4. It passes in specs
   only because `spec/spec_helper.rb` monkeypatches `find_all_by_*` back onto
   `ActiveRecord::Base`. Confirmed via `rails runner`: `NoMethodError`.
3. **`spec_helper.rb` masks production behavior.** It restores `find(:all)`, dynamic
   finders, `stub!`, `mock_model`, and Minitest assertions. Any test touching those paths
   proves less than it appears to. Prefer writing new specs against real Rails 8 APIs.
4. **`Content.find_by_published_at` is SQLite-only** — raw `strftime('%Y-%m', ...)` at
   `app/models/content.rb:140`. Breaks on PostgreSQL, which is the documented production
   database.
5. **Password hashing is global-salt SHA1** with no stretching (`app/models/user.rb`), and
   `login_from_basic_auth` runs on every request without rate limiting.
6. **The admin dashboard makes three blocking outbound HTTP calls** to dead hosts
   (`blog.typosphere.org`, a Google endpoint) on every load. Rescued, but you pay the
   connect timeout each time.
7. **Page caching is inert.** Every `caches_page` is commented out, yet `BlogSweeper` still
   observes eight models and still `rm -rf`s `public/cache`.
8. **The admin layout loads Prototype.js, then repairs it.** `_fixPrototypeJs()` in
   `app/views/layouts/administration.html.erb` patches `Array.from` and
   `Object.prototype` before Stimulus boots. This is the most fragile seam in the app —
   change admin JS load order carefully.

## CI

`.github/workflows/ci.yml` runs Lint, Tests, and Security Scan. RuboCop is **pinned** in the
workflow (`rubocop:1.93.0`, with `rubocop-rails`/`rubocop-rspec`); it is not in the Gemfile.
Run that same version locally. An unpinned install is what kept CI red before: each RuboCop
release adds cops, and new offenses appeared without any code change. Bump the pin
deliberately and fix the new offenses in the same change.

Do not run `rubocop -A` blindly. Autocorrect in 92097b4c added `frozen_string_literal`
(breaking string `<<` in the feedback filters) and "fixed" a `Naming/MemoizedInstanceVariableName`
offense by renaming the variable being assigned. Both shipped as production 500s.

The security job is green but cannot fail — see below.

## How the standard lands in this repo

The generated **Engineering principles** block below carries the practices themselves. What
follows is what that block cannot know: where each one has already bitten this codebase.
Read both.

**"Never trust a test you have never seen fail"** has a specific trap here. `spec_helper.rb`
monkeypatches removed Rails APIs back into existence, so a test can pass against production
code that raises — that is landmine 2, found by running it outside the test environment, not
by reading the green suite.

**"Configuration is not practice"** applies to your own CI right now. The security job runs
Brakeman and bundler-audit, but every step is suffixed `|| true`, so a finding can never
fail the build. That is scanning as notification, not as a gate.

**"Verify absence before you claim it"** is not hypothetical here either. `README.textile`,
`metrics/overview.md`, and `docs/CI_TEST_FIXES.md` all assert things that stopped being
true. Do not add to the pile — and do not trust them as sources.

**Reproduce before you report, and re-check what the fix restores.** Two defects in this
repo looked unreproducible on first attempt because `db:seed` recreated the data that had
just been destroyed. Seeded content masks destruction; test with content that exists only
in the database.

### Scoring this repo

Use the **practitioner** profile — a working codebase, not a course project, so Software
Quality (20), Design (15), Security (15), and Delivery (15) carry the weight. Scoring is
read-only, and the report belongs outside this repo so it never lands in `git status`.

One known census false negative: it reports `security: none detected` and the generated
block therefore lists "dependency scanning" as missing. Scanning **is** configured in
`.github/workflows/ci.yml:29-54`. The real defect is the `|| true` above, not absence.


<!-- BEGIN swebook-principles v1 — generated by repo-scorecard adopt-principles.py.
     Edit OUTSIDE this block; re-running the tool replaces everything between the
     markers. Delete both markers to take permanent ownership of the text. -->
## Engineering principles

Practices for all work in this repository, from *Software Engineering: Standing on the
Shoulders of Giants* (<https://www.swebook.org>). Section references point at the chapter
that explains the *why* — read it before arguing with a rule here.

**This project.** Ruby (263 files), JavaScript (72 files), CSS (36 files) · 72 test files ·
CI: GitHub Actions.
Not yet in place: dependency scanning, ADRs. The practices below still apply — treat the
gaps as backlog items, not as rules that do not count here.

### How to approach any change

1. **Know what you are building before you build it.** Restate the requirement as a
   testable statement. If you cannot say how you would check it, you do not yet have a
   requirement — you have a wish (Ch. 3).
2. **Make the smallest change that delivers the value.** Slice work so something works
   end-to-end early, then deepen it. A thin slice that runs beats a broad one that does
   not (Ch. 2; the walking skeleton, App. A).
3. **Leave the code better than you found it.** Fix the small thing you noticed on the way
   past — repository stewardship is a practice, not a cleanup sprint (§15.4).
4. **Do not add what was not asked for.** No speculative abstractions, no error handling
   for conditions that cannot occur, no refactoring bundled into a feature commit. Trust
   internal invariants; validate at system boundaries (Ch. 6).

### Requirements and acceptance criteria (Ch. 3–5)

- Write the need from the user's side before writing code:
  **As a `<role>`, I want `<capability>`, so that `<benefit>`** (Connextra form, §3.3).
- Every story carries **acceptance criteria** that a test can check. "Works correctly" is
  not a criterion; "returns 401 for an expired token" is.
- Apply **INVEST** — independent, negotiable, valuable, estimable, small, testable. A story
  failing *testable* or *small* gets split before work starts.
- For non-trivial user-facing behavior, model the flow as a **use case** with its main
  success scenario and the extensions that matter (Ch. 5). The extensions are usually where
  the defects live.
- Ask what must *not* happen. Threats and abuse cases are requirements too (§3.7).

### Behavior-driven development (Ch. 3, Ch. 10)

- Express acceptance criteria as **Given / When / Then** scenarios in the language of the
  domain, not the implementation. `Given an expired session` — never
  `Given the session_expiry column is in the past`.
- The scenario is the shared artifact: it is a requirement, a conversation, and an
  executable test at once. When a scenario and the code disagree, decide which is wrong —
  do not silently edit the scenario to match the code.
- Keep scenarios declarative. One behavior each; no UI mechanics, no test-data setup
  bleeding into the narrative.
- **Automate them.** A scenario nobody runs is documentation that will drift. Wire them
  into `bundle exec rspec` and let CI run them.

### Test-driven development (Ch. 10)

- **Red → green → refactor.** Write a failing test, *watch it fail*, make it pass with the
  simplest change that works, then refactor with the test as your safety net.
- **Never trust a test you have never seen fail.** After writing an assertion, break the
  code or invert the expectation once and confirm the test goes red. A test that has only
  ever been green is not yet evidence — it may be asserting nothing (§10.1.5).
- **Pick the oracle deliberately** — exact value, property, or cross-check against a
  trusted implementation. Most weak tests are weak because nobody chose how they would
  know the answer was right (§10.2).
- Test **behavior, not implementation**. A test that breaks on every refactor is testing
  the wrong thing.
- Cover the **failure paths**: empty input, boundary values, expired or malformed data,
  the dependency being down. Happy-path-only suites report high coverage and catch little.
- Work at more than one level — fast unit tests for logic, integration tests for the seams
  where components meet, a thin layer of end-to-end tests for the critical journeys.
- **Coverage measures execution, not verification.** Use it to find untested code, never as
  a target to hit (Ch. 12 on why targets corrupt metrics).
- Fix or delete flaky tests immediately. A suite people have learned to re-run is a suite
  that no longer gates anything.
- Bug fixes start with a **failing regression test** that reproduces the bug. Then fix it.

### Design and architecture (Ch. 6–7)

- Aim for **high cohesion, low coupling**. A module should do one thing; changing it should
  not require reading everything else.
- Watch file and function size as a proxy for cohesion. When one file starts attracting
  every change, that is the signal to extract, not a reason to scroll faster.
- Choose a known pattern deliberately and apply it consistently; a half-applied pattern is
  worse than none (Ch. 7).
- Record decisions that were expensive to make as **ADRs** in `docs/adr/` — context,
  decision, consequences. Future maintainers need the *why*, which the code cannot carry.
- Prefer changing structure incrementally behind working tests (**strangler fig**) over
  rewrites (§15.6).

### Version control (Ch. 8)

- **Small, focused commits.** One logical change each; never bundle a refactor with a
  feature.
- Write messages that answer "why", not "what" — the diff already says what. Use
  **Conventional Commits**: `feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:`.
- Branch per unit of work; open a pull request; get a review before merging to the main
  branch. Review is a defect-removal technique, not a formality (§9.2).
- **Never commit secrets.** No `.env`, no keys, no tokens, no `master.key`. Add them to
  `.gitignore` *before* the first commit — an ignore rule added later does not untrack a
  file that is already in history.
- Never rewrite shared history as a default team policy; when it is genuinely necessary
  (a leaked secret), tell everyone first.

### Static checking (Ch. 9)

- Run a **linter**, a **formatter**, and — where the language supports it — a **type
  checker**. Configure them once, commit the config, and let CI enforce them.
- Fix warnings or explicitly suppress them with a reason. A build with 400 warnings has no
  warnings.
- Static analysis catches whole classes of defect before a test runs, and it is the
  cheapest check you own (§9.4).
  For Ruby: RuboCop for style and Brakeman for Rails security analysis.

### Security (Ch. 11)

- **Secrets come from the environment**, never from source. Commit a `.env.example` with
  the key names and no values.
- Validate and sanitize at every trust boundary. Parameterize queries; never build SQL,
  shell commands, or file paths by string concatenation.
- **Pin dependencies with a lockfile** and keep them updated — enable Dependabot or
  Renovate. Most breaches arrive through a dependency, not your code (§11.5).
- Run dependency scanning (SCA) and static security analysis (SAST) in CI.
- Treat the OWASP Top 10 as a review checklist for anything handling untrusted input.
- Fail closed: on error, deny access rather than allowing it.

### Delivery (Ch. 14)

- **CI on every push**: build, lint, test. A check that cannot fail the build is a
  notification, not a gate — no `continue-on-error` on anything you rely on.
- Keep the main branch releasable. If it is broken, fixing it is the team's top priority.
- **Config from the environment**, one build artifact promoted across environments
  (twelve-factor). Never a separate build per environment.
- Make setup reproducible from a clean clone — a container, a lockfile, and a README that
  actually works. Test it by following your own instructions.
- Track the **DORA metrics** as a set of five: change lead time, deployment frequency,
  failed-deployment recovery time, change fail rate, and deployment rework rate. Speed and
  stability are read together or not at all.

### Metrics (Ch. 12)

- Measure to answer a **question**, not to fill a dashboard (Goal–Question–Metric).
- Any metric adopted as a target stops measuring what it measured. Watch trends; do not
  set quotas on coverage, velocity, or commit counts.
- Small samples lie. Two data points are not a trend.

### Maintenance and evolution (Ch. 15)

- Before changing code you do not understand, put a **characterization test** around the
  current behavior so you can tell a change from a break.
- Track technical debt explicitly — an issue with a cost and a trigger, not a `TODO` that
  will outlive the team.
- Keep documentation next to the thing it documents, and update it in the same commit.
  Docs that contradict the code are worse than no docs.

### Working with AI assistance (Ch. 13)

- **You own everything you merge.** Generated code gets the same review, tests, and static
  checks as hand-written code — no exceptions, no fast path.
- Generation moves effort to **verification**; it does not remove it. Budget the time you
  saved for reading the diff carefully.
- Ask for a failing test alongside any generated fix, and confirm it fails before the fix
  is applied.
- Be suspicious of confident code touching security, concurrency, money, or time zones —
  the places where plausible and correct diverge most.
- Keep this file current. It is the durable context that makes the next session useful;
  a stale `CLAUDE.md` actively misleads.

### Definition of done

A change is done when all of these hold — not when the code works on your machine:

- [ ] Acceptance criteria met and demonstrable
- [ ] Tests written, seen to fail, now passing — including a failure-path case
- [ ] Lint, format, and type checks clean
- [ ] No secrets, no debug output, no commented-out code
- [ ] Reviewed by someone who did not write it
- [ ] Docs and this file updated if behavior or setup changed
- [ ] CI green on the branch

> Score this repository against these practices at any time: see the `repo-scorecard`
> skill, or Appendix A §A.6 of the book.

<!-- END swebook-principles v1 -->
