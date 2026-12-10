# frozen_string_literal: true

require "spec_helper"

module Decidim::Devise
  describe OmniauthRegistrationsController do
    routes { Decidim::Core::Engine.routes }

    let(:organization) { create(:organization) }
    let(:provider) { "idcat_mobil" }
    let(:uid) { "00000000T" }
    let(:extra) do
      { "identifier_type" => "1", "method" => "certificat", "assurance_level" => "substantial", "status" => "ok" }
    end
    let(:session_key) { Decidim::Valid::OmniauthRegistrationsControllerOverride::SESSION_KEY }
    let(:user_params) do
      {
        provider:,
        uid:,
        oauth_signature: Decidim::OmniauthRegistrationForm.create_signature(provider, uid),
        name: "Alice Cooper",
        nickname: "alice_cooper",
        email: "alice@example.org",
        tos_agreement: "1"
      }
    end

    before do
      request.env["devise.mapping"] = Devise.mappings[:user]
      request.env["decidim.current_organization"] = organization
    end

    def registration_payloads(&)
      payloads = []
      callback = ->(_name, payload) { payloads << payload }
      ActiveSupport::Notifications.subscribed(callback, "decidim.user.omniauth_registration", &)
      payloads
    end

    describe "OmniAuth callback without email (e.g. digital certificate)" do
      let(:omniauth_hash) do
        OmniAuth::AuthHash.new(
          provider:,
          uid:,
          info: { name: "Alice Cooper", email: nil, surname1: "COOPER" },
          credentials: { token: "SECRET_TOKEN" },
          extra:
        )
      end

      before { request.env["omniauth.auth"] = omniauth_hash }

      it "renders the complete your profile form and keeps only the VÀLid fields in the session" do
        post :create

        expect(response).to have_http_status(:unprocessable_entity)
        expect(session[session_key]).to eq("uid" => uid, "extra" => extra)
      end

      context "when the provider is not idcat_mobil" do
        let(:provider) { "facebook" }

        it "does not keep anything in the session" do
          session[session_key] = { "uid" => "other", "extra" => extra }

          post :create

          expect(session[session_key]).to be_nil
        end
      end
    end

    describe "complete your profile form submission" do
      context "when the session has the VÀLid data for the same uid" do
        before { session[session_key] = { "uid" => uid, "extra" => extra } }

        it "publishes the registration with the VÀLid data as raw_data" do
          payloads = registration_payloads { post :create, params: { user: user_params } }

          expect(payloads.size).to eq(1)
          raw_data = payloads.first[:raw_data].to_h.with_indifferent_access
          expect(raw_data[:uid]).to eq(uid)
          expect(raw_data[:extra]).to eq(extra)
        end

        it "removes the VÀLid data from the session once the user is created" do
          post :create, params: { user: user_params }

          expect(response).to be_redirect
          expect(session[session_key]).to be_nil
        end

        it "enqueues the verification" do
          expect { post :create, params: { user: user_params } }
            .to have_enqueued_job(Decidim::Valid::VerificationJob)
        end
      end

      context "when the session has the VÀLid data for another uid" do
        before { session[session_key] = { "uid" => "11111111H", "extra" => extra } }

        it "does not use it" do
          payloads = registration_payloads { post :create, params: { user: user_params } }

          expect(payloads.first[:raw_data]).to be_blank
        end
      end

      context "when raw_data comes in the request params" do
        let(:forged_raw_data) { { extra: { method: "idcatmobil", status: "ok" } } }

        it "ignores it" do
          payloads = registration_payloads { post :create, params: { user: user_params.merge(raw_data: forged_raw_data) } }

          expect(payloads.first[:raw_data]).to be_blank
        end
      end
    end
  end
end
