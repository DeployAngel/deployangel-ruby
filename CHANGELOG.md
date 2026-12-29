# Changelog

## 0.1.46 (2026-12-29)

- Security advisories: the agent lists the gems the app has loaded, with
  their versions, in its application metadata, and watches the functions
  DeployAngel names for advisories that affect them. A watched function is
  wrapped with `Module#prepend` only when its gem is loaded at an affected
  version and its class has loaded, and each payload counts its calls, split
  into requests and jobs. DeployAngel shows which advisories' code runs in
  production on the app's Advisories tab and in the weekly report. Turn both
  off with `DEPLOYANGEL_ADVISORIES=false` (servers from 2026-12-29).

## 0.1.45 (2026-11-14)

- `deployangel context` says what each clearance outlook means once, after the
  routes and jobs, rather than under every one, and names the new `scheduled`
  outlook: a declared job whose next run is handed to watching after a
  release clears, so there's nothing to exercise (servers from 2026-11-14).

## 0.1.44 (2026-11-14)

- `deployangel context <files>` and the MCP server's `get_production_context`
  say what production does with code before you change it: the routes and
  jobs the files serve, how often production ran them in the last week and
  how many failed, whether a release's clearance would cover a change to them
  at this time of day, their schedules and critical flows, and failed
  releases and late regressions on them in the last 90 days. Files it can't
  map are listed as unmapped, never as unused. The MCP server's instructions,
  and the block `deployangel install agents` writes, tell coding agents to
  call it before changing code that serves requests or runs as a job
  (servers from 2026-11-14).

## 0.1.43 (2026-11-05)

- The MCP server's instructions, and the block `deployangel install agents`
  writes, say a failing `p95_latency` finding with an `accept_url` may be an
  intended slowdown, such as a page that now does more work: as with a volume
  or checkpoint drop, a coding agent hands the link to a person with its
  evidence, never accepts it (servers from 2026-11-05).

## 0.1.42 (2026-11-05)

- `deployangel verify` marks a late regression that someone dismissed as a
  false alarm, with who and why (servers from 2026-11-05), and the MCP
  server's `list_late_regressions` says that one with `dismissed` set needs
  no action. Only a person can dismiss one, on the release page.

## 0.1.41 (2026-11-04)

- The agent keeps an hour of unsent minutes (60 payloads, up from 10) when
  DeployAngel can't be reached, so an outage of up to an hour loses no
  telemetry. A minute that is lost leaves a gap DeployAngel has to learn
  the app's normal traffic around. Kept gzipped, a full hour adds under
  1 MB at worst (`rake bench`). `config.max_queued_payloads` still sets it.

## 0.1.40 (2026-11-04)

- Rails apps get two checkpoints with nothing to add: `rails.mail.delivered`,
  counted from Action Mailer's deliveries, and `rails.storage.stored`, from
  Active Storage's uploads. A release after which mail or uploads quietly
  stop fails for it, the way a checkpoint the app records would. Counts
  only: never a recipient, a filename, or a key. Off with
  `config.derived_checkpoints = false` or
  `DEPLOYANGEL_DERIVED_CHECKPOINTS=false`.

## 0.1.39 (2026-11-04)

- `deployangel doctor` warns when the project's AGENTS.md or CLAUDE.md has
  an older copy of the block `deployangel install agents` writes, and
  `deployangel status` says so on stderr at the start of a session, where
  a coding agent reads it. Running `deployangel install agents` updates
  it. Hand-written instructions without the block's markers aren't
  checked.

## 0.1.38 (2026-11-04)

- `deployangel verify` shows a volume drop (servers from 2026-11-04) as
  what ran against what was expected (`0 requests, about 27 expected`),
  and lists findings a person accepted as an intended change, with who
  and why. A failing finding that could be intended gets the link where a
  person can accept it; the CLI and MCP server can't, so an agent never
  accepts its own failure.
- The MCP server's instructions, and the block `deployangel install
  agents` writes, tell agents to hand that link to the user with their
  evidence and never report the release as a success.

## 0.1.37 (2026-11-03)

- An exception raised entirely in gems, with no frame from the app's
  code, now sends its first library frames as its stack trace
  (`net-smtp/lib/net/smtp.rb#start`), normalized like the top frame, with
  no absolute paths or versions. Before, it sent none, so an error such as
  a mailer job's `Net::ReadTimeout` showed no trace.

## 0.1.36 (2026-11-01)

- `deployangel exercise --param id=42` fills path parameters (`:id`,
  `{id}`, `<int:id>`), so routes like `GET /apps/:app_id/deployments/:id`
  can be exercised. Skipped routes name the parameters they need.
- `deployangel exercise --header="Name: value"`, or
  `DEPLOYANGEL_EXERCISE_HEADERS` (one per line), sends headers with every
  request, such as a Bearer token or a test account's session cookie. The
  output names them but never shows their values, and they go only to the
  `--url` host.

## 0.1.35 (2026-11-01)

- `deployangel exercise` prints each route's status codes (`404 ×1`)
  instead of their class (`1 4xx`). When every page answers 404, 405, or
  410, as when `--url` is the app's marketing site rather than its own
  host, it says so, records nothing on the release, and exits 5.

## 0.1.34 (2026-11-01)

- `deployangel verify` prints a failed release's next steps: the last
  cleared release a rollback would go to, with the migrations it would
  cross, and where to look first. They come from the verdict document's new
  `next_steps` field, so servers before 2026-11-01 show none. The coding
  agent instructions mention them, and still say to ask before rolling back.

## 0.1.33 (2026-10-28)

- An exception whose message has bytes that aren't valid UTF-8, as a
  message can when it quotes a malformed request, is now recorded. The bad
  bytes become U+FFFD. Before, the agent dropped the exception with a
  warning (`Encoding::CompatibilityError`), though the request's 500 still
  counted.

## 0.1.32 (2026-10-21)

- `deployangel mcp` starts without an API token. Each tool then answers with
  how to set `DEPLOYANGEL_API_TOKEN` (or run `deployangel setup`), instead of
  the server failing to start, which many coding agents only report as
  "failed to start".

## 0.1.31 (2026-10-21)

- The instructions `deployangel install agents` writes to `AGENTS.md` now tell
  coding agents to check recent releases and late regressions at the start
  of a session, and to read `fix_check` in the verdict after deploying a fix
  for a failed release. Run it again to update them.

## 0.1.30 (2026-10-16)

- Hanami 2.2 or later: `require "deployangel/hanami"` and
  `DeployAngel::Hanami.install(self)` in the app's class. Requests are
  recorded by the route pattern they matched, scopes' and slices' prefixes
  included, through a router resolver that builds on any the app configured;
  exceptions Hanami renders as error pages count as unhandled, and the 404
  Hanami raises for an unknown path counts as a 404. The agent starts when
  the app boots. The metadata lists each route with its action class and the
  paths of its action, view, and template files, and digests Hanami's layout
  (`app/`, `slices/`, `config/`, `lib/`).
- Sinatra 3.0 or later: `require "deployangel/sinatra"` and
  `register DeployAngel::Sinatra`, in modular and classic apps. Requests are
  recorded by the route Sinatra ran, with the app's mount point; exceptions
  Sinatra renders as error pages count as unhandled. The metadata lists
  each route with the file it's defined in.
- The Rack base middleware asks an adapter what status a raised exception
  will be rendered as (`raised_status`); only a 5xx counts as unhandled.
  Rails keeps 500. It also records a request once when it passes through
  more than one DeployAngel middleware (nested Sinatra apps, or a Sinatra
  app mounted in Rails).

## 0.1.29 (2026-10-16)

- Reports stuck work, so DeployAngel can fail a release in which a job hangs
  or the queue keeps growing while every job still succeeds. Each minute's
  payload says how many jobs are still running and how long the oldest of
  each class has been running (ActiveJob on any adapter, and native Sidekiq
  jobs). Sidekiq and Solid Queue worker processes also read the queue backlog,
  the jobs ready to run and waiting, once a minute from the reporter thread:
  one pipelined Redis call for Sidekiq, one `COUNT` of
  `solid_queue_ready_executions` for Solid Queue. Web processes don't read
  it. Needs a DeployAngel cloud that understands the new fields; older ones
  ignore them.

## 0.1.28 (2026-10-12)

- Clearer setup for coding agents, from a first-day rehearsal: `setup` says
  the running app reads its token only from `DEPLOYANGEL_TOKEN` and points to
  the per-host steps instead of printing Fly and Heroku examples; `install
  agents` says the saved token is used here once `setup` has run; `doctor`'s
  fix for an agent that hasn't reported says how to pass a saved app token;
  and the help says `release` defaults to the current commit and when
  `--format` defaults to json.

## 0.1.27 (2026-10-12)

- The MCP server's instructions, and the ones `deployangel install agents`
  writes, tell coding agents that a medium-confidence clearance is a full
  clearance and to report warnings as "watching closely" with the verdict's
  new `watching_closely` list, rather than calling a release "suspicious" or
  its confidence "only medium".

## 0.1.26 (2026-10-11)

- `deployangel setup --code=CODE` redeems a one-time code from "Set up with
  your coding agent" and saves the app's token and a "CI deploys" token to
  `.deployangel/credentials.json` (readable only by you, kept out of git),
  without printing either, so tokens stay out of coding agents' chats. The
  command and MCP server use the saved token when `DEPLOYANGEL_API_TOKEN`
  isn't set. `deployangel token app|api` prints a saved token for piping into
  a host's or CI's secrets.

## 0.1.25 (2026-10-10)

- `verify` prints what a clearance doesn't cover right under it: app-wide
  signals without enough data, critical flows and changed items not run
  since the deploy, and latency that rose but stayed within limits (from
  the verdict document's new `clearance.scope`). The coding-agent
  instructions `install agents` writes now say to report it too.

## 0.1.24 (2026-10-10)

- `deployangel doctor` checks the setup: the agent in the bundle, the
  schedules in this checkout's files, and how production will know the
  release; then, with a token, what DeployAngel has seen (processes
  reporting and their releases, what the agent reported, and setup
  problems with fixes). Only errors fail it. Run where the app runs, it
  uses the agent's `DEPLOYANGEL_TOKEN` and shows the release that process
  reports. Needs a DeployAngel server with `GET /api/v1/setup`.

## 0.1.23 (2026-10-09)

- GoodJob's cron (`config.good_job.cron`, or `GOOD_JOB_CRON`) is read from
  the processes that run it, so its jobs are expected on schedule. Entries
  whose schedule or class is a lambda, or that are off by default, are
  left out; schedules without a zone are read in the server's.

## 0.1.22 (2026-10-09)

- Work scheduled outside the app's own scheduler is watched too.
  `config.recurring_jobs` declares it by the name it runs under (a job
  class, `"rake <task>"`, or a `DeployAngel.task` name) with a cron line
  or Fugit's words, for cron, Heroku Scheduler, or a Kubernetes CronJob.
- `DeployAngel.task("name") { ... }` records plain code that a scheduler
  starts as a run of that name, with its duration and whether it raised.
- Rake tasks a schedule names are recorded with no code change, when the
  task loads the app (`:environment`).
- The whenever gem's `config/schedule.rb` is read with whenever's own
  parser, when whenever is in the bundle: rake tasks and runners that
  perform a job class are expected on schedule, in the server's zone.

## 0.1.21 (2026-10-09)

- `deployangel exercise` stops requesting a page after its first 404, 405,
  or 410, since a route table can list pages an app doesn't serve, and sends
  that page's share to the pages that answered.

## 0.1.20 (2026-10-09)

- `deployangel exercise --url=<production URL>` sends a release's exercise
  plan's read-only requests (GET routes without path parameters, at most
  200, about 5 a second) so a quiet release can clear sooner, then records
  what it sent on the release, which lists it as exercised from your side.
  It skips and names routes that change data or need a path parameter.
  `--dry-run` shows what it would send.
- The agent instructions `deployangel install agents` writes now tell the
  agent to run `deployangel exercise` when a release isn't cleared yet.

## 0.1.19 (2026-10-09)

- `deployangel install agents` sets up Claude Code, Cursor, and Codex in a
  project: the MCP server in `.mcp.json`, `.cursor/mcp.json`, and
  `.codex/config.toml` (forwarding `DEPLOYANGEL_API_TOKEN`), and instructions
  to wait for a verdict after deploying in `AGENTS.md`, with a `CLAUDE.md`
  that imports it. It never replaces existing entries, and re-running it only
  updates its own instructions.

## 0.1.18 (2026-10-08)

- In Rails, the agent gets its file digests when it starts, so the reporter
  works out the code fingerprint right away rather than at its first send, a
  minute or two later. A file changed in between, as by an in-place
  `git pull`, no longer ends up in the fingerprint of code that isn't running.

## 0.1.17 (2026-10-08)

- The agent reports from every Rails environment but `development` and `test`,
  so a staging or preview app running with `RAILS_ENV=staging` works without
  `DEPLOYANGEL_ENABLED=true`. `config.environments`, when set, still limits it to
  the listed environments.

## 0.1.16 (2026-10-08)

- The agent finds the release in a git checkout when nothing earlier names
  it: the commit `HEAD` names, read from `.git` in the app root or up to 3
  directories above it (worktrees and submodules included), without running
  `git` (source `git_head`). It comes after a `REVISION` file and before ECS.
- When nothing else identifies the release, the agent reports a fingerprint
  of the app's code as the version (`code:` and 12 hex characters, source
  `code_fingerprint`): the hash of the file digests it already computes. It's
  worked out in the reporter thread as soon as it starts, never at boot or
  in a request, and needs file digests on. A warning suggests setting
  `DEPLOYANGEL_REVISION`: without a commit, DeployAngel shows which files
  changed but not the commits and pull requests.
- `deployangel install docker` adds `ARG GIT_SHA` and
  `ENV DEPLOYANGEL_REVISION=$GIT_SHA` at the end of the Dockerfile's last
  stage, before its `CMD`, and says which `--build-arg` to pass. It never
  edits CI workflows.

## 0.1.15 (2026-10-06)

- Checkpoints report whether they were recorded in an HTTP request or a job
  (`http` and `job` counts on each checkpoint), so DeployAngel compares a
  checkpoint recorded in jobs against job traffic rather than requests. A job
  performed inline during a request counts as a job. Needs a DeployAngel
  server that reads the new fields; older servers ignore them.

## 0.1.14 (2026-10-06)

- `deployangel plan` separates what clearance waits on ("Needed to clear")
  from changed and rarely used paths that are only worth running, and
  `deployangel verify` and the GitHub Actions job summary list only what's
  needed. The MCP tool `get_exercise_plan` describes the server's new
  `needed` flag on each item.

## 0.1.13 (2026-10-06)

- The MCP tools `list_deployments` and `list_late_regressions` return their
  lists inside an object (`{"deployments": [...]}`, `{"late_regressions":
  [...]}`). MCP requires a tool's structured content to be an object, so
  clients such as Claude Code rejected the bare lists before the agent saw
  them.

## 0.1.12 (2026-10-06)

- `deployangel plan` and the MCP tool `get_exercise_plan` say what stands
  between a release and clearance, and what to exercise against production
  so it clears sooner. Routes that change data are marked. `deployangel
  verify` and the GitHub Actions job summary list the first items when a
  release isn't cleared yet. Needs a DeployAngel server that returns
  exercise plans; older ones get a note instead.

## 0.1.11 (2026-10-05)

- Heroku: the commit comes from `HEROKU_BUILD_COMMIT`
  (`heroku labs:enable runtime-dyno-build-metadata`) when it's set, and from
  `HEROKU_SLUG_COMMIT`, which Heroku has deprecated, otherwise.
- In GitHub Actions, `deployangel verify` and `status` also add the verdict,
  its failing and warning findings, new exceptions, and a dashboard link to
  the job's summary page (`GITHUB_STEP_SUMMARY`). Output and exit codes are
  unchanged.

## 0.1.10 (2026-10-04)

- `config.exception_messages = false` (or `DEPLOYANGEL_EXCEPTION_MESSAGES=false`)
  sends exceptions with their class, fingerprint, and application frames, and
  no message. Grouping and verdicts work the same.
- The request's host is replaced with `<host>` in exception messages, and with
  ros-apartment, so are the tenants the request or job switched to
  (`<tenant>`), including one that turned out not to exist. The default tenant
  is left alone.
- ECS, including Fargate: the release comes from the container's image, read
  once at boot from `ECS_CONTAINER_METADATA_URI_V4`. A tag that's a commit is
  the commit, another tag is the version, and a moving tag such as `latest` uses
  the image digest. `DEPLOYANGEL_REVISION` and a `REVISION` file still win.

## 0.1.9 (2026-10-04)

- A 4xx response to a request no route matched, such as a bot probing
  `/wp-admin` or `.env`, or middleware turning a request away before
  routing, is still recorded under `GET unmatched` but no longer counts in
  the app's request count, status counts, or latency. It made apps look
  busier than their real pages, and fast 404s diluted their latency. An
  unrouted 5xx still counts.

## 0.1.8 (2026-10-04)

- Health checks served by a lambda or a mounted Rack app at a conventional
  path (`/up`, `/health`, `/healthz`, `/healthcheck`, `/health_check`,
  `/livez`, `/readyz`, `/statusz`, `/ping`) are left out, like the health-check
  gems'. A controller at one of these paths is still recorded, since it may be
  a real page.
- `config.sidekiq_cron_schedule_file` reads sidekiq-cron jobs from the file an
  app loads them from itself, such as `config/sidekiq_schedule.yml.erb` passed
  to `Sidekiq::Cron::Job.load_from_hash!`. ERB is rendered, as in the default
  file.

## 0.1.7 (2026-10-04)

- Health checks from OkComputer, health_check, and rails-healthcheck are left
  out like Rails' own, wherever they're mounted.
- `config.ignored_routes` leaves out other routes, such as a health check
  served by your own controller: `[ "GET /healthz" ]`. HEAD requests to a
  listed GET route are left out too, and listed routes aren't sent in the
  route table, so DeployAngel never expects them to run.

## 0.1.6 (2026-10-04)

- Requests to Rails' health check (`rails/health#show`, at `/up` by default)
  are no longer recorded, wherever it's mounted. Load balancers and uptime
  monitors call it all the time and it always answers fast, so it made apps
  look busier and healthier than their real pages. DeployAngel already
  leaves out `/up` from older agents.

## 0.1.5 (2026-10-03)

- Declared recurring jobs from sidekiq-cron and sidekiq-scheduler, alongside
  Solid Queue's. sidekiq-cron jobs come from its schedule file
  (`config/schedule.yml` unless configured otherwise); sidekiq-scheduler jobs
  from the `:scheduler: :schedule:` section of Sidekiq's config file (the
  `-C` file in the Procfile's sidekiq command, else `config/sidekiq.yml`),
  with that environment's section applied. A repeating `every` or `interval`
  is sent as `every`. Both carry the process's local time zone, which the
  schedulers read a schedule in when it names none. Disabled jobs, jobs for
  other environments, and one-off `at` and `in` jobs are left out. Jobs that
  exist only in Redis aren't read.

## 0.1.4 (2026-10-03)

- A Solid Queue recurring task that runs a `command:` instead of a job class
  reports the job class it runs as (`runs_as`, `SolidQueue::RecurringJob`
  unless the app changes Solid Queue's default). DeployAngel can then expect
  it on schedule and show it by its name in `config/recurring.yml`, instead
  of guessing an interval from history and showing Solid Queue's wrapper.

## 0.1.3 (2026-10-02)

- Each process sends its minute of telemetry 1 to 50 seconds after the
  minute ends, chosen once per process, instead of within the first 10
  seconds. Apps' batches reach DeployAngel spread across the minute rather
  than all at once.

## 0.1.2 (2026-10-02)

- Unsent minutes wait in the buffer as gzipped JSON rather than Ruby objects.
  With every list at its cap, 10 minutes queued while DeployAngel was
  unreachable took about 20 MB; they now take well under 1 MB.
- `rake bench` measures the agent's overhead: time and allocations per
  request, memory with every list at its cap, and the file digest pass.

## 0.1.1 (2026-10-02)

- Declared Solid Queue schedules carry the time zone Solid Queue reads them
  in (`SolidQueue.time_zone`, which defaults to `config.time_zone`), so
  DeployAngel expects a job scheduled "at 4am every day" at the right hour.
  Without it, a release could fail for a recurring job that wasn't due yet
  when the app's time zone in the dashboard differed from the app's own.
- `deployangel verify` prints a missing recurring job as "didn't run" and
  when it was expected, instead of its interval as a percentage.
- The README describes registering deploys on every host before the Heroku
  add-on.

## 0.1.0 (2026-10-01)

- Release identity on Kamal (`KAMAL_VERSION`), Render (`RENDER_GIT_COMMIT`),
  Fly.io (the deploy's image tag), Railway (`RAILWAY_GIT_COMMIT_SHA`, or the
  deployment ID), Coolify (`SOURCE_COMMIT`), and Dokku (`GIT_REV`), with no
  configuration. Kamal versions with
  uncommitted changes report the version and the commit it starts with.
- `deployangel release` registers Kamal's release inside a Kamal hook, and
  `deployangel install kamal` adds a `post-deploy` hook that does it.

- HTTP request telemetry for Rails: request counts, 4xx/5xx status counts,
  unhandled exceptions, and mergeable latency histograms, per route.
- Release identity from configuration, Heroku dyno metadata, or a REVISION file.
- One payload per process per minute (heartbeats included), sent from a
  background thread; fails open, bounded buffering, fork-safe.
- Background jobs: attempts, failures, discards, duration, and queue latency
  per job class, for every ActiveJob adapter (Solid Queue, Sidekiq, GoodJob,
  ...) and for native Sidekiq jobs. Failures handled by `retry_on` and
  `discard_on` are counted exactly once.
- Exceptions: stable fingerprints (algorithm v1: class plus top application
  frame, with no line numbers, messages, or gem versions), sanitized messages,
  and application-only representative backtraces, tagged with the route or
  job class they came from. Handled `Rails.error` reports are included for
  context.
- Application metadata, once per process: route table, job classes, Solid
  Queue recurring schedules, critical flows, and file digests (paths and
  short hashes only; uploaded only when the cloud has not seen the manifest).
- Defaults to `https://api.deployangel.com`.
- `deployangel` CLI (`verify`, `status`, `release`, `check`, `exception`) with
  stable exit codes for coding agents and CI, and `deployangel mcp`, a stdio
  MCP server.
