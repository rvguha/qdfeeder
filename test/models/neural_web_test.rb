require "test_helper"
require "support/neural_web_stub"

describe NeuralWeb do
  include NeuralWebStub

  it "posts the query and the scope's feed URLs and reads the matching episodes" do
    stub_neural_web([["prx_300_abc", "Carbon capture", "The World"]], indexed: "1/2")

    answer = NeuralWeb.search("climate politics", feed_urls: ["https://a.test/f", "https://b.test/f"], limit: 500,
      since: Date.new(2000, 1, 1))

    assert_requested(:post, "https://rss.neuralweb.dev/feed.xml") do |req|
      form = URI.decode_www_form(req.body)
      assert_equal "climate politics", form.assoc("q").last
      assert_equal "100", form.assoc("limit").last # NeuralWeb's maximum
      assert_equal "2000-01-01", form.assoc("since").last
      assert_equal ["https://a.test/f", "https://b.test/f"], form.select { |k, _| k == "feed" }.map(&:last)
    end
    _(answer.feeds_indexed).must_equal 1
    _(answer.feeds_asked).must_equal 2
    result = answer.results.first
    _(result.guid).must_equal "prx_300_abc" # without NeuralWeb's source prefix
    _(result.title).must_equal "Carbon capture"
    _(result.show).must_equal "The World"
    _(result.description.strip).must_equal "Carbon capture described" # without NeuralWeb's reason line
    _(result.enclosure_url).must_equal "https://dovetail.prxu.org/x/prx_300_abc.mp3"
    _(result.published_at).must_equal Time.utc(2026, 12, 4, 17)
  end

  it "says when none of the scope's podcasts is indexed" do
    stub_neural_web([], status: 404)
    assert_raises(NeuralWeb::NotIndexedError) { NeuralWeb.search("q", feed_urls: ["https://a.test/f"], limit: 5) }
    assert_raises(NeuralWeb::NotIndexedError) { NeuralWeb.search("q", feed_urls: [], limit: 5) }
  end

  it "reports a failed search" do
    stub_neural_web([], status: 503)
    assert_raises(NeuralWeb::Error) { NeuralWeb.search("q", feed_urls: ["https://a.test/f"], limit: 5) }
  end
end
