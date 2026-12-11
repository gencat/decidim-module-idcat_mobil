# frozen_string_literal: true

require "spec_helper"

describe Decidim::Devise::OmniauthRegistrationsController do
  routes { Decidim::Core::Engine.routes }

  let(:organization) { create(:organization) }
  let(:authentication) do
    {
      provider: "idcat_mobil", uid: "certificate-test-uid",
      info: { name: "Test User", nickname: "testuser" },
      credentials: { token: "not-for-storage" },
      extra: { method: "certificat", status: "ok" }
    }
  end
  let(:profile) do
    {
      provider: authentication[:provider], uid: authentication[:uid],
      oauth_signature: Decidim::OmniauthRegistrationForm.create_signature(authentication[:provider], authentication[:uid]),
      name: "Test User", nickname: "testuser", email: "certificate@example.org", tos_agreement: "1"
    }
  end

  before do
    request.env["decidim.current_organization"] = organization
    request.env["devise.mapping"] = Devise.mappings[:user]
    request.host = organization.host
  end

  def callback
    request.env["omniauth.auth"] = authentication
    post :create
    request.env.delete("omniauth.auth")
  end

  def complete_profile(attributes = {})
    post :create, params: { user: profile.merge(attributes) }
  end

  it "retains only bound minimal evidence while rendering profile and terms errors" do
    callback
    pending = session[Decidim::Valid::Authentication::PENDING_KEY]
    expect(response).to render_template(:new)
    expect(pending.keys).to contain_exactly("organization_id", "captured_at", "raw_data")
    expect(pending["raw_data"].keys).to contain_exactly("provider", "uid", "extra")

    complete_profile(email: "", name: "Edited Name")
    expect(controller.view_assigns["form"].name).to eq("Edited Name")
    expect(session[Decidim::Valid::Authentication::PENDING_KEY]).to eq(pending)

    complete_profile(tos_agreement: "0")
    expect(response).to render_template(:new_tos_fields)
    expect(session[Decidim::Valid::Authentication::PENDING_KEY]).to eq(pending)
  end

  it "verifies the certificate independently and sends confirmation before allowing account access" do
    allow(Decidim::User).to receive(:allow_unconfirmed_access_for).and_return(2.days)
    session[:verified_email] = "stale@example.org"
    callback

    perform_enqueued_jobs(only: [Decidim::Valid::VerificationJob, ActionMailer::MailDeliveryJob]) do
      complete_profile(raw_data: { extra: { method: "idcatmobil", status: "ko" } })
    end

    user = organization.users.find_by!(email: profile[:email])
    expect(user).not_to be_confirmed
    expect(user).not_to be_active_for_authentication
    expect(controller.current_user).to be_nil
    expect(session[Decidim::Valid::Authentication::PENDING_KEY]).to be_nil
    expect(session[:verified_email]).to be_nil
    authorization = Decidim::Authorization.find_by!(user:, name: "valid")
    expect(authorization.metadata.dig("raw_data", "extra", "method")).to eq("certificat")
    expect(authorization.metadata.dig("raw_data", "credentials")).to be_nil

    confirmation = ActionMailer::Base.deliveries.find { |mail| mail.to == [profile[:email]] }
    expect(confirmation).to be_present
    body = (confirmation.html_part || confirmation).body.decoded
    token = body[/confirmation_token=([^"&\s]+)/, 1]
    expect(token).to be_present
    Decidim::User.confirm_by_token(token)
    expect(user.reload).to be_confirmed
    expect(user).to be_active_for_authentication
  end

  it "prevents a later no-email login from admitting an incomplete certificate user" do
    callback
    complete_profile
    allow(Decidim::User).to receive(:allow_unconfirmed_access_for).and_return(2.days)

    callback

    expect(controller.current_user).to be_nil
    expect(organization.users.find_by!(email: profile[:email])).not_to be_confirmed
  end

  it "preserves trusted mobile email through the terms form and signs in as before" do
    authentication[:extra][:method] = "idcatmobil"
    authentication[:info][:email] = profile[:email]
    callback
    expect(response).to render_template(:new_tos_fields)

    complete_profile(email: "edited@example.org")

    user = organization.users.find_by!(email: profile[:email])
    expect(user).to be_confirmed
    expect(user.extended_data["valid_email_confirmation_required"]).to be_nil
    expect(controller.current_user).to eq(user)
  end

  it "rejects a typed duplicate email without attaching an identity" do
    existing = create(:user, :confirmed, organization:, email: profile[:email])
    callback

    expect { complete_profile }.not_to(change { existing.identities.count })
    expect(response).to render_template(:new)
  end

  it "rejects forged evidence without a protected callback" do
    expect { complete_profile(raw_data: authentication) }.not_to(change { organization.users.count })
    expect(response).to redirect_to("/users/sign_in")
    expect(flash[:alert]).to eq(I18n.t("decidim.valid.errors.restart"))
  end

  it "rejects expired, mismatched and unsigned completion submissions" do
    callback
    session[Decidim::Valid::Authentication::PENDING_KEY]["captured_at"] = 30.minutes.ago.to_i
    complete_profile
    expect(response).to redirect_to("/users/sign_in")

    callback
    complete_profile(uid: "different-uid")
    expect(response).to redirect_to("/users/sign_in")

    callback
    complete_profile(oauth_signature: "forged")
    expect(response).to redirect_to("/users/sign_in")
    expect(organization.users).to be_empty
  end

  it "does not allow a newer callback to authorize an older tab" do
    callback
    old_profile = profile.dup
    authentication[:uid] = "newer-uid"
    callback

    post :create, params: { user: old_profile }

    expect(response).to redirect_to("/users/sign_in")
    expect(organization.users).to be_empty
  end

  it "clears certificate proof when the same ordinary account authenticates using mobile" do
    user = create(:user, :confirmed, organization:)
    create(:identity, user:, provider: authentication[:provider], uid: authentication[:uid])
    callback
    expect(request.env["warden"].session(:user)[Decidim::Valid::Authentication::SESSION_KEY]).to be_present

    authentication[:extra][:method] = "idcatmobil"
    callback

    expect(controller.current_user).to eq(user)
    expect(request.env["warden"].session(:user)[Decidim::Valid::Authentication::SESSION_KEY]).to be_nil
  end

  it "preserves ordinary-user authentication through another provider" do
    authentication[:provider] = "facebook"
    authentication[:info][:email] = profile[:email]
    callback
    complete_profile

    expect(controller.current_user).to eq(organization.users.find_by!(email: profile[:email]))
    expect(controller.current_user).to be_confirmed
  end

  it "requires explicit mailbox-first linking for an administrator even if AOC includes an email and the login flag is off" do
    user = create(:user, :admin, organization:)
    authentication[:info][:email] = user.email
    allow(Decidim::Valid).to receive(:admin_certificate_login_required).and_return(false)

    callback

    expect(user.reload).not_to be_confirmed
    expect(user.identities).to be_empty
    expect(controller.current_user).to be_nil
    expect(flash[:alert]).to eq(I18n.t("decidim.valid.errors.identity_link_required"))
  end

  context "with an existing administrator identity" do
    let!(:user) { create(:user, :admin, :confirmed, organization:) }
    let!(:identity) { create(:identity, user:, provider: authentication[:provider], uid: authentication[:uid]) }

    it "accepts a certificate without relinking and records proof for this session" do
      expect { callback }.not_to(change { user.identities.count })
      expect(controller.current_user).to eq(user)
      expect(request.env["warden"].session(:user)[Decidim::Valid::Authentication::SESSION_KEY])
        .to include("user_id" => user.id, "organization_id" => organization.id, "uid" => identity.uid)
    end

    it "rejects mobile login before confirmation, login events or identity mutations" do
      user.update!(confirmed_at: nil)
      authentication[:extra][:method] = "idcatmobil"
      authentication[:info][:email] = user.email
      expect(Decidim::Valid::VerificationJob).not_to receive(:perform_later)

      callback

      expect(controller.current_user).to be_nil
      expect(user.reload).not_to be_confirmed
      expect(user.identities.count).to eq(1)
      expect(flash[:alert]).to eq(I18n.t("decidim.valid.errors.certificate_required"))
    end

    it "restores mobile login with the flag disabled without disabling verification" do
      allow(Decidim::Valid).to receive(:admin_certificate_login_required).and_return(false)
      authentication[:extra][:method] = "idcatmobil"
      expect(Decidim::Valid::VerificationJob).to receive(:perform_later).with(hash_including(user_id: user.id))

      callback

      expect(controller.current_user).to eq(user)
    end

    it "rejects other providers for administrators without signing in" do
      identity.update!(provider: "facebook")
      authentication[:provider] = "facebook"
      callback

      expect(controller.current_user).to be_nil
      expect(response).to redirect_to("/users/sign_in")
    end

    it "does not allow automatic sign-in helpers to bypass certificate authentication" do
      expect { controller.bypass_sign_in(user) }.to throw_symbol(:warden)
      expect { controller.sign_in(user, bypass: true) }.to throw_symbol(:warden)
      expect(request.env["warden"].user(:user)).to be_nil
    end
  end

  context "with a mailbox-approved linking transaction" do
    let(:user) { create(:user, :admin, :confirmed, organization:) }
    let(:oauth_state) do
      strategy = OmniAuth::Strategies::IdCatMobil.new(nil)
      allow(strategy).to receive(:session).and_return(session)
      strategy.authorize_params[:state]
    end

    before do
      token = Decidim::Valid::IdentityLink.issue!(user)
      pending = Decidim::Valid::IdentityLink.approve!(token, organization)
      session[Decidim::Valid::IdentityLink::SESSION_KEY] = pending
      oauth_state
    end

    it "requires the same OAuth transaction before consuming approval or creating an identity" do
      request.env["omniauth.auth"] = authentication
      expect { post :create, params: { state: "wrong-state" } }.not_to(change { user.identities.count })
      expect(controller.current_user).to be_nil
    end

    it "atomically links the certificate and establishes a certificate-authenticated session" do
      request.env["omniauth.auth"] = authentication
      post :create, params: { state: oauth_state }

      expect(user.identities.find_by!(provider: "idcat_mobil").uid).to eq(authentication[:uid])
      expect(user.reload.extended_data[Decidim::Valid::IdentityLink::DATA_KEY]).to be_nil
      expect(controller.current_user).to eq(user)
      expect(session[Decidim::Valid::IdentityLink::SESSION_KEY]).to be_nil
    end
  end
end
