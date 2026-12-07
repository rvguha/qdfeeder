# Query evaluation for query-driven feeds (Feeds::QueryFeed), by NeuralWeb's public radio index.
#
# NeuralWeb answers a natural-language query with an RSS feed of the matching episodes, best first among the
# newest. A `feed` parameter per podcast RSS URL limits the search to those shows; the X-Feeds-Indexed header
# says how many of them NeuralWeb indexes. Each item's guid is "{source}:{the show's own item guid}", so for a
# Feeder podcast it ends in the episode's item_guid ("prx_{podcast_id}_{guid}" or its original_guid).
class NeuralWeb
  DEFAULT_URL = "https://rss.neuralweb.dev".freeze
  DEFAULT_COLLECTION = "npr".freeze
  USER_AGENT = "PRX-Feeder-QueryFeeds/1.0 (+https://github.com/rvguha/qdfeeder)".freeze
  MAX_LIMIT = 100

  class Error < StandardError; end

  # None of the scope's podcasts is in the index, so nothing can match.
  class NotIndexedError < Error; end

  Result = Struct.new(:guid, :title, :description, :published_at, :enclosure_url, :show, :category, keyword_init: true)
  Answer = Struct.new(:results, :feeds_indexed, :feeds_asked, keyword_init: true)

  def self.search(query, feed_urls:, limit:, since: nil)
    new.search(query, feed_urls: feed_urls, limit: limit, since: since)
  end

  # since: the earliest publication date (NeuralWeb's default is the last few weeks)
  def search(query, feed_urls:, limit:, since: nil)
    query = query.to_s.squish
    raise ArgumentError, "a query is required" if query.blank?
    raise NotIndexedError, "no podcasts in scope" if feed_urls.blank?

    form = [["q", query], ["collection", collection], ["limit", limit.to_i.clamp(1, MAX_LIMIT)]]
    form << ["since", since.to_date.iso8601] if since
    form += feed_urls.uniq.map { |url| ["feed", url] }
    response = connection.post("feed.xml", URI.encode_www_form(form))
    indexed, asked = response.headers["x-feeds-indexed"].to_s.split("/").map(&:to_i)
    Answer.new(results: parse(response.body), feeds_indexed: indexed, feeds_asked: asked || feed_urls.uniq.size)
  rescue Faraday::ResourceNotFound
    raise NotIndexedError, "none of the #{feed_urls.uniq.size} podcasts in scope is in the NeuralWeb index"
  rescue Faraday::Error => e
    Rails.logger.error("Error: NeuralWeb search", error: e.message)
    raise Error, e.response_body.presence || e.message
  end

  private

  def parse(body)
    xml = Nokogiri::XML(body)
    xml.remove_namespaces!
    xml.xpath("//item").map do |item|
      guid = item.at("guid")&.text.to_s
      Result.new(
        guid: guid.split(":", 2).last,
        title: item.at("title")&.text,
        description: item.at("description")&.text.to_s.sub(/\A\[\w+\][^\n]*\n\n/, ""),
        published_at: parse_time(item.at("pubDate")&.text),
        enclosure_url: item.at("enclosure")&.[]("url"),
        show: item.at("source")&.text,
        category: item.at("category")&.text
      )
    end
  end

  def parse_time(text)
    Time.rfc2822(text) if text.present?
  rescue ArgumentError
    nil
  end

  def connection
    headers = {"User-Agent" => USER_AGENT, "Content-Type" => "application/x-www-form-urlencoded"}
    # ranking a new query takes a while; a repeated one is cached by NeuralWeb
    Faraday.new(url: base_url, headers: headers, request: {timeout: 180, open_timeout: 10}) do |builder|
      builder.response :raise_error
      builder.response :logger, Rails.logger
    end
  end

  def base_url
    url = ENV["NEURALWEB_URL"].presence || DEFAULT_URL
    url.end_with?("/") ? url : "#{url}/"
  end

  def collection
    ENV["NEURALWEB_COLLECTION"].presence || DEFAULT_COLLECTION
  end
end
