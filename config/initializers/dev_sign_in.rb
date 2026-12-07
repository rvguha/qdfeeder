# Development only: sign in without id.prx.org, as a user of the accounts in DEV_SIGN_IN_ACCOUNTS
# (comma-separated account ids, or "*" for all). For running a local Feeder against its own database,
# as the query-driven feeds prototype does; never loaded in any other environment.
if Rails.env.development? && ENV["DEV_SIGN_IN_ACCOUNTS"].present?
  module DevSignIn
    SCOPES = "admin feeder:read-private feeder:podcast-edit feeder:podcast-delete feeder:podcast-create feeder:episode feeder:episode-draft".freeze

    def prx_auth_token
      accounts = ENV["DEV_SIGN_IN_ACCOUNTS"].split(",").map(&:strip)
      aur = accounts.to_h { |account| [account, SCOPES] }
      PrxAuth::Rails::Token.new(Rack::PrxAuth::TokenData.new({"sub" => 1, "aur" => aur}))
    end

    def current_user_info
      {"name" => "Local Developer", "preferred_username" => "dev"}
    end

    def account_name_for(account_id)
      "Account #{account_id}"
    end
  end

  Rails.application.config.to_prepare do
    ApplicationController.prepend(DevSignIn)
  end
end
