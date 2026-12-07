require "test_helper"

class RssControllerTest < ActionDispatch::IntegrationTest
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
end
