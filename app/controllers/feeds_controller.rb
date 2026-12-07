class FeedsController < ApplicationController
  before_action :set_feed, only: %i[show update destroy]
  before_action :set_podcast
  before_action :set_feeds

  def index
    redirect_to podcast_feed_url(@podcast, @podcast.default_feed)
  end

  # GET /feeds/1
  # GET /feeds/1.rss: the feed as it would be published now
  def show
    @feed.assign_attributes(feed_params)
    authorize @feed

    respond_to do |format|
      format.html
      format.rss { render xml: FeedBuilder.new(@podcast, @feed).to_feed_xml, content_type: "application/rss+xml" }
    end
  end

  # GET /feeds/new
  def new
    @feed = @podcast.feeds.new(private: false, slug: "")
    authorize @feed

    @feed.assign_attributes(feed_params)
    Apple::DeliveryFeedDefaults.new(@feed).assign if @feed.apple_settings.mapped_binding
    @feed.clear_attribute_changes(%i[file_name podcast_id private slug])
  end

  def new_megaphone
    @feed = Feeds::MegaphoneFeed.new(podcast: @podcast, private: true)
    authorize @feed
    @feed.assign_attributes(feed_params)
    render "new"
  end

  def new_query
    @feed = Feeds::QueryFeed.new(podcast: @podcast, private: false)
    authorize @feed
    @feed.assign_attributes(feed_params)
    render "new"
  end

  # GET /feeds/preview_query: what a query-driven feed's query finds now, for its form
  def preview_query
    @feed = Feeds::QueryFeed.new(podcast: @podcast)
    authorize @feed
    @feed.assign_attributes(feed_params.slice(:query, :query_scope, :display_episodes_count))
    @preview = @feed.preview if @feed.query.present?
  rescue NeuralWeb::Error => e
    @error = e.message
  ensure
    render "preview_query", layout: false unless performed?
  end

  # POST /feeds
  def create
    @feed = @podcast.feeds.new(feed_params)
    @feed.slug = "" if @feed.slug.nil?
    authorize @feed

    respond_to do |format|
      if @feed.save
        if query_feed?
          refresh_query_feed
        elsif !exclude_default_episodes?
          @feed.set_default_episodes
        end
        @feed.copy_media
        @feed.podcast&.publish!
        format.html { redirect_to podcast_feed_path(@podcast, @feed), notice: t(".success", model: "Feed") }
      else
        format.html do
          flash.now[:error] = t(".failure", model: "Feed")
          render :new, status: :unprocessable_entity
        end
      end
    end
  end

  # PATCH/PUT /feeds/1
  def update
    @feed.assign_attributes(feed_params)
    authorize @feed
    query_changed = query_feed? && (@feed.query_changed? || @feed.query_scope_changed? || @feed.display_episodes_count_changed?)

    respond_to do |format|
      if @feed.save
        refresh_query_feed if query_changed
        @feed.copy_media
        @feed.podcast&.publish!
        format.html { redirect_to podcast_feed_path(@podcast, @feed), notice: t(".success", model: "Feed") }
      else
        format.html do
          flash.now[:error] = t(".failure", model: "Feed")
          render :show, status: :unprocessable_entity
        end
      end
    end
  rescue ActiveRecord::StaleObjectError
    render :show, status: :conflict
  end

  # DELETE /feeds/1
  def destroy
    respond_to do |format|
      if @feed.destroy
        @feed.podcast&.publish!
        format.html { redirect_to podcast_feed_path(@podcast, @podcast.default_feed), notice: t(".success", model: "Feed") }
      else
        format.html do
          flash.now[:error] = @feed.errors.full_messages.to_sentence
          render :show, status: :unprocessable_entity
        end
      end
    end
  end

  private

  def set_podcast
    @podcast =
      if @feed
        @feed.podcast
      elsif params[:podcast_id].present?
        Podcast.find(params[:podcast_id])
      end
  end

  def set_feeds
    @feeds = @podcast.feeds.tab_order
  end

  # Use callbacks to share common setup or constraints between actions.
  def set_feed
    @feed = Feed.find(params[:id])
    @feed.locking_enabled = true
  rescue ActiveRecord::RecordNotFound => e
    render_not_found(e)
  end

  # Only allow a list of trusted parameters through.
  def feed_params
    params.fetch(:feed, {}).permit(:slug, apple_settings: Apple::FeedSettings::ATTRIBUTES).merge(nilified_feed_params)
  end

  def nilified_feed_params
    nilify params.fetch(:feed, {}).permit(
      :lock_version,
      :file_name,
      :label,
      :title,
      :subtitle,
      :description,
      :include_donation_url,
      :include_podcast_value,
      :private,
      :url,
      :new_feed_url,
      :enclosure_prefix,
      :display_episodes_count,
      :display_full_episodes_count,
      :episode_offset_seconds,
      :audio_type,
      :audio_bitrate,
      :audio_bitdepth,
      :audio_channel,
      :audio_sample,
      :billboard,
      :house,
      :paid,
      :sonic_id,
      :type,
      :query,
      :query_scope,
      :episode_footer,
      :unique_guids,
      :import_locked,
      :apple_verify_token,
      itunes_category: [],
      itunes_subcategory: [],
      feed_tokens_attributes: %i[id label token _destroy],
      feed_images_attributes: %i[id original_url size alt_text caption credit _destroy _retry],
      itunes_images_attributes: %i[id original_url size alt_text caption credit _destroy _retry],
      megaphone_config_attributes: [:id, :publish_enabled, :sync_blocks_rss, :token, :network_id, :network_name, :organization_id, advertising_tags: []]
    )
  end

  def query_feed?
    @feed.is_a?(Feeds::QueryFeed)
  end

  # Fills a query-driven feed's episodes now; the controller action publishes. If NeuralWeb cannot answer,
  # the feed is still saved and its status says why (QueryFeedRefreshJob retries on its schedule).
  def refresh_query_feed
    @feed.refresh!(publish: false)
  rescue NeuralWeb::Error => e
    flash[:error] = "Saved, but the episodes could not be found yet: #{e.message}"
  end

  def exclude_default_episodes?
    params[:feed][:exclude_default_episodes] == "1"
  end
end
