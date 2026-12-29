# frozen_string_literal: true

RSpec.describe DeployAngel::FunctionWatch do
  FakeSpec = Struct.new(:name, :version)

  let(:specs) { { "fakegem" => FakeSpec.new("fakegem", Gem::Version.new("1.2.3")) } }
  let(:watch) { described_class.new(specs: -> { specs }) }

  before { described_class.instance_variable_set(:@instance, watch) }
  after { described_class.instance_variable_set(:@instance, nil) }

  def list(*functions, version: "v1")
    { "version" => version, "functions" => functions.map { |key| { "key" => key, "package" => "fakegem", "affected" => [ "< 2.0" ] } } }
  end

  def counts
    watch.drain.to_h { |entry| [ entry["key"], entry.values_at("count", "http", "job") ] }
  end

  before do
    stub_const("WatchFixture", Module.new)
    stub_const("WatchFixture::Parser", Class.new do
      def parse(input, limit = 10, *rest, strict: false, **options, &block)
        [ input, limit, rest, strict, options, block&.call ]
      end

      def explode
        raise ArgumentError, "bad input"
      end

      def self.build(value) = "built #{value}"

      private def secret = :secret
    end)
  end

  it "counts calls to a watched instance method and passes everything through" do
    watch.update(list("WatchFixture::Parser#parse"))
    watch.install_pending

    result = WatchFixture::Parser.new.parse("x", 3, :extra, strict: true, mode: :fast) { :block }

    expect(result).to eq([ "x", 3, [ :extra ], true, { mode: :fast }, :block ])
    expect(counts).to eq("WatchFixture::Parser#parse" => [ 1, 0, 0 ])
  end

  it "says whether each call happened during a request or a job" do
    watch.update(list("WatchFixture::Parser#parse"))
    watch.install_pending
    parser = WatchFixture::Parser.new

    previous = DeployAngel::ExecutionContext.enter(DeployAngel::ExecutionContext::HTTP)
    2.times { parser.parse("x") }
    DeployAngel::ExecutionContext.restore(previous)
    previous = DeployAngel::ExecutionContext.enter(DeployAngel::ExecutionContext::JOB)
    parser.parse("x")
    DeployAngel::ExecutionContext.restore(previous)
    parser.parse("x")

    expect(counts).to eq("WatchFixture::Parser#parse" => [ 4, 2, 1 ])
  end

  it "lets the method's exceptions through" do
    watch.update(list("WatchFixture::Parser#explode"))
    watch.install_pending

    expect { WatchFixture::Parser.new.explode }.to raise_error(ArgumentError, "bad input")
    expect(counts["WatchFixture::Parser#explode"]).to eq([ 1, 0, 0 ])
  end

  it "reports a watched function called zero times, and starts the counts over after each drain" do
    watch.update(list("WatchFixture::Parser#parse"))
    watch.install_pending
    WatchFixture::Parser.new.parse("x")

    expect(watch.drain).to eq([ { "key" => "WatchFixture::Parser#parse", "count" => 1, "http" => 0, "job" => 0 } ])
    expect(watch.drain).to eq([ { "key" => "WatchFixture::Parser#parse", "count" => 0, "http" => 0, "job" => 0 } ])
  end

  it "watches singleton methods" do
    watch.update(list("WatchFixture::Parser.build"))
    watch.install_pending

    expect(WatchFixture::Parser.build(1)).to eq("built 1")
    expect(counts["WatchFixture::Parser.build"]).to eq([ 1, 0, 0 ])
  end

  it "keeps a private method private" do
    watch.update(list("WatchFixture::Parser#secret"))
    watch.install_pending
    parser = WatchFixture::Parser.new

    expect { parser.secret }.to raise_error(NoMethodError)
    expect(parser.send(:secret)).to eq(:secret)
    expect(counts["WatchFixture::Parser#secret"]).to eq([ 1, 0, 0 ])
  end

  it "counts a module_function method once whichever way it's called" do
    stub_const("WatchFixture::Utils", Module.new do
      module_function

      def escape(value) = "escaped #{value}"
    end)
    includer = Class.new do
      include WatchFixture::Utils

      def run = escape("y")
    end
    watch.update(list("WatchFixture::Utils.escape"))
    watch.install_pending

    expect(WatchFixture::Utils.escape("x")).to eq("escaped x")
    expect(includer.new.run).to eq("escaped y")
    expect(counts["WatchFixture::Utils.escape"]).to eq([ 2, 0, 0 ])
  end

  it "counts an extend self method once whichever way it's called" do
    stub_const("WatchFixture::Helpers", Module.new do
      extend self

      def clean(value) = "clean #{value}"
    end)
    includer = Class.new do
      include WatchFixture::Helpers

      def run = clean("y")
    end
    watch.update(list("WatchFixture::Helpers.clean"))
    watch.install_pending

    expect(WatchFixture::Helpers.clean("x")).to eq("clean x")
    expect(includer.new.run).to eq("clean y")
    expect(counts["WatchFixture::Helpers.clean"]).to eq([ 2, 0, 0 ])
  end

  it "watches nothing when the gem isn't loaded or isn't at an affected version" do
    watch.update("version" => "v1", "functions" => [
      { "key" => "WatchFixture::Parser#parse", "package" => "fakegem", "affected" => [ ">= 1.0, < 1.2.3", ">= 2.0" ] },
      { "key" => "WatchFixture::Parser.build", "package" => "othergem", "affected" => [] }
    ])
    watch.install_pending
    WatchFixture::Parser.new.parse("x")

    expect(watch.drain).to be_empty
  end

  it "matches any of an advisory's affected ranges" do
    watch.update("version" => "v1", "functions" => [
      { "key" => "WatchFixture::Parser#parse", "package" => "fakegem", "affected" => [ ">= 2.0, < 2.1", ">= 1.2.0, < 1.2.4" ] }
    ])
    watch.install_pending

    expect(counts.keys).to eq([ "WatchFixture::Parser#parse" ])
  end

  it "waits for a class that isn't loaded yet, without loading it" do
    WatchFixture.autoload(:Later, "/nonexistent/watch_fixture_later")
    watch.update(list("WatchFixture::Later#run", "WatchFixture::Missing#run"))

    expect { watch.install_pending }.not_to raise_error
    expect(watch.drain).to be_empty

    stub_const("WatchFixture::Missing", Class.new { def run = :ran })
    watch.install_pending
    WatchFixture::Missing.new.run

    expect(counts).to eq("WatchFixture::Missing#run" => [ 1, 0, 0 ])
  end

  it "skips a method the class doesn't define, and keys it can't wrap" do
    watch.update(list("WatchFixture::Parser#nope", "WatchFixture::Parser#value=", "WatchFixture::Parser#[]",
      "Kernel.system; exit", "lowercase#run"))
    watch.install_pending

    expect(watch.drain).to be_empty
  end

  it "ignores a list it already has, and a malformed one" do
    expect(watch.update(list("WatchFixture::Parser#parse"))).to be(true)
    expect(watch.update(list("WatchFixture::Parser#parse"))).to be(false)
    expect(watch.update("functions" => [])).to be(false)
    expect(watch.update("nope")).to be(false)
    expect(watch.version).to eq("v1")
  end

  it "stops counting a function the new list drops, and wraps it only once if it comes back" do
    watch.update(list("WatchFixture::Parser#parse"))
    watch.install_pending
    watch.update(list(version: "v2"))
    WatchFixture::Parser.new.parse("x")
    expect(watch.drain).to be_empty

    watch.update(list("WatchFixture::Parser#parse", version: "v3"))
    watch.install_pending
    WatchFixture::Parser.new.parse("x")

    expect(counts).to eq("WatchFixture::Parser#parse" => [ 1, 0, 0 ])
    expect(WatchFixture::Parser.ancestors.index(WatchFixture::Parser)).to eq(1)
  end

  it "doesn't count calls DeployAngel's own threads make" do
    watch.update(list("WatchFixture::Parser#parse"))
    watch.install_pending

    Thread.new do
      Thread.current[described_class::SKIP] = true
      WatchFixture::Parser.new.parse("x")
    end.join

    expect(counts["WatchFixture::Parser#parse"]).to eq([ 0, 0, 0 ])
  end

  it "starts the counts over in a forked child" do
    watch.update(list("WatchFixture::Parser#parse"))
    watch.install_pending
    WatchFixture::Parser.new.parse("x")

    watch.after_fork!

    expect(counts["WatchFixture::Parser#parse"]).to eq([ 0, 0, 0 ])
  end

  it "never raises into the app if counting fails" do
    watch.update(list("WatchFixture::Parser#parse"))
    watch.install_pending
    allow(watch).to receive(:hit).and_raise(RuntimeError)

    expect(WatchFixture::Parser.new.parse("x").first).to eq("x")
  end
end
