# frozen_string_literal: true

module DeployAngel
  # Counts calls to the functions security advisories name, so DeployAngel can
  # say whether a vulnerable code path actually runs in production.
  #
  # The cloud sends the list (a function, its gem, and the gem's affected
  # versions) in reply to telemetry. A function is watched only when its gem
  # is loaded at an affected version and its class is already loaded: the
  # agent never triggers an autoload, and tries again each minute for a
  # class loaded later. Watching prepends a module whose method adds one to
  # a counter and calls super, so arguments, return values, and exceptions
  # pass through untouched. A wrap is never removed (Ruby can't undo a
  # prepend); a function the list drops stops being counted.
  #
  # One per process, shared by every agent the process starts: the wraps
  # outlive an agent, and a forked child inherits them, so only the counts
  # start over after a fork.
  class FunctionWatch
    MAX_FUNCTIONS = 200
    # A constant path, # for an instance method or . for a singleton method,
    # and a method name. Setters and operators can't be wrapped this way, so
    # they're never watched.
    TARGET = /\A(?:::)?([A-Z]\w*(?:::[A-Z]\w*)*)([#.])([a-z_]\w*[?!]?)\z/
    # Set in DeployAngel's own threads, so the agent sending a payload never
    # counts a call it makes itself (a watched JSON or Net::HTTP method).
    SKIP = :__deployangel_skip_function_watch

    Function = Struct.new(:key, :package, :affected)

    class << self
      def instance
        @instance ||= new
      end

      # The wrapped method's first line: as cheap as it can be, and it never
      # raises into the app.
      def hit(index)
        @instance&.hit(index)
      rescue StandardError
        nil
      end
    end

    attr_reader :version

    def initialize(specs: -> { Gem.loaded_specs })
      @specs = specs
      @mutex = Mutex.new
      @version = nil
      # key => [Function, index] for functions on the current list that
      # aren't wrapped yet.
      @pending = {}
      # key => index, for every function ever wrapped in this process.
      @wrapped = {}
      # index => key, for the wrapped functions on the current list.
      @active = {}
      @counts = {}
      @next_index = 0
    end

    # Replaces the list from the cloud's reply. Returns whether it changed.
    def update(data)
      return false unless data.is_a?(Hash) && data["version"].is_a?(String)
      return false if data["version"] == @version

      functions = Array(data["functions"]).first(MAX_FUNCTIONS).filter_map { |entry| parse(entry) }
      @mutex.synchronize do
        @version = data["version"]
        @pending = {}
        @active = {}
        functions.each do |function|
          next unless affected?(function)

          if (index = @wrapped[function.key])
            @active[index] = function.key
          else
            @pending[function.key] = function
          end
        end
        @counts.select! { |index, _| @active.key?(index) }
      end
      true
    rescue StandardError
      false
    end

    # Wraps each pending function whose class is loaded by now. Called from
    # the reporter thread each minute, never from a request.
    def install_pending
      return if @pending.empty?

      @pending.dup.each_value do |function|
        install(function)
      rescue StandardError, ScriptError
        # Left pending: a class that's half loaded may be ready next time.
        nil
      end
    end

    def hit(index)
      return if Thread.current[SKIP]

      context = ExecutionContext.current
      @mutex.synchronize do
        return unless @active.key?(index)

        counts = (@counts[index] ||= [ 0, 0, 0 ])
        counts[0] += 1
        if context == ExecutionContext::HTTP
          counts[1] += 1
        elsif context == ExecutionContext::JOB
          counts[2] += 1
        end
      end
    end

    # The counts since the last drain, for every watched function, those
    # called zero times included: an entry tells the cloud the function was
    # watched, so no calls means "not called", not "not watched".
    def drain
      @mutex.synchronize do
        drained = @active.map do |index, key|
          count, http, job = @counts[index] || [ 0, 0, 0 ]
          { "key" => key, "count" => count, "http" => http, "job" => job }
        end
        @counts = {}
        drained
      end
    end

    def to_protocol
      { "version" => @version, "functions" => drain }
    end

    # A forked child keeps the parent's wraps and list, but not its counts.
    def after_fork!
      @mutex = Mutex.new
      @counts = {}
    end

    private
      def parse(entry)
        return unless entry.is_a?(Hash)

        key, package = entry["key"], entry["package"]
        return unless key.is_a?(String) && key.match?(TARGET) && package.is_a?(String) && !package.empty?

        Function.new(key, package, Array(entry["affected"]).select { |range| range.is_a?(String) })
      end

      # Each range is RubyGems requirements joined by commas, all of which
      # must hold; any range is enough. No range means every version.
      def affected?(function)
        spec = @specs.call[function.package] or return false
        return true if function.affected.empty?

        version = Gem::Version.new(spec.version.to_s)
        function.affected.any? do |range|
          Gem::Requirement.new(*range.split(",").map(&:strip).reject(&:empty?)).satisfied_by?(version)
        rescue ArgumentError
          false
        end
      end

      def install(function)
        path, kind, name = function.key.match(TARGET).captures
        owner = loaded_constant(path) or return
        return unless owner.is_a?(Module)

        targets = targets_for(owner, kind, name)
        return if targets.empty?

        @mutex.synchronize do
          index = (@wrapped[function.key] ||= (@next_index += 1))
          targets.each { |target| target.prepend(wrapper(target, name, index)) }
          @active[index] = function.key
          @pending.delete(function.key)
        end
      end

      # Where to prepend so every call is counted once. A module's singleton
      # method can also be reached as an instance method by code that
      # includes the module: module_function keeps a copy on each side, so
      # both are wrapped; extend self has one method serving both, so the
      # module itself is.
      def targets_for(owner, kind, name)
        if kind == "#"
          return defined_on?(owner, name) ? [ owner ] : []
        end

        singleton = owner.singleton_class
        return [] unless defined_on?(singleton, name)
        return [ singleton ] if owner.is_a?(Class) || !defined_on?(owner, name)

        singleton.instance_method(name).owner == owner ? [ owner ] : [ singleton, owner ]
      end

      def defined_on?(target, name)
        target.method_defined?(name) || target.private_method_defined?(name)
      end

      # Walks the constant path without triggering an autoload: a constant
      # Zeitwerk or Module#autoload hasn't loaded yet isn't watched yet.
      def loaded_constant(path)
        path.split("::").reduce(Object) do |scope, name|
          return unless scope.is_a?(Module) && scope.const_defined?(name, false) && !scope.autoload?(name, false)

          scope.const_get(name, false)
        end
      end

      def wrapper(target, name, index)
        visibility = if target.private_method_defined?(name) then :private
        elsif target.protected_method_defined?(name) then :protected
        end
        Module.new do
          # name matched TARGET and index is an Integer, so nothing from the
          # cloud reaches this string unchecked.
          module_eval(<<~RUBY, __FILE__, __LINE__ + 1)
            def #{name}(...)
              ::DeployAngel::FunctionWatch.hit(#{Integer(index)})
              super(...)
            end
          RUBY
          send(visibility, name) if visibility
        end
      end
  end
end
