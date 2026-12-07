# A local Feeder for trying query-driven feeds: mirrors real Feeder-hosted public radio podcasts
# (db/query_feeds/shows.json: each show's Feeder podcast id, RSS URL and station) from their public RSS.
# Each show becomes a podcast with its real id, one account per station, and episodes that keep their
# guids and play their original audio (enclosure_override_url), so NeuralWeb's answers match them.
namespace :query_feeds do
  desc "Mirror the shows in db/query_feeds/shows.json (or SHOWS=path) from their RSS into this database"
  task mirror: :environment do
    raise "query_feeds:mirror is for a local prototype database, not production" if Rails.env.production?

    shows = JSON.parse(File.read(ENV["SHOWS"] || Rails.root.join("db/query_feeds/shows.json")))
    stations = shows.map { |s| s["station"] }.uniq.sort
    accounts = stations.each_with_index.to_h { |station, i| [station, 1000 + i] }

    shows.each do |show|
      QueryFeedsMirror.new(show, accounts.fetch(show["station"])).run
    rescue => e
      puts "#{show["title"]}: #{e.class}: #{e.message.truncate(120)}"
    end

    ActiveRecord::Base.connection.reset_pk_sequence!("podcasts") # the mirror set ids itself
    File.write(Rails.root.join("tmp/query_feeds_accounts.json"), JSON.pretty_generate(accounts))
    puts "#{Podcast.count} podcasts, #{Episode.count} episodes; station accounts in tmp/query_feeds_accounts.json"
  end
end

class QueryFeedsMirror
  def initialize(show, account_id)
    @show = show
    @account_id = account_id
  end

  def run
    rss = Feedjira.parse(fetch(@show["url"]))
    podcast = Podcast.find_or_initialize_by(id: @show["podcast_id"])
    podcast.assign_attributes(
      title: @show["title"],
      prx_account_uri: "/api/v1/accounts/#{@account_id}",
      link: rss.url.presence,
      language: "en-us",
      author_name: @show["publisher"],
      owner_name: @show["publisher"],
      query_feed_participant: true
    )
    podcast.default_feed.url = @show["url"]
    podcast.default_feed.description = rss.description.to_s.truncate_bytes(Episode::MAX_DESCRIPTION_BYTES)
    podcast.save!

    added = add_episodes(podcast, rss.entries)
    puts "#{@show["title"]} (#{@show["station"]}): #{added} new of #{rss.entries.size}"
  end

  private

  def fetch(url, redirects = 5)
    response = Faraday.new(headers: {"User-Agent" => NeuralWeb::USER_AGENT}, request: {timeout: 60}) do |f|
      f.response :raise_error
    end.get(url)
    if response.status.between?(300, 399) && response.headers["location"].present? && redirects.positive?
      fetch(URI.join(url, response.headers["location"]).to_s, redirects - 1)
    else
      response.body
    end
  end

  def add_episodes(podcast, entries)
    known = podcast.episodes.with_deleted.pluck(:original_guid).to_set
    now = Time.now
    fresh = entries.select { |e| e.entry_id.present? && e.enclosure&.url.present? && known.add?(e.entry_id) }
    return 0 if fresh.empty?

    rows = fresh.map do |e|
      {
        podcast_id: podcast.id, guid: SecureRandom.uuid, original_guid: e.entry_id,
        title: e.title.to_s.truncate(255), url: e.url.presence,
        description: (e.content.presence || e.description).to_s.truncate_bytes(Episode::MAX_DESCRIPTION_BYTES),
        published_at: published(e) || now, enclosure_override_url: e.enclosure.url, medium: Episode.mediums[:override],
        created_at: now, updated_at: now
      }
    end
    ids = Episode.insert_all(rows, returning: %w[id original_guid]).rows.to_h { |id, guid| [guid, id] }

    media = fresh.map do |e|
      {
        type: "ExternalMediaResource", episode_id: ids.fetch(e.entry_id), guid: SecureRandom.uuid,
        original_url: e.enclosure.url, url: e.enclosure.url, status: MediaResource.statuses[:complete],
        mime_type: e.enclosure.type.presence || "audio/mpeg", file_size: e.enclosure.length.to_i,
        duration: duration(e), medium: "audio", created_at: now, updated_at: now
      }
    end
    MediaResource.insert_all(media)
    EpisodesFeed.insert_all(ids.values.map { |id| {episode_id: id, feed_id: podcast.default_feed.id} })
    fresh.size
  end

  def published(entry)
    Time.zone.parse(entry.published.to_s)
  rescue ArgumentError
    nil
  end

  # itunes:duration as seconds, "HH:MM:SS" or "MM:SS"; 1 when absent (a complete resource needs one)
  def duration(entry)
    raw = entry.try(:itunes_duration).to_s
    seconds = raw.split(":").map(&:to_f).inject(0) { |total, part| total * 60 + part }
    seconds.positive? ? seconds : 1
  end
end
