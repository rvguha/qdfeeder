class AddQueryDrivenFeeds < ActiveRecord::Migration[8.1]
  def change
    # A query-driven feed (Feeds::QueryFeed): its episodes are those NeuralWeb finds for the query, within the scope.
    add_column :feeds, :query, :text
    add_column :feeds, :query_scope, :string
    add_column :feeds, :query_refreshed_at, :datetime
    add_column :feeds, :query_status, :text

    # A podcast whose episodes may appear in other stations' query-driven feeds ("all participating podcasts").
    add_column :podcasts, :query_feed_participant, :boolean, default: false, null: false
  end
end
