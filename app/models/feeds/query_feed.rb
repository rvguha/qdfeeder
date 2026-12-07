# A query-driven feed: its episodes are the ones NeuralWeb finds for a natural-language query
# ("the politics of climate change in the age of Trump"), from this podcast, every podcast of its station,
# or every podcast taking part in query-driven feeds. Membership is refreshed on a schedule
# (QueryFeedRefreshJob) and whenever the query or scope changes, and the feed republishes when it changes.
#
# Episodes from other podcasts keep their own guids and their own podcast's enclosure URLs, so Dovetail
# attributes their downloads and places their ads as it does in the show's own feed.
class Feeds::QueryFeed < Feed
  SCOPES = %w[podcast station network].freeze
  DEFAULT_COUNT = 50
  REFRESH_EVERY = 6.hours
  # Episodes of any age can match: the archive is half the point.
  ARCHIVE_START = Date.new(2000, 1, 1)

  # A result of the query, with the Feeder episode it names (nil when that episode is not in Feeder).
  Match = Struct.new(:result, :episode, keyword_init: true)
  Preview = Struct.new(:matches, :feeds_indexed, :feeds_asked, keyword_init: true) do
    def episodes
      matches.filter_map(&:episode)
    end
  end

  validates :title, presence: true
  validates :query, presence: true, length: {maximum: 300}
  validates :query_scope, inclusion: {in: SCOPES}

  scope :due, -> { where("query_refreshed_at IS NULL OR query_refreshed_at < ?", REFRESH_EVERY.ago) }

  def self.model_name
    Feed.model_name
  end

  # Its episodes are older than REFRESH_EVERY.
  def due?
    query_refreshed_at.nil? || query_refreshed_at < REFRESH_EVERY.ago
  end

  def self.refresh_due!
    due.find_each do |feed|
      feed.refresh!
    rescue NeuralWeb::Error => e
      Rails.logger.warn("Query feed #{feed.id} not refreshed", error: e.message)
    end
  end

  before_validation :set_label_and_slug

  def set_defaults
    self.query_scope ||= "podcast"
    super
  end

  # Never the podcast's default feed, even before its slug is set.
  def default?
    false
  end

  def query=(value)
    super(value&.squish)
  end

  # The podcasts whose episodes may be in this feed.
  def scope_podcasts
    case query_scope
    when "station"
      station_podcasts
    when "network"
      station_podcasts.or(Podcast.where(query_feed_participant: true))
    else
      Podcast.where(id: podcast_id)
    end
  end

  def scope_podcast_count
    scope_podcasts.count
  end

  # What the query finds now, without changing the feed.
  def preview(count: display_episodes_count || DEFAULT_COUNT)
    podcasts = scope_podcasts.to_a
    answer = NeuralWeb.search(query, feed_urls: public_feed_urls(podcasts), limit: count, since: ARCHIVE_START)
    episodes = find_episodes(answer.results.map(&:guid), podcasts.map(&:id))
    matches = answer.results.map { |r| Match.new(result: r, episode: episodes[r.guid]) }
    Preview.new(matches: matches, feeds_indexed: answer.feeds_indexed, feeds_asked: answer.feeds_asked)
  end

  # Sets the feed's episodes to what the query finds now; republishes the podcast's feeds if they changed.
  # Returns whether they changed. A NeuralWeb failure leaves the episodes as they were and is noted in
  # query_status.
  def refresh!(publish: true)
    found = preview
    ids = found.episodes.map(&:id)
    changed = ids.sort != EpisodesFeed.where(feed_id: id).pluck(:episode_id).sort
    if changed
      transaction do
        EpisodesFeed.where(feed_id: id).delete_all
        EpisodesFeed.insert_all(ids.map { |episode_id| {episode_id: episode_id, feed_id: id} }) if ids.any?
      end
    end
    update_columns(query_refreshed_at: Time.now, query_status: status_for(found))
    podcast&.publish! if changed && publish
    changed
  rescue NeuralWeb::Error => e
    update_columns(query_refreshed_at: Time.now, query_status: "Not refreshed: #{e.message}".truncate(500))
    raise
  end

  # An episode from another podcast is served as it is in that podcast's own feed.
  def item_feed(episode)
    (episode.podcast_id == podcast_id) ? self : episode.podcast.default_feed
  end

  # Episodes from several shows: say which one, since the feed's channel is not theirs.
  def item_title(episode, title)
    (episode.podcast_id == podcast_id) ? title : "#{title} (#{episode.podcast.title})"
  end

  private

  # The label and slug follow the title unless given.
  def set_label_and_slug
    self[:label] = title if self[:label].blank?
    self.slug = (self[:label].presence || query).to_s.parameterize.first(50).presence if slug.blank?
  end

  # A podcast with no account has no station but itself.
  def station_podcasts
    account = podcast&.prx_account_uri
    account.present? ? Podcast.where(prx_account_uri: account) : Podcast.where(id: podcast_id)
  end

  # Every public feed of the scope's podcasts: a show is often listed under a feed other than its default.
  def public_feed_urls(podcasts)
    Feed.where(podcast_id: podcasts.map(&:id), private: false)
      .where("feeds.type IS DISTINCT FROM ?", self.class.name) # a query feed is not a show
      .includes(:podcast).filter_map(&:public_url).uniq
  end

  # {NeuralWeb guid => Episode}, among the scope's podcasts: by original_guid for imported episodes,
  # otherwise by the guid Feeder generates ("prx_{podcast_id}_{guid}").
  def find_episodes(guids, podcast_ids)
    return {} if guids.empty?

    episodes = Episode.where(podcast_id: podcast_ids, original_guid: guids)
    generated = guids.filter_map { |g| g.match(/\Aprx_\d+_(.+)\z/)&.captures&.first }
    episodes = episodes.or(Episode.where(podcast_id: podcast_ids, original_guid: nil, guid: generated)) if generated.any?
    episodes.includes(:podcast).index_by(&:item_guid).slice(*guids)
  end

  def status_for(found)
    status = "#{found.episodes.size} of #{found.matches.size} matching episodes are in Feeder"
    if found.feeds_indexed && found.feeds_indexed < found.feeds_asked
      status += "; #{found.feeds_indexed} of #{found.feeds_asked} podcasts in scope are indexed by NeuralWeb"
    end
    status
  end
end
