require "test_helper"

describe GoogleSignIn do
  after { %w[QDFEEDER_GOOGLE_CLIENT_ID FEEDER_LOCAL_NO_SIGN_IN].each { |k| ENV.delete(k) } }

  it "is on when a client id is set" do
    _(GoogleSignIn.enabled?).must_equal false
    ENV["QDFEEDER_GOOGLE_CLIENT_ID"] = "client-1"
    _(GoogleSignIn.enabled?).must_equal true
  end

  it "never skips sign-in outside development" do
    ENV["FEEDER_LOCAL_NO_SIGN_IN"] = "1"
    _(GoogleSignIn.local?).must_equal false
    Rails.env.stub(:development?, true) { _(GoogleSignIn.local?).must_equal true }
  end
end
