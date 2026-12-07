# Google sign-in for a Feeder without id.prx.org (the query-driven feeds prototype at feeder.neuralweb.dev).
#
# On when QDFEEDER_GOOGLE_CLIENT_ID is set. Only the Google accounts in QDFEEDER_ALLOWED_EMAILS
# (comma-separated) may sign in, and each gets every account's Feeder scopes. The flow is OAuth 2.0's
# authorization code with Google's OpenID Connect endpoints: the ID token comes straight from Google's
# token endpoint over TLS, so its claims are read without checking its signature (as Google allows),
# but its audience, issuer, expiry and verified email are checked.
module GoogleSignIn
  AUTHORIZE_URL = "https://accounts.google.com/o/oauth2/v2/auth".freeze
  TOKEN_URL = "https://oauth2.googleapis.com/token".freeze
  ISSUERS = %w[https://accounts.google.com accounts.google.com].freeze
  SCOPES = "admin feeder:read-private feeder:podcast-edit feeder:podcast-delete feeder:podcast-create feeder:episode feeder:episode-draft".freeze

  class Error < StandardError; end

  def self.enabled?
    client_id.present? && !local?
  end

  # A local development Feeder needs no sign-in: FEEDER_LOCAL_NO_SIGN_IN=1, honored only in development.
  def self.local?
    Rails.env.development? && ENV["FEEDER_LOCAL_NO_SIGN_IN"].present?
  end

  def self.client_id
    ENV["QDFEEDER_GOOGLE_CLIENT_ID"]
  end

  def self.allowed?(email)
    allowed = ENV["QDFEEDER_ALLOWED_EMAILS"].to_s.split(",").map { |e| e.strip.downcase }
    email.present? && allowed.include?(email.downcase)
  end

  def self.authorize_url(redirect_uri:, state:)
    query = {client_id: client_id, redirect_uri: redirect_uri, response_type: "code", scope: "openid email profile",
             state: state, prompt: "select_account"}
    "#{AUTHORIZE_URL}?#{query.to_query}"
  end

  # The signed-in user's {"email", "name"} for an authorization code, or Error.
  def self.user_for(code:, redirect_uri:)
    connection = Faraday.new(request: {timeout: 15}) do |f|
      f.request :url_encoded
      f.response :json
    end
    response = connection.post(TOKEN_URL, {
      code: code, client_id: client_id, client_secret: ENV["QDFEEDER_GOOGLE_CLIENT_SECRET"],
      redirect_uri: redirect_uri, grant_type: "authorization_code"
    })
    raise Error, "Google did not accept the sign-in (#{response.status})" unless response.success?

    claims, = JWT.decode(response.body["id_token"].to_s, nil, false)
    raise Error, "the sign-in was not for this app" unless claims["aud"] == client_id && ISSUERS.include?(claims["iss"])
    raise Error, "the sign-in has expired" unless claims["exp"].to_i > Time.now.to_i
    raise Error, "that Google account's email is not verified" unless claims["email_verified"]

    {"email" => claims["email"], "name" => claims["name"]}
  rescue JWT::DecodeError, Faraday::Error => e
    raise Error, e.message
  end

  # A Feeder auth token for an allowed user: every account, every Feeder scope.
  def self.token
    PrxAuth::Rails::Token.new(Rack::PrxAuth::TokenData.new({"sub" => 1, "aur" => {"*" => SCOPES}}))
  end

  # Included in ApplicationController: when sign-in is Google's, the user comes from the session
  # instead of an id.prx.org token; otherwise every method is PRX's own.
  module Controller
    SESSION_KEY = "google.sign_in".freeze

    def prx_auth_token
      return GoogleSignIn.token if GoogleSignIn.local?
      return super unless GoogleSignIn.enabled?

      GoogleSignIn.token if GoogleSignIn.allowed?(session[SESSION_KEY]&.fetch("email", nil))
    end

    def authenticate!
      return true if GoogleSignIn.local?
      return super unless GoogleSignIn.enabled?
      return true if prx_auth_token

      session[GoogleSessionsController::BACK_KEY] = request.fullpath if request.get?
      redirect_to sign_in_path
    end

    def current_user_info
      return {"name" => "Local"} if GoogleSignIn.local?
      return super unless GoogleSignIn.enabled?

      session[SESSION_KEY] || {}
    end

    def account_for(account_id)
      return super unless GoogleSignIn.enabled? || GoogleSignIn.local?

      {"name" => MirrorStations.name(account_id) || "Account #{account_id}", "type" => "StationAccount"}
    end

    def account_name_for(account_id)
      return super unless GoogleSignIn.enabled? || GoogleSignIn.local?

      account_for(account_id)["name"]
    end

    def accounts_for(account_ids)
      return super unless GoogleSignIn.enabled? || GoogleSignIn.local?

      account_ids.map { |id| account_for(id) }
    end
  end
end
