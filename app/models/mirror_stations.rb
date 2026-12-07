# The station accounts of the query-driven feeds prototype's mirror (rake query_feeds:mirror): one account
# per station in db/query_feeds/shows.json, numbered from FIRST_ID in station-name order.
class MirrorStations
  FIRST_ID = 1000
  SHOWS = Rails.root.join("db/query_feeds/shows.json")

  def self.shows
    @shows ||= SHOWS.exist? ? JSON.parse(SHOWS.read) : []
  end

  # {account id => station name}
  def self.accounts
    @accounts ||= shows.map { |s| s["station"] }.uniq.sort.each_with_index.to_h { |station, i| [FIRST_ID + i, station] }
  end

  def self.name(account_id)
    accounts[account_id.to_i]
  end

  def self.account_id(station)
    accounts.key(station)
  end
end
