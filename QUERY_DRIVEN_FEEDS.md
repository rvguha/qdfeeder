# Query Driven Feeds (prototype)

A fork of [PRX Feeder](https://github.com/PRX/feeder.prx.org) that adds a feed type whose episodes are chosen
by a natural-language query, across one podcast, a station's podcasts, or every participating podcast.
NeuralWeb ([rss.neuralweb.dev](https://rss.neuralweb.dev/prx)) indexes the public radio shows and answers the
query; Feeder keeps publishing, permissions, audio delivery and monetization.

## How it works

- `Feeds::QueryFeed` (`app/models/feeds/query_feed.rb`) stores `query` and `query_scope`
  (`podcast`, `station` = same PRX account, `network` = the station plus podcasts with `query_feed_participant`).
- `NeuralWeb` (`app/models/neural_web.rb`) POSTs the query and the URLs of the scope's public feeds to
  `/feed.xml`; NeuralWeb searches only those shows and returns the matches as RSS.
- Each result's guid ends in the show's own item guid (`prx_{podcast_id}_{guid}` or `original_guid`), which
  finds the Feeder episode. Results not in Feeder are shown in the preview but never published.
- The feed's `episodes_feeds` rows are replaced when the matches change (`refresh!`), on save and every
  6 hours (SayWhen `refresh_query_feeds`, hourly check); the podcast republishes when they change.
- In the RSS, an episode from another podcast keeps its guid and its own podcast's enclosure URL
  (`Feed#item_feed`), so Dovetail ads and analytics work as in the show's own feed; its title names the show.
- UI: Feeds → "Add a Query Feed": query, scope, Preview Episodes. `GET /podcasts/:id/feeds/:id.rss` shows the
  RSS as it would be published.

## Running locally

```sh
cp env-example .env   # then: DEV_SIGN_IN_ACCOUNTS=*, ACTIVE_JOB_QUEUE_ADAPTER=async, PUBLIC_FEEDS_URL_PREFIX=
bin/rails db:create db:schema:load
bin/rails query_feeds:mirror   # 158 Feeder-hosted public radio shows from 53 stations, from their public RSS
bin/rails dartsass:build && bin/rails server -p 3002
```

`DEV_SIGN_IN_ACCOUNTS` signs in without id.prx.org and works only in development. `query_feeds:mirror` reads
`db/query_feeds/shows.json` (each show's real Feeder podcast id, RSS URL and station) and creates the podcasts
with their real ids, one account per station, and episodes that keep their guids and original audio URLs.
Publishing to S3 is not set up locally; use the `.rss` preview.
