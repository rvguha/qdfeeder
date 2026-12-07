require "test_helper"
require "support/neural_web_stub"

class RssControllerTest < ActionDispatch::IntegrationTest
  include NeuralWebStub

  let(:podcast) { create(:podcast) }
  let(:custom) { create(:feed, podcast: podcast, slug: "climate", private: false) }
  let(:private_feed) { create(:private_feed, podcast: podcast, slug: "members") }

  test "builds a public feed's RSS when asked, without signing in" do
    get "/rss/#{podcast.id}/feed-rss.xml"
    assert_response :success
    assert_equal "application/rss+xml", response.media_type
    assert_includes response.body, "<rss"
    assert_includes response.headers["Cache-Control"], "public"

    get "/rss/#{podcast.id}/climate/#{custom.file_name}"
    assert_response :success
  end

  test "serves a private feed only with one of its tokens" do
    get "/rss/#{podcast.id}/members/#{private_feed.file_name}"
    assert_response :not_found
    get "/rss/#{podcast.id}/members/#{private_feed.file_name}", params: {auth: "wrong"}
    assert_response :not_found
    get "/rss/#{podcast.id}/members/#{private_feed.file_name}", params: {auth: private_feed.tokens.first.token}
    assert_response :success
  end

  test "knows only the feeds that exist" do
    get "/rss/#{podcast.id}/nope/feed-rss.xml"
    assert_response :not_found
    get "/rss/999999/feed-rss.xml"
    assert_response :not_found
  end

  test "a query-driven feed that is due finds its episodes again when it is read" do
    feed = Feeds::QueryFeed.create!(podcast: podcast, title: "Climate", query: "climate", private: false)
    episode = create(:episode_with_media, podcast: podcast)
    stub_neural_web([[episode.item_guid, episode.title, podcast.title]])

    get "/rss/#{podcast.id}/climate/feed-rss.xml"
    assert_response :success
    assert_includes response.body, episode.item_guid
    get "/rss/#{podcast.id}/climate/feed-rss.xml" # not due again yet
    assert_requested(:post, "https://rss.neuralweb.dev/feed.xml", times: 1)

    feed.update_columns(query_refreshed_at: 1.day.ago)
    stub_neural_web([], status: 503)
    get "/rss/#{podcast.id}/climate/feed-rss.xml" # NeuralWeb is down: the episodes it had
    assert_response :success
    assert_includes response.body, episode.item_guid
  end
end
