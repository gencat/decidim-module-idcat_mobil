# frozen_string_literal: true

require "spec_helper"

describe "VÀLid certificate profile completion", type: :request do
  let(:organization) { create(:organization) }

  it "preserves real callback evidence across the browser form and grants the valid workflow" do
    host! organization.host
    post "/omniauth_registrations", env: {
      "omniauth.auth" => {
        provider: "idcat_mobil", uid: "certificate-test-uid", info: { name: "Test User" },
        credentials: { token: "not-for-storage" }, extra: { method: "certificat", status: "ok" }
      }
    }
    expect(response).to have_http_status(:unprocessable_entity)
    form = Nokogiri::HTML(response.body).at_css("#omniauth-register-form")
    signature = form.at_css("input[name='user[oauth_signature]']")["value"]
    profile = {
      provider: "idcat_mobil", uid: "certificate-test-uid", oauth_signature: signature,
      email: "certificate@example.org", name: "Test User", nickname: "testuser", tos_agreement: "1"
    }

    perform_enqueued_jobs(only: Decidim::Valid::VerificationJob) do
      post form["action"], params: { user: profile }
    end

    user = organization.users.find_by!(email: profile[:email])
    authorization = Decidim::Authorization.find_by!(user:, name: "valid")
    expect(authorization).to be_granted
    expect(authorization.metadata.dig("raw_data", "extra")).to eq("method" => "certificat", "status" => "ok")
    expect(authorization.metadata.dig("raw_data", "credentials")).to be_nil
    expect(user).not_to be_confirmed
    expect(request.env["warden"].user(:user)).to be_nil
    get "/account"
    expect(response).to redirect_to("/users/sign_in")
  end
end
