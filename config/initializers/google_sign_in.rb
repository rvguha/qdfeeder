# Google sign-in replaces id.prx.org when QDFEEDER_GOOGLE_CLIENT_ID is set (see GoogleSignIn).
Rails.application.config.to_prepare do
  ApplicationController.include(GoogleSignIn::Controller)
end
