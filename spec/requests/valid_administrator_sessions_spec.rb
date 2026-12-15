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

  it "renders the identity-link email form for a signed-out administrator" do
    get "/valid/identity_link/new"

    expect(response).to have_http_status(:ok)
    form = Nokogiri::HTML(response.body).at_css('form[action="/valid/identity_link"][method="post"]')
    expect(form).to be_present
    email = form.at_css('input[name="identity_link[email]"][type="email"][required][autocomplete="email"]')
    expect(email).to be_present
    expect(email["id"]).to be_present
    expect(form.at_css("label[for='#{email['id']}']")).to be_present
  end

  context "with CSRF and origin verification enabled" do
    around do |example|
      controller = Decidim::Valid::IdentityLinksController
      previous_forgery_protection = controller.allow_forgery_protection
      previous_origin_check = controller.forgery_protection_origin_check
      controller.allow_forgery_protection = true
      controller.forgery_protection_origin_check = true
      example.run
    ensure
      controller.allow_forgery_protection = previous_forgery_protection
      controller.forgery_protection_origin_check = previous_origin_check
    end

    before { https! }

    context "when starting certificate linking from the email" do
      let(:token) { Decidim::Valid::IdentityLink.issue!(user) }

      around do |example|
        previous_forgery_protection = ActionController::Base.allow_forgery_protection
        previous_origin_check = ActionController::Base.forgery_protection_origin_check
        previous_test_mode = OmniAuth.config.test_mode
        ActionController::Base.allow_forgery_protection = true
        ActionController::Base.forgery_protection_origin_check = true
        OmniAuth.config.test_mode = false
        example.run
      ensure
        ActionController::Base.allow_forgery_protection = previous_forgery_protection
        ActionController::Base.forgery_protection_origin_check = previous_origin_check
        OmniAuth.config.test_mode = previous_test_mode
      end

      before do
        allow(Decidim::OmniauthProvider).to receive(:enabled).and_return(
          idcat_mobil: { client_id: "test-client", client_secret: "test-secret", site_url: "https://valid.example.org" }
        )
      end

      def linking_form
        Nokogiri::HTML(response.body).at_css('form[action="/users/auth/idcat_mobil"][method="post"]')
      end

      it "starts the OAuth transaction directly after explicit confirmation" do
        get "/valid/identity_link", params: { token: }
        expect(response).to have_http_status(:ok)
        expect(Decidim::Valid::IdentityLink.mailbox_user(token, organization)).to eq(user)
        expect(request.session[Decidim::Valid::IdentityLink::SESSION_KEY]).to be_nil

        form = linking_form
        expect(form).to be_present
        expect(form.at_css('input[name="identity_link_token"]')["value"]).to eq(token)
        post "/users/auth/idcat_mobil",
             params: { identity_link_token: token, authenticity_token: form.at_css('input[name="authenticity_token"]')["value"] },
             headers: { "Origin" => "https://#{organization.host}" }

        expect(response).to redirect_to(%r{\Ahttps://valid\.example\.org/o/oauth2/auth\?})
        pending = request.session[Decidim::Valid::IdentityLink::SESSION_KEY]
        state = Rack::Utils.parse_query(URI.parse(response.location).query)["state"]
        expect(pending).to include("user_id" => user.id, "organization_id" => organization.id, "oauth_state" => state)
        expect(state).to be_present
        expect(user.identities).to be_empty
        expect(Decidim::Valid::IdentityLink.mailbox_user(token, organization)).to be_nil

        stub_request(:post, "https://valid.example.org/o/oauth2/token")
          .to_return(status: 200, body: { access_token: "test", token_type: "Bearer" }.to_json,
                     headers: { "Content-Type" => "application/json" })
        stub_request(:get, %r{\Ahttps://valid\.example\.org/serveis-rest/getUserInfo})
          .to_return(status: 200, body: { identifier: "certificate-test-uid", method: "certificat", status: "ok" }.to_json,
                     headers: { "Content-Type" => "application/json" })
        stub_request(:get, %r{\Ahttps://valid\.example\.org/o/oauth2/logout}).to_return(status: 200)
        get "/users/auth/idcat_mobil/callback", params: { code: "test", state: }

        expect(user.identities.find_by!(provider: "idcat_mobil").uid).to eq("certificate-test-uid")
        expect(request.env["warden"].user(:user)).to eq(user)
        expect(request.session[Decidim::Valid::IdentityLink::SESSION_KEY]).to be_nil
      end

      it "rejects a missing CSRF token without consuming the email link" do
        get "/valid/identity_link", params: { token: }
        post "/users/auth/idcat_mobil",
             params: { identity_link_token: token },
             headers: { "Origin" => "https://#{organization.host}" }

        expect(response).not_to redirect_to(%r{\Ahttps://valid\.example\.org/})
        expect(Decidim::Valid::IdentityLink.mailbox_user(token, organization)).to eq(user)
        expect(request.session[Decidim::Valid::IdentityLink::SESSION_KEY]).to be_nil
      end

      it "rejects an invalid email link without starting OAuth" do
        get "/valid/identity_link", params: { token: }
        csrf_token = linking_form.at_css('input[name="authenticity_token"]')["value"]
        post "/users/auth/idcat_mobil",
             params: { identity_link_token: "invalid", authenticity_token: csrf_token },
             headers: { "Origin" => "https://#{organization.host}" }

        expect(response).to redirect_to("/valid/identity_link/new")
        expect(flash[:alert]).to eq(I18n.t("decidim.valid.errors.restart"))
        expect(Decidim::Valid::IdentityLink.mailbox_user(token, organization)).to eq(user)
        expect(request.session[Decidim::Valid::IdentityLink::SESSION_KEY]).to be_nil
      end

      it "rejects a cross-origin request without consuming the email link" do
        get "/valid/identity_link", params: { token: }
        csrf_token = linking_form.at_css('input[name="authenticity_token"]')["value"]
        post "/users/auth/idcat_mobil",
             params: { identity_link_token: token, authenticity_token: csrf_token },
             headers: { "Origin" => "https://other.example.org" }

        expect(response).not_to redirect_to(%r{\Ahttps://valid\.example\.org/})
        expect(Decidim::Valid::IdentityLink.mailbox_user(token, organization)).to eq(user)
        expect(request.session[Decidim::Valid::IdentityLink::SESSION_KEY]).to be_nil
      end

      it "rejects an email link issued for another organization" do
        other_user = create(:user, :admin, :confirmed)
        other_token = Decidim::Valid::IdentityLink.issue!(other_user)
        get "/valid/identity_link", params: { token: }
        csrf_token = linking_form.at_css('input[name="authenticity_token"]')["value"]
        post "/users/auth/idcat_mobil",
             params: { identity_link_token: other_token, authenticity_token: csrf_token },
             headers: { "Origin" => "https://#{organization.host}" }

        expect(response).to redirect_to("/valid/identity_link/new")
        expect(Decidim::Valid::IdentityLink.mailbox_user(other_token, other_user.organization)).to eq(other_user)
        expect(request.session[Decidim::Valid::IdentityLink::SESSION_KEY]).to be_nil
      end

      it "preserves ordinary VÀLid authentication without a linking token" do
        get "/valid/identity_link", params: { token: }
        csrf_token = linking_form.at_css('input[name="authenticity_token"]')["value"]
        post "/users/auth/idcat_mobil",
             params: { authenticity_token: csrf_token },
             headers: { "Origin" => "https://#{organization.host}" }

        expect(response).to redirect_to(%r{\Ahttps://valid\.example\.org/o/oauth2/auth\?})
        expect(request.session[Decidim::Valid::IdentityLink::SESSION_KEY]).to be_nil
        expect(Decidim::Valid::IdentityLink.mailbox_user(token, organization)).to eq(user)
      end
    end

    def authenticity_token
      Nokogiri::HTML(response.body).at_css('form[action="/valid/identity_link"] input[name="authenticity_token"]')["value"]
    end

    it "allows the email request with a token and same-origin request" do
      get "/valid/identity_link/new"
      expect(response.headers["Referrer-Policy"]).to eq("strict-origin")
      expect(response.headers["Cache-Control"]).to eq("no-store")
      post "/valid/identity_link",
           params: { authenticity_token:, identity_link: { email: "missing@example.org" } },
           headers: { "Origin" => "https://#{organization.host}" }
      expect(response).to redirect_to("/valid/identity_link/new")
    end

    it "rejects a request without a CSRF token" do
      post "/valid/identity_link",
           params: { identity_link: { email: user.email } },
           headers: { "Origin" => "https://#{organization.host}" }
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "rejects a cross-origin request even with a valid CSRF token" do
      get "/valid/identity_link/new"
      post "/valid/identity_link",
           params: { authenticity_token:, identity_link: { email: user.email } },
           headers: { "Origin" => "https://other.example.org" }
      expect(response).to have_http_status(:unprocessable_entity)
    end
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
