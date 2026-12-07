require "say_when"

# Specify a logger for SayWhen
SayWhen.logger = Rails.logger

# Configure the scheduler for how to store and process scheduled jobs
# it will default to a :memory strategy and :simple processor
SayWhen.configure do |options|
  # options[:storage_strategy]   = :memory
  options[:storage_strategy] = :active_record

  # options[:processor_strategy] = :simple
  options[:processor_strategy] = :active_job

  options[:queue] = :feeder_default

  # now that it is configured, load the strategies
  require "say_when/processor/active_job_strategy"
  require "say_when/storage/active_record_strategy"
end

begin
  unless Rails.env.test? || ENV["ASSET_PRECOMPILE"].present?
    SayWhen.schedule(
      group: "application",
      name: "release_episodes",
      trigger_strategy: "cron",
      trigger_options: {expression: "0 0/5 * * * ?", time_zone: "UTC"},
      job_class: "Podcast",
      job_method: "release!"
    )
    # query-driven feeds: refresh each one whose episodes are older than Feeds::QueryFeed::REFRESH_EVERY
    SayWhen.schedule(
      group: "application",
      name: "refresh_query_feeds",
      trigger_strategy: "cron",
      trigger_options: {expression: "0 15 * * * ?", time_zone: "UTC"},
      job_class: "Feeds::QueryFeed",
      job_method: "refresh_due!"
    )
  end
rescue ActiveRecord::StatementInvalid => e
  puts "Failed to init say_when job: #{e.inspect}"
end

if ENV["START_SAY_WHEN"].present?
  # for use with Shoryuken >= 3.x
  require "say_when/poller/concurrent_poller"
  poller = SayWhen::Poller::ConcurrentPoller.new(5)
  poller.start
end
