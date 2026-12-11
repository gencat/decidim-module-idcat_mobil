# frozen_string_literal: true

require "spec_helper"

describe "VÀLid administrator session enforcement", type: :request do
  let(:organization) { create(:organization) }
  let(:password) { "Compl3x-Cert1ficate!Pass" }
  let(:user) { create(:user, :admin, :confirmed, organization:, password:, password_confirmation: password) }

  before { host! organization.host }

  def password_login(remember_me: "0")
    post "/users/sign_in", params: { user: { email: user.email, password:, remember_me: } }
  end

  it "rejects a valid administrator password while allowing normal user and manager password login" do
    password_login
    expect(request.env["warden"].user(:user)).to be_nil
    expect(response).to redirect_to("/users/sign_in")

    user.update!(admin: false, roles: ["user_manager"])
    password_login
    expect(request.env["warden"].user(:user)).to eq(user)
  end

  it "invalidates an existing non-certificate session when the flag is enabled again" do
    allow(Decidim::Valid).to receive(:admin_certificate_login_required).and_return(false)
    password_login
    expect(request.env["warden"].user(:user)).to eq(user)
    allow(Decidim::Valid).to receive(:admin_certificate_login_required).and_return(true)

    get "/account"

    expect(request.env["warden"].user(:user)).to be_nil
    expect(response).to redirect_to("/users/sign_in")
  end

  it "does not let a normal authenticated session inherit administrator privileges after promotion" do
    user.update!(admin: false)
    password_login
    user.update!(admin: true)

    get "/account"

    expect(request.env["warden"].user(:user)).to be_nil
    expect(response).to redirect_to("/users/sign_in")
  end

  it "does not restore certificate proof from a remember-me cookie" do
    allow(Decidim::Valid).to receive(:admin_certificate_login_required).and_return(false)
    password_login(remember_me: "1")
    remembered = cookies["remember_user_token"]
    expect(remembered).to be_present
    reset!
    host! organization.host
    cookies["remember_user_token"] = remembered
    allow(Decidim::Valid).to receive(:admin_certificate_login_required).and_return(true)

    get "/account"

    expect(request.env["warden"].user(:user)).to be_nil
    expect(response).to redirect_to("/users/sign_in")
  end

  it "retains certificate proof across requests but clears it on logout" do
    allow(Decidim::Valid).to receive(:admin_certificate_login_required).and_return(false)
    password_login
    allow(Decidim::Valid).to receive(:admin_certificate_login_required).and_return(true)
    create(:identity, user:, provider: "idcat_mobil", uid: "certificate-test-uid")
    post "/omniauth_registrations", env: {
      "omniauth.auth" => {
        provider: "idcat_mobil", uid: "certificate-test-uid", info: { name: user.name },
        extra: { method: "certificat", status: "ok" }
      }
    }
    expect(request.env["warden"].user(:user)).to eq(user)

    get "/account"
    expect(request.env["warden"].user(:user)).to eq(user)

    delete "/users/sign_out"
    expect(request.env["warden"].user(:user)).to be_nil
    get "/account"
    expect(response).to redirect_to("/users/sign_in")
  end
end
