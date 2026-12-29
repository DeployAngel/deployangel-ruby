# frozen_string_literal: true

require "logger"

module DeployAngel
  # Settings come from environment variables by default and can be
  # overridden in code with DeployAngel.configure.
  class Configuration
    TRUE_VALUES = %w[1 true yes on].freeze
    DEFAULT_ENDPOINT = "https://api.deployangel.com"

    attr_accessor :token, :endpoint, :enabled, :environments, :release_version, :revision,
      :flush_interval, :open_timeout, :read_timeout, :max_queued_payloads, :max_routes, :logger,
      :file_digests, :critical_flows, :ignored_routes, :sidekiq_cron_schedule_file, :exception_messages,
      :recurring_jobs, :derived_checkpoints, :advisories

    def initialize(env = ENV)
      @token = env["DEPLOYANGEL_TOKEN"]
      @endpoint = env["DEPLOYANGEL_URL"] || DEFAULT_ENDPOINT
      @enabled = parse_boolean(env["DEPLOYANGEL_ENABLED"])
      @environments = nil
      @release_version = env["DEPLOYANGEL_RELEASE_VERSION"]
      @revision = env["DEPLOYANGEL_REVISION"]
      @flush_interval = 60
      @open_timeout = 2
      @read_timeout = 5
      # An hour of minutes, gzipped (about 1 MB at worst), so an hour when
      # DeployAngel can't be reached loses nothing. A lost minute leaves a
      # gap the cloud learns the app's normal traffic around.
      @max_queued_payloads = 60
      @max_routes = 100
      @logger = Logger.new($stderr, level: Logger::WARN, progname: "deployangel")
      @file_digests = parse_boolean(env["DEPLOYANGEL_FILE_DIGESTS"]) != false
      # Off, exceptions are sent with their class and frames only, never a
      # message, for apps whose messages may hold personal or health data.
      @exception_messages = parse_boolean(env["DEPLOYANGEL_EXCEPTION_MESSAGES"]) != false
      @critical_flows = {}
      # Route keys as the dashboard shows them, such as "GET /healthz".
      @ignored_routes = []
      # For an app that loads sidekiq-cron's jobs itself (load_from_hash!)
      # from its own file, such as "config/sidekiq_schedule.yml.erb".
      @sidekiq_cron_schedule_file = nil
      # Work scheduled outside the app's own scheduler (cron, Heroku
      # Scheduler, a Kubernetes CronJob), by the name it runs under: a job
      # class, "rake <task>", or a DeployAngel.task name. Each schedule is a
      # cron line or Fugit's words ("every day at 4am"), optionally ending
      # in a time zone.
      @recurring_jobs = {}
      # Checkpoints counted from Rails' own notifications, with nothing to
      # add: mail delivered and files stored (DeployAngel::Rails::Checkpoints).
      @derived_checkpoints = parse_boolean(env["DEPLOYANGEL_DERIVED_CHECKPOINTS"]) != false
      # The app's gems and versions, sent with the metadata so DeployAngel can
      # match them against security advisories, and counts of calls to the
      # functions those advisories name (DeployAngel::FunctionWatch).
      @advisories = parse_boolean(env["DEPLOYANGEL_ADVISORIES"]) != false
    end

    # Reports only with a token, and by default in every environment but
    # these, so staging and preview apps work as they are while a token
    # copied into a developer's .env stays quiet.
    NON_REPORTING_ENVIRONMENTS = %w[development test].freeze

    # config.environments, when set, lists the only environments to report
    # from; DEPLOYANGEL_ENABLED forces it on or off.
    def active?(environment)
      return false if token.to_s.empty? || endpoint.to_s.empty?
      return enabled unless enabled.nil?
      return environments.map(&:to_s).include?(environment.to_s) if environments

      !NON_REPORTING_ENVIRONMENTS.include?(environment.to_s)
    end

    # Whether requests to a route are left out. Rails answers HEAD with the
    # GET route, so ignoring "GET /healthz" ignores "HEAD /healthz" too.
    def ignored_route?(key)
      return false if ignored_routes.empty?

      ignored_routes.include?(key) || ignored_routes.include?(key.sub(/\AHEAD /, "GET "))
    end

    private
      def parse_boolean(value)
        return nil if value.nil? || value.strip.empty?

        TRUE_VALUES.include?(value.strip.downcase)
      end
  end
end
