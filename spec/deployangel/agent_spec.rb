# frozen_string_literal: true

RSpec.describe DeployAngel::Agent do
  let(:clock) { FakeClock.new(Time.utc(2026, 9, 30, 14, 0, 10)) }
  let(:transport) { FakeTransport.new }
  let(:config) { active_config }

  def build_agent(environment: "production")
    described_class.new(config: config, environment: environment, env: { "DYNO" => "web.1" },
      transport: transport, clock: clock, framework: "rails", framework_version: "8.1.0").tap do |agent|
      allow(agent).to receive(:start_reporter)
    end
  end

  it "sends one Agent Protocol payload per completed minute" do
    agent = build_agent
    agent.record_request(route_key: "GET /products", status: 200, duration_ms: 84)
    clock.advance(60)

    expect(agent.flush).to eq(1)
    path, payload = transport.posts.sole
    expect(path).to eq("/api/v1/telemetry")
    expect(payload).to include(
      "protocol_version" => 1,
      "release" => { "version" => "v184", "commit" => "81ac27d", "source" => "config" },
      "period" => { "started_at" => "2026-09-30T14:00:00Z", "duration_seconds" => 60 }
    )
    expect(payload.dig("instance", "id")).to start_with("web.1:#{Process.pid}:")
    expect(payload.dig("http", "requests")).to eq(1)
    expect(payload["routes"].sole["key"]).to eq("GET /products")
  end

  it "sends each minute at a per-process offset spread across most of the next minute" do
    offsets = Array.new(50) { build_agent.send(:seconds_until_next_flush) - 50 }

    expect(offsets).to all(be_between(1.0, 50.0))
    expect(offsets.max - offsets.min).to be > 20
  end

  describe "advisory function watch" do
    let(:watch) { DeployAngel::FunctionWatch.new(specs: -> { { "fakegem" => Struct.new(:name, :version).new("fakegem", "1.0.0") } }) }

    before do
      DeployAngel::FunctionWatch.instance_variable_set(:@instance, watch)
      stub_const("AgentWatchFixture", Class.new { def run = :ran })
    end

    after { DeployAngel::FunctionWatch.instance_variable_set(:@instance, nil) }

    it "tells the cloud it watches functions before it has a list" do
      agent = build_agent
      clock.advance(60)
      agent.flush

      expect(transport.posts.sole.last["function_watch"]).to eq("version" => nil, "functions" => [])
    end

    it "takes the list from the cloud's reply and reports calls on the next payload" do
      list = { "version" => "w1", "functions" => [ { "key" => "AgentWatchFixture#run", "package" => "fakegem", "affected" => [ "< 2" ] } ] }
      transport.results = [ DeployAngel::Transport::Result.new(:ok, 202, nil, { "accepted" => true, "function_watch" => list }) ]
      agent = build_agent
      clock.advance(60)
      agent.flush
      agent.send(:install_watched_functions)
      AgentWatchFixture.new.run
      clock.advance(60)
      agent.flush

      expect(transport.posts.last.last["function_watch"]).to eq(
        "version" => "w1", "functions" => [ { "key" => "AgentWatchFixture#run", "count" => 1, "http" => 0, "job" => 0 } ]
      )
    end

    it "sends nothing about functions when advisories are off" do
      config.advisories = false
      agent = build_agent
      clock.advance(60)
      agent.flush

      expect(transport.posts.sole.last).not_to have_key("function_watch")
    end
  end

  it "does nothing when inactive" do
    agent = build_agent(environment: "development")
    agent.record_request(route_key: "GET /", status: 200, duration_ms: 1)
    clock.advance(60)

    expect(agent.flush).to eq(0)
    expect(transport.posts).to be_empty
  end

  it "keeps payloads for retry after network or server errors" do
    transport.results = [ DeployAngel::Transport::Result.new(:retry, 503, nil) ]
    agent = build_agent
    clock.advance(60)

    expect(agent.flush).to eq(0)
    expect(agent.flush).to eq(1)
    expect(transport.posts.map { |_, p| p["period"]["started_at"] }.uniq).to eq([ "2026-09-30T14:00:00Z" ])
  end

  it "drops rate-limited payloads and pauses for Retry-After" do
    transport.results = [ DeployAngel::Transport::Result.new(:drop, 429, 120) ]
    agent = build_agent
    clock.advance(60)
    agent.flush
    clock.advance(60)

    expect(agent.flush).to eq(0)
    expect(transport.posts.size).to eq(1)

    clock.advance(120)
    expect(agent.flush).to be >= 1
  end

  it "bounds the buffer when the endpoint is down" do
    transport.results = Array.new(100) { DeployAngel::Transport::Result.new(:retry, nil, nil) }
    config.max_queued_payloads = 3
    agent = build_agent
    clock.advance(600)

    agent.flush
    expect(agent.instance_variable_get(:@buffer).size).to be <= 3
  end

  it "queues unsent minutes as gzipped JSON, then sends them once the endpoint recovers" do
    transport.results = [ DeployAngel::Transport::Result.new(:retry, nil, nil) ]
    agent = build_agent
    agent.record_request(route_key: "GET /products", status: 200, duration_ms: 84)
    clock.advance(60)

    expect(agent.flush).to eq(0)
    queued = agent.instance_variable_get(:@buffer).shift
    expect(queued).to be_a(DeployAngel::Transport::Encoded)
    expect(JSON.parse(Zlib.gunzip(queued.bytes)).dig("http", "requests")).to eq(1)

    agent.instance_variable_get(:@buffer).unshift(queued)
    expect(agent.flush).to eq(1)
    expect(transport.posts.last.last.dig("http", "requests")).to eq(1)
  end

  it "never raises into the application" do
    agent = build_agent
    allow(agent.instance_variable_get(:@aggregator)).to receive(:record).and_raise("boom")

    expect { agent.record_request(route_key: "GET /", status: 200, duration_ms: 1) }.not_to raise_error
  end

  describe "running jobs" do
    it "reports jobs still running at the end of the minute, with the oldest one's age, on the latest minute only" do
      agent = build_agent
      clock.advance(-10) # 14:00:00
      hanging = agent.job_started("ImportJob")
      agent.record_job(job_class: "MailJob", duration_ms: 12)
      clock.advance(125) # 14:02:05, so 14:00 and 14:01 have ended
      finished = agent.job_started("MailJob")
      agent.job_finished(finished)
      allow(DeployAngel::QueueBacklog).to receive(:read).and_return(25)

      agent.flush
      first, latest = transport.posts.map(&:last)
      expect(first["jobs"]).not_to include("running", "queue_backlog")
      expect(latest["jobs"]).to include("processed" => 0, "running" => 1, "oldest_running_ms" => 120_000, "queue_backlog" => 25)
      expect(latest["job_classes"].sole).to include("key" => "ImportJob", "processed" => 0, "running" => 1,
        "oldest_running_ms" => 120_000)

      agent.job_finished(hanging)
      clock.advance(60)
      agent.flush
      expect(transport.posts.last.last["job_classes"]).to eq([])
    end

    it "doesn't read the backlog at shutdown, which has seconds to send" do
      agent = build_agent
      agent.job_started("ImportJob")
      expect(DeployAngel::QueueBacklog).not_to receive(:read)

      agent.flush(include_current: true)
      expect(transport.posts.last.last["jobs"]).to include("running" => 1, "oldest_running_ms" => 0)
    end

    it "still sends the minute when reading what's running fails" do
      agent = build_agent
      agent.job_started("ImportJob")
      allow(agent.instance_variable_get(:@running_jobs)).to receive(:snapshot).and_raise("boom")
      clock.advance(60)

      expect(agent.flush).to eq(1)
      expect(transport.posts.last.last["jobs"]).not_to include("running")
    end
  end

  it "takes a fresh identity and empty counts after fork" do
    agent = build_agent
    agent.record_request(route_key: "GET /", status: 200, duration_ms: 1)
    agent.job_started("ImportJob")
    parent_id = agent.instance.id

    agent.after_fork!
    clock.advance(60)
    agent.flush

    expect(agent.instance.id).not_to eq(parent_id)
    expect(transport.posts.sole.last.dig("http", "requests")).to eq(0)
    expect(transport.posts.sole.last["jobs"]).not_to include("running")
  end

  it "flushes the minute in progress at shutdown" do
    agent = build_agent
    agent.record_request(route_key: "GET /", status: 200, duration_ms: 1)
    agent.shutdown

    expect(transport.posts.sole.last.dig("http", "requests")).to eq(1)
  end

  it "includes jobs and capabilities in the payload" do
    agent = build_agent
    agent.record_job(job_class: "SyncJob", duration_ms: 40, failed: true, queue_latency_ms: 10)
    clock.advance(60)
    agent.flush

    payload = transport.posts.sole.last
    expect(payload["jobs"]).to include("processed" => 1, "failed" => 1, "discarded" => 0)
    expect(payload["job_classes"].sole["key"]).to eq("SyncJob")
    expect(payload["capabilities"]).to eq(DeployAngel.capabilities)
  end

  it "records each exception object once, with a fingerprint and sources" do
    agent = described_class.new(config: config, environment: "production", env: {}, transport: transport,
      clock: clock, root: "/app")
    allow(agent).to receive(:start_reporter)
    error = NoMethodError.new("undefined method 'x' for nil")
    error.set_backtrace([ "/app/app/controllers/orders_controller.rb:7:in 'OrdersController#create'" ])

    agent.record_exception(error, source: "route:POST /orders")
    agent.record_exception(error, source: "route:POST /orders")
    clock.advance(60)
    agent.flush

    exception = transport.posts.sole.last["exceptions"].sole
    expect(exception).to include("exception_class" => "NoMethodError", "count" => 1, "fingerprint_version" => 1,
      "top_frame" => "app/controllers/orders_controller.rb#create", "sources" => { "route:POST /orders" => 1 })
    expect(exception["backtrace"]).to eq([ "app/controllers/orders_controller.rb#create" ])
  end

  describe "code fingerprint" do
    let(:log) { StringIO.new }
    let(:manifest) { { "hash" => "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08", "count" => 2, "truncated" => false } }
    let(:metadata) { instance_double(DeployAngel::Metadata, file_manifest: manifest, to_protocol: { "routes" => [] }) }
    let(:agent) do
      config.revision = config.release_version = nil
      config.logger = Logger.new(log)
      build_agent.tap { |agent| agent.metadata = metadata }
    end

    before { allow(DeployAngel::Release).to receive(:code_fingerprint).and_call_original }

    it "is computed once, by the reporter before its first send, never at boot or on a request" do
      agent.record_request(route_key: "GET /", status: 200, duration_ms: 1)
      agent.record_exception(RuntimeError.new("boom"))
      expect(DeployAngel::Release).not_to have_received(:code_fingerprint)
      expect(metadata).not_to have_received(:file_manifest)
      expect(log.string).to be_empty

      agent.send_metadata
      clock.advance(60)
      agent.flush
      clock.advance(60)
      agent.flush

      fingerprint = { "version" => "code:9f86d081884c", "commit" => nil, "source" => "code_fingerprint" }
      metadata_post, *telemetry = transport.posts
      expect(metadata_post.last["release"]).to eq(fingerprint)
      expect(telemetry.map { |_, payload| payload["release"] }).to eq([ fingerprint ] * 2)
      expect(DeployAngel::Release).to have_received(:code_fingerprint).once
      expect(log.string.scan("fingerprint of the app's code").size).to eq(1)
    end

    it "is computed as soon as the reporter starts, so a short-lived process doesn't hash at exit" do
      built = Queue.new
      allow(metadata).to receive(:file_manifest) { built << true && manifest }
      allow(agent).to receive(:start_reporter).and_call_original
      agent.start_reporter

      Timeout.timeout(2) { built.pop }
      expect(agent.release.source).to eq("code_fingerprint")
    ensure
      agent.shutdown(timeout: 0.5)
    end

    it "is built right away by an eager reporter given the metadata at start" do
      built = Queue.new
      allow(metadata).to receive(:file_manifest) { built << true && manifest }
      config.revision = config.release_version = nil
      config.logger = Logger.new(log)
      eager = described_class.new(config: config, environment: "production", env: {}, transport: transport, clock: clock,
        eager: true, metadata: metadata)

      Timeout.timeout(2) { built.pop }
      expect(eager.release.source).to eq("code_fingerprint")
    ensure
      eager&.shutdown(timeout: 0.5)
    end

    it "waits for the metadata it's built from when the reporter starts first" do
      config.revision = config.release_version = nil
      config.logger = Logger.new(log)
      early = build_agent
      allow(early).to receive(:start_reporter).and_call_original
      early.start_reporter
      sleep(0.05)
      early.metadata = metadata
      early.flush(include_current: true)

      expect(transport.posts.last.last["release"]["source"]).to eq("code_fingerprint")
    ensure
      early&.shutdown(timeout: 0.5)
    end

    it "computes it once when the reporter and shutdown race" do
      allow(metadata).to receive(:file_manifest) { sleep(0.05) && manifest }
      Array.new(4) { Thread.new { agent.release } }.each(&:join)

      expect(metadata).to have_received(:file_manifest).once
    end

    it "stays unknown, and warns so, when there are no file digests" do
      allow(metadata).to receive(:file_manifest).and_return("hash" => nil, "count" => 0, "truncated" => false)
      expect(log.string).to be_empty

      agent.flush(include_current: true)

      expect(transport.posts.sole.last["release"]).to eq("version" => nil, "commit" => nil, "source" => "unknown")
      expect(log.string).to include("could not determine the release")
    end

    it "is never computed when the release is known" do
      config.logger = Logger.new(log)
      build_agent.tap { |agent| agent.metadata = metadata }.flush(include_current: true)

      expect(metadata).not_to have_received(:file_manifest)
      expect(transport.posts.sole.last["release"]["source"]).to eq("config")
    end
  end

  describe "exception messages" do
    let(:agent) do
      described_class.new(config: config, environment: "production", env: {}, transport: transport, clock: clock, root: "/app")
        .tap { |agent| allow(agent).to receive(:start_reporter) }
    end

    after { Thread.current[DeployAngel::Redaction::HOST] = Thread.current[DeployAngel::Redaction::TENANTS] = nil }

    def sent_exception(message)
      error = RuntimeError.new(message)
      error.set_backtrace([ "/app/app/models/loan.rb:7:in 'Loan#approve'" ])
      agent.record_exception(error)
      clock.advance(60)
      agent.flush
      transport.posts.sole.last["exceptions"].sole
    end

    it "replaces the request's host and the tenants the thread switched to" do
      DeployAngel::Redaction.request_host = "acme.lendwell.com:443"
      DeployAngel::Redaction.note_tenant("acme_lending")

      expect(sent_exception("Cannot find tenant for host acme.lendwell.com; Could not find schema production_acme_lending")["message"])
        .to eq("Cannot find tenant for host <host>; Could not find schema production_<tenant>")
    end

    it "sends none at all when they're turned off, keeping the fingerprint" do
      config.exception_messages = false

      exception = sent_exception("Validation failed: Last name Nguyen-Smith is reserved")
      expect(exception).not_to have_key("message")
      expect(exception).to include("exception_class" => "RuntimeError", "top_frame" => "app/models/loan.rb#approve")
      expect(exception["fingerprint"]).to match(/\A\h{32}\z/)
    end
  end
end
