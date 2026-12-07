# Serves a feed's RSS, built when it is asked for, at the URL Feeder publishes it under
# (FEEDER_CDN_HOST pointing here). For a Feeder that does not upload RSS files to S3
# (FEEDER_RSS_ON_DEMAND): a query-driven feed is always current without a publish step.
# Public, like the CDN it stands in for; a private feed needs one of its tokens (?auth=).
class RssController < ApplicationController
  CACHE_FOR = 5.minutes

  skip_before_action :authenticate!, :set_after_sign_in_path

  def show
    feed = find_feed
    return head(:not_found) unless feed

    refresh(feed) if feed.is_a?(Feeds::QueryFeed) && feed.due?

    expires_in CACHE_FOR, public: feed.public?
    render xml: FeedBuilder.new(feed.podcast, feed).to_feed_xml, content_type: "application/rss+xml"
  end

  private

  # Where nothing runs between requests (Cloud Run), a query-driven feed catches up when it is read.
  # If NeuralWeb cannot answer, the feed goes out with the episodes it had.
  def refresh(feed)
    feed.refresh!(publish: false)
  rescue NeuralWeb::Error => e
    Rails.logger.warn("Query feed #{feed.id} served without refreshing", error: e.message)
  end

  def find_feed
    podcast = Podcast.find_by(path: params[:podcast_path]) || Podcast.find_by(path: nil, id: params[:podcast_path].to_i)
    feed = podcast&.feeds&.find_by(slug: params[:slug].presence, file_name: params[:file_name])
    return feed if feed&.public?

    feed if feed && params[:auth].present? && feed.tokens.exists?(token: params[:auth])
  end
end
