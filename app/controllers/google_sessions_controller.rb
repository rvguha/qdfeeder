# Signing in with Google (GoogleSignIn), in place of id.prx.org.
class GoogleSessionsController < ApplicationController
  BACK_KEY = "google.sign_in.back".freeze
  STATE_KEY = "google.sign_in.state".freeze

  skip_before_action :authenticate!, :set_after_sign_in_path
  before_action { head(:not_found) unless GoogleSignIn.enabled? }
  layout "plain"

  # GET /sign_in
  def new
  end

  # POST /sign_in: off to Google
  def create
    session[STATE_KEY] = SecureRandom.hex(24)
    redirect_to GoogleSignIn.authorize_url(redirect_uri: callback_url, state: session[STATE_KEY]), allow_other_host: true
  end

  # GET /auth/google_oauth2/callback
  def callback
    state = session.delete(STATE_KEY)
    raise GoogleSignIn::Error, params[:error] if params[:error].present?
    raise GoogleSignIn::Error, "the sign-in expired; please try again" unless state.present? && ActiveSupport::SecurityUtils.secure_compare(state, params[:state].to_s)

    user = GoogleSignIn.user_for(code: params[:code], redirect_uri: callback_url)
    raise GoogleSignIn::Error, "#{user["email"]} may not sign in here" unless GoogleSignIn.allowed?(user["email"])

    back = session[BACK_KEY]
    reset_session
    session[GoogleSignIn::Controller::SESSION_KEY] = user
    redirect_to back.presence || root_path
  rescue GoogleSignIn::Error => e
    @error = e.message
    render :new, status: :forbidden
  end

  # GET /sign_out
  def destroy
    reset_session
    redirect_to sign_in_path
  end

  private

  def callback_url
    google_callback_url
  end
end
