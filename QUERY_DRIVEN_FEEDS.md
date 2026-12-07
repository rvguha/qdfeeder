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
cp env-example .env   # then set:
#   QDFEEDER_GOOGLE_CLIENT_ID=…  QDFEEDER_GOOGLE_CLIENT_SECRET=…  QDFEEDER_ALLOWED_EMAILS=you@example.org
#   ACTIVE_JOB_QUEUE_ADAPTER=async  PUBLIC_FEEDS_URL_PREFIX=
#   FEEDER_RSS_ON_DEMAND=1  FEEDER_CDN_HOST=localhost:3002/rss  FEEDER_CDN_PRIVATE_HOST=localhost:3002/rss
bin/rails db:create db:schema:load
bin/rails query_feeds:mirror   # 158 Feeder-hosted public radio shows from 53 stations, from their public RSS
bin/rails dartsass:build && bin/rails server -p 3002
```

## Signing in

With `QDFEEDER_GOOGLE_CLIENT_ID` set, Feeder signs users in with Google instead of id.prx.org (`GoogleSignIn`):
only the addresses in `QDFEEDER_ALLOWED_EMAILS` may sign in, and each can manage every station's podcasts.
The OAuth client's redirect URI is `{host}/auth/google_oauth2/callback`. Station names come from
`db/query_feeds/shows.json` (`MirrorStations`). Feed RSS under `/rss/` needs no sign-in.

## The mirror
 `query_feeds:mirror` reads
`db/query_feeds/shows.json` (each show's real Feeder podcast id, RSS URL and station) and creates the podcasts
with their real ids, one account per station, and episodes that keep their guids and original audio URLs.
With `FEEDER_RSS_ON_DEMAND`, nothing is uploaded to S3: `RssController` builds a feed's RSS when it is requested,
at the path it would have on the CDN (`/rss/{podcast}/{slug}/{file}`, cached 5 minutes; a private feed needs
`?auth=` with one of its tokens). Point `FEEDER_CDN_HOST` at it and every feed's published URL is served live.
