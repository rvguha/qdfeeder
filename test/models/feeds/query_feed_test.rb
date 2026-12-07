require "test_helper"
require "support/neural_web_stub"

describe Feeds::QueryFeed do
  include NeuralWebStub

  let(:station) { "/api/v1/accounts/123" }
  let(:podcast) { create(:podcast, prx_account_uri: station, title: "Home Show") }
  let(:sibling) { create(:podcast, prx_account_uri: station, title: "Sibling Show") }
  let(:participant) { create(:podcast, prx_account_uri: "/api/v1/accounts/456", title: "Other Station Show", query_feed_participant: true) }
  let(:outsider) { create(:podcast, prx_account_uri: "/api/v1/accounts/789", title: "Not Participating") }
  let(:feed) { Feeds::QueryFeed.create!(podcast: podcast, title: "Climate & Politics", query: "climate politics", query_scope: "network", private: false) }

  before do
    [podcast, sibling, participant, outsider].each_with_index { |p, i| p.default_feed.update!(url: "https://feeds.test/#{i}") }
    # a show's public feed may be one besides its default; a private one is not searched
    create(:feed, podcast: sibling, private: false, url: "https://feeds.test/sibling-public")
    create(:private_feed, podcast: sibling, url: "https://feeds.test/sibling-private")
  end

  it "takes its label and slug from its title" do
    _(feed.label).must_equal "Climate & Politics"
    _(feed.slug).must_equal "climate-politics"
  end

  it "needs a query and a known scope" do
    _(Feeds::QueryFeed.new(podcast: podcast, title: "t").valid?).must_equal false
    _(Feeds::QueryFeed.new(podcast: podcast, title: "t", query: "q", query_scope: "world").valid?).must_equal false
  end

  it "draws from this podcast, its station, or every participating podcast" do
    feed.query_scope = "podcast"
    _(feed.scope_podcasts.to_a).must_equal [podcast]
    feed.query_scope = "station"
    _(feed.scope_podcasts.to_a.sort_by(&:id)).must_equal [podcast, sibling]
    feed.query_scope = "network"
    _(feed.scope_podcasts.to_a.sort_by(&:id)).must_equal [podcast, sibling, participant]
  end

  it "sends the scope's feed URLs and keeps the episodes found that are in Feeder" do
    own = create(:episode, podcast: podcast)
    theirs = create(:episode, podcast: participant, original_guid: "their-own-guid")
    stub_neural_web([[own.item_guid, own.title, "Home Show"], ["their-own-guid", theirs.title, "Other Station Show"],
      ["prx_1_not-in-feeder", "Elsewhere", "Some Show"]], indexed: "2/3")

    _(feed.refresh!).must_equal true

    assert_requested(:post, "https://rss.neuralweb.dev/feed.xml") do |req|
      urls = URI.decode_www_form(req.body).select { |k, _| k == "feed" }.map(&:last)
      assert_equal %w[https://feeds.test/0 https://feeds.test/1 https://feeds.test/2 https://feeds.test/sibling-public], urls.sort
    end
    _(feed.episodes.to_a.sort_by(&:id)).must_equal [own, theirs]
    _(feed.query_status).must_match "2 of 3 matching episodes are in Feeder"
    _(feed.query_status).must_match "2 of 3 podcasts in scope are indexed"
    _(feed.refresh!).must_equal false # nothing changed
  end

  it "keeps its episodes when NeuralWeb fails" do
    own = create(:episode, podcast: podcast)
    stub_neural_web([[own.item_guid, own.title, "Home Show"]])
    feed.refresh!
    stub_neural_web([], status: 503)

    assert_raises(NeuralWeb::Error) { feed.refresh! }
    _(feed.episodes.to_a).must_equal [own]
    _(feed.reload.query_status).must_match "Not refreshed"
  end

  it "refreshes only the feeds that are due" do
    stub_neural_web([])
    feed.update_columns(query_refreshed_at: 1.hour.ago)
    stale = Feeds::QueryFeed.create!(podcast: podcast, title: "Stale", query: "q", private: false)
    stale.update_columns(query_refreshed_at: 1.day.ago)

    Feeds::QueryFeed.refresh_due!

    _(stale.reload.query_refreshed_at).must_be :>, 1.minute.ago
    _(feed.reload.query_refreshed_at).must_be :<, 30.minutes.ago
  end

  it "serves another podcast's episode from that podcast's own feed, and names the show" do
    own = build(:episode, podcast: podcast)
    theirs = build(:episode, podcast: participant)
    _(feed.item_feed(own)).must_equal feed
    _(feed.item_feed(theirs)).must_equal participant.default_feed
    _(feed.item_title(own, "Title")).must_equal "Title"
    _(feed.item_title(theirs, "Title")).must_equal "Title (Other Station Show)"
  end
end
