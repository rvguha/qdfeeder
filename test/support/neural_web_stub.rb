# A NeuralWeb answer for webmock: an RSS feed with one item per [guid, title, show].
module NeuralWebStub
  def neural_web_rss(items)
    xml = items.map do |guid, title, show|
      <<~ITEM
        <item><title>#{title}</title><guid isPermaLink="false">src_#{show.parameterize(separator: "_")}:#{guid}</guid>
        <description>[strong] why it matches

        #{title} described</description><pubDate>Fri, 04 Dec 2026 17:00:00 +0000</pubDate>
        <source url="https://example.org">#{show}</source><qd:category>strong</qd:category>
        <enclosure url="https://dovetail.prxu.org/x/#{guid}.mp3" type="audio/mpeg" length="1"/></item>
      ITEM
    end
    %(<?xml version="1.0"?><rss xmlns:qd="https://qdrss.dev/ns" version="2.0"><channel><title>t</title>#{xml.join}</channel></rss>)
  end

  def stub_neural_web(items, indexed: "1/1", status: 200)
    stub_request(:post, "https://rss.neuralweb.dev/feed.xml")
      .to_return(status: status, body: (status == 200) ? neural_web_rss(items) : "none of these feeds is in the index",
        headers: {"X-Feeds-Indexed" => indexed})
  end
end
