require "test_helper"

class GoogleSessionsControllerTest < ActionDispatch::IntegrationTest
  let(:podcast) { create(:podcast) }

  around do |test|
    ENV["QDFEEDER_GOOGLE_CLIENT_ID"] = "client-1"
    ENV["QDFEEDER_GOOGLE_CLIENT_SECRET"] = "secret-1"
    ENV["QDFEEDER_ALLOWED_EMAILS"] = "Allowed@Example.org, other@example.org"
    test.call
  ensure
    %w[QDFEEDER_GOOGLE_CLIENT_ID QDFEEDER_GOOGLE_CLIENT_SECRET QDFEEDER_ALLOWED_EMAILS].each { |k| ENV.delete(k) }
  end

  def id_token(email:, aud: "client-1", verified: true, exp: 1.hour.from_now)
    JWT.encode({iss: "https://accounts.google.com", aud: aud, email: email, email_verified: verified,
                name: "Allowed Person", exp: exp.to_i}, "unused", "HS256")
  end

  # Start at a page, go to Google and come back with a code that Google exchanges for this ID token.
  def sign_in_with(token)
    get podcast_url(podcast)
    assert_redirected_to sign_in_url
    post sign_in_url
    state = Rack::Utils.parse_query(URI(response.location).query)["state"]
    assert response.location.start_with?(GoogleSignIn::AUTHORIZE_URL)
    stub_request(:post, GoogleSignIn::TOKEN_URL).to_return(status: 200, body: {id_token: token}.to_json,
      headers: {"Content-Type" => "application/json"})
    get google_callback_url, params: {code: "the-code", state: state}
  end

  test "an allowed Google account signs in and returns to the page it asked for" do
    sign_in_with(id_token(email: "allowed@example.org"))

    assert_redirected_to podcast_url(podcast)
    assert_requested(:post, GoogleSignIn::TOKEN_URL) { |req| req.body.include?("code=the-code") }
    get podcast_url(podcast)
    assert_response :success

    get sign_out_url
    get podcast_url(podcast)
    assert_redirected_to sign_in_url
  end

  test "other accounts, tokens for other apps and unverified emails are refused" do
    sign_in_with(id_token(email: "stranger@example.org"))
    assert_response :forbidden
    assert_select ".alert", text: /may not sign in/

    sign_in_with(id_token(email: "allowed@example.org", aud: "another-app"))
    assert_response :forbidden

    sign_in_with(id_token(email: "allowed@example.org", verified: false))
    assert_response :forbidden

    get podcast_url(podcast)
    assert_redirected_to sign_in_url
  end

  test "a callback without the state it was sent with is refused" do
    get google_callback_url, params: {code: "the-code", state: "forged"}
    assert_response :forbidden
    assert_not_requested(:post, GoogleSignIn::TOKEN_URL)
  end

  test "feeds stay public" do
    get "/rss/#{podcast.id}/feed-rss.xml"
    assert_response :success
  end
end
