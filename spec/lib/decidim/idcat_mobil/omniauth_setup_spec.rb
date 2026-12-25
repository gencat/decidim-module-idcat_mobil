# frozen_string_literal: true

require "spec_helper"

module Decidim::IdcatMobil
  describe OmniauthSetup, type: :request do
    let(:global_client_id) { "global-client-id" }
    let(:global_client_secret) { "global-client-secret" }
    let(:global_site_url) { "https://valid-global.example.org" }

    let(:organization) do
      create(:organization, host: "enabled.example.org")
    end

    let(:disabled_organization) do
      create(
        :organization,
        host: "disabled.example.org",
        omniauth_settings: {
          "omniauth_settings_idcat_mobil_enabled" => false
        }
      )
    end

    let(:tenant_organization) do
      create(
        :organization,
        host: "tenant.example.org",
        omniauth_settings: {
          "omniauth_settings_idcat_mobil_enabled" => true,
          "omniauth_settings_idcat_mobil_client_id" => Decidim::AttributeEncryptor.encrypt("tenant-client-id"),
          "omniauth_settings_idcat_mobil_client_secret" => Decidim::AttributeEncryptor.encrypt("tenant-client-secret"),
          "omniauth_settings_idcat_mobil_site_url" => Decidim::AttributeEncryptor.encrypt("https://valid-tenant.example.org")
        }
      )
    end

    around do |example|
      original_env = %w(IDCAT_MOBIL_CLIENT_ID IDCAT_MOBIL_CLIENT_SECRET IDCAT_MOBIL_SITE_URL).index_with { |key| ENV.fetch(key, nil) }
      original_provider = Decidim.omniauth_providers[:idcat_mobil]&.dup
      original_test_mode = OmniAuth.config.test_mode

      OmniAuth.config.test_mode = false
      ENV["IDCAT_MOBIL_CLIENT_ID"] = global_client_id
      ENV["IDCAT_MOBIL_CLIENT_SECRET"] = global_client_secret
      ENV["IDCAT_MOBIL_SITE_URL"] = global_site_url
      Decidim.omniauth_providers[:idcat_mobil] = {
        enabled: true,
        client_id: global_client_id,
        client_secret: global_client_secret,
        site_url: global_site_url,
        icon_path: "media/images/idcat_mobil-icon.svg"
      }

      example.run
    ensure
      OmniAuth.config.test_mode = original_test_mode
      Decidim.omniauth_providers[:idcat_mobil] = original_provider
      original_env.each { |key, value| ENV[key] = value }
    end

    describe ".call" do
      let(:strategy) { OmniAuth::Strategies::IdCatMobil.new(->(_) { [200, {}, []] }) }

      it "resolves the organization case-insensitively by host when decidim.current_organization is absent" do
        env = Rack::MockRequest.env_for("http://#{tenant_organization.host.upcase}/users/auth/idcat_mobil").merge(
          "omniauth.strategy" => strategy
        )

        described_class.call(env)

        expect(strategy.options[:client_id]).to eq("tenant-client-id")
        expect(strategy.options[:client_secret]).to eq("tenant-client-secret")
        expect(strategy.options[:site]).to eq("https://valid-tenant.example.org")
      end

      it "uses env['decidim.current_organization'] when already populated by middleware" do
        env = Rack::MockRequest.env_for("http://unmatched.example.org/users/auth/idcat_mobil").merge(
          "decidim.current_organization" => tenant_organization,
          "omniauth.strategy" => strategy
        )

        described_class.call(env)

        expect(strategy.options[:client_id]).to eq("tenant-client-id")
        expect(strategy.options[:client_secret]).to eq("tenant-client-secret")
        expect(strategy.options[:site]).to eq("https://valid-tenant.example.org")
      end

      it "falls back to ENV when per-organization overrides and Decidim.omniauth_providers omit a value" do
        Decidim.omniauth_providers[:idcat_mobil] = {
          enabled: false,
          client_id: nil,
          client_secret: nil,
          site_url: nil,
          icon_path: "media/images/idcat_mobil-icon.svg"
        }
        partial_tenant = create(
          :organization,
          host: "env-fallback.example.org",
          omniauth_settings: {
            "omniauth_settings_idcat_mobil_enabled" => true,
            "omniauth_settings_idcat_mobil_client_id" => Decidim::AttributeEncryptor.encrypt("partial-client-id"),
            "omniauth_settings_idcat_mobil_client_secret" => "",
            "omniauth_settings_idcat_mobil_site_url" => ""
          }
        )
        env = Rack::MockRequest.env_for("http://#{partial_tenant.host}/users/auth/idcat_mobil").merge(
          "omniauth.strategy" => strategy
        )

        described_class.call(env)

        expect(strategy.options[:client_id]).to eq("partial-client-id")
        expect(strategy.options[:client_secret]).to eq(global_client_secret)
        expect(strategy.options[:site]).to eq(global_site_url)
      end

      it "raises OmniAuth::Error when the host is blank" do
        env = { "omniauth.strategy" => strategy }

        expect { described_class.call(env) }.to raise_error(OmniAuth::Error, "provider_disabled")
        expect(strategy.options[:client_id]).to be_nil
        expect(strategy.options[:client_secret]).to be_nil
        expect(strategy.options[:site]).to be_nil
      end
    end

    context "when idcat_mobil is enabled for the organization" do
      it "redirects to the configured AOC authorize URL with the organization credentials" do
        post "http://#{tenant_organization.host}/users/auth/idcat_mobil"

        expect(response).to have_http_status(:found)
        redirect_uri = URI.parse(response.location)
        expect("#{redirect_uri.scheme}://#{redirect_uri.host}").to eq("https://valid-tenant.example.org")
        expect(Rack::Utils.parse_query(redirect_uri.query)["client_id"]).to eq("tenant-client-id")
        expect(request.env["omniauth.strategy"].options[:client_secret]).to eq("tenant-client-secret")
      end

      it "allows per-organization enablement when the global default is disabled" do
        Decidim.omniauth_providers[:idcat_mobil][:enabled] = false

        post "http://#{tenant_organization.host}/users/auth/idcat_mobil"

        expect(response).to have_http_status(:found)
        redirect_uri = URI.parse(response.location)
        expect("#{redirect_uri.scheme}://#{redirect_uri.host}").to eq("https://valid-tenant.example.org")
        expect(Rack::Utils.parse_query(redirect_uri.query)["client_id"]).to eq("tenant-client-id")
      end

      it "resolves the organization when the Host header uses mixed case" do
        post "http://#{tenant_organization.host.upcase}/users/auth/idcat_mobil"

        expect(response).to have_http_status(:found)
        redirect_uri = URI.parse(response.location)
        expect("#{redirect_uri.scheme}://#{redirect_uri.host}").to eq("https://valid-tenant.example.org")
        expect(Rack::Utils.parse_query(redirect_uri.query)["client_id"]).to eq("tenant-client-id")
      end

      it "falls back to Decidim.omniauth_providers defaults when per-organization overrides leave fields blank" do
        ENV.delete("IDCAT_MOBIL_CLIENT_ID")
        ENV.delete("IDCAT_MOBIL_CLIENT_SECRET")
        ENV.delete("IDCAT_MOBIL_SITE_URL")
        Decidim.omniauth_providers[:idcat_mobil] = {
          enabled: true,
          client_id: "initializer-client-id",
          client_secret: "initializer-client-secret",
          site_url: "https://valid-initializer.example.org",
          icon_path: "media/images/idcat_mobil-icon.svg"
        }
        partial_tenant = create(
          :organization,
          host: "partial.example.org",
          omniauth_settings: {
            "omniauth_settings_idcat_mobil_enabled" => true,
            "omniauth_settings_idcat_mobil_client_id" => Decidim::AttributeEncryptor.encrypt("partial-client-id"),
            "omniauth_settings_idcat_mobil_client_secret" => "",
            "omniauth_settings_idcat_mobil_site_url" => ""
          }
        )

        post "http://#{partial_tenant.host}/users/auth/idcat_mobil"

        expect(response).to have_http_status(:found)
        redirect_uri = URI.parse(response.location)
        expect("#{redirect_uri.scheme}://#{redirect_uri.host}").to eq("https://valid-initializer.example.org")
        expect(Rack::Utils.parse_query(redirect_uri.query)["client_id"]).to eq("partial-client-id")
        expect(request.env["omniauth.strategy"].options[:client_secret]).to eq("initializer-client-secret")
      end
    end

    context "when idcat_mobil is disabled for the organization" do
      it "fails authentication without redirecting to AOC or falling back to ENV credentials" do
        post "http://#{disabled_organization.host}/users/auth/idcat_mobil"

        expect(response).to have_http_status(:found)
        expect(response.location).to eq("http://#{disabled_organization.host}/users/sign_in")
        expect(request.env["omniauth.error.type"]).to eq(:provider_disabled)
        expect(request.env["omniauth.strategy"].options[:client_id]).to be_nil
        expect(request.env["omniauth.strategy"].options[:client_secret]).to be_nil
        expect(request.env["omniauth.strategy"].options[:site]).to be_nil
      end

      it "fails callback authentication before contacting AOC" do
        get "http://#{disabled_organization.host}/users/auth/idcat_mobil/callback", params: { code: "dummy", state: "dummy" }

        expect(response).to have_http_status(:found)
        expect(response.location).to eq("http://#{disabled_organization.host}/users/sign_in")
        expect(request.env["omniauth.error.type"]).to eq(:provider_disabled)
        expect(request.env["omniauth.strategy"].options[:client_id]).to be_nil
        expect(request.env["omniauth.strategy"].options[:client_secret]).to be_nil
        expect(request.env["omniauth.strategy"].options[:site]).to be_nil
      end
    end

    context "when idcat_mobil is globally disabled" do
      before do
        Decidim.omniauth_providers[:idcat_mobil][:enabled] = false
      end

      it "fails authentication even when IDCAT_MOBIL_* ENV variables are set" do
        post "http://#{organization.host}/users/auth/idcat_mobil"

        expect(response).to have_http_status(:found)
        expect(response.location).to eq("http://#{organization.host}/users/sign_in")
        expect(request.env["omniauth.error.type"]).to eq(:provider_disabled)
        expect(request.env["omniauth.strategy"].options[:client_id]).to be_nil
      end
    end

    context "when the request host does not match any organization" do
      it "fails authentication without falling back to ENV credentials" do
        post "http://unknown.example.org/users/auth/idcat_mobil"

        expect(response).to have_http_status(:found)
        expect(response.location).not_to start_with(global_site_url)
        expect(request.env["omniauth.error.type"]).to eq(:provider_disabled)
        expect(request.env["omniauth.strategy"].options[:client_id]).to be_nil
        expect(request.env["omniauth.strategy"].options[:client_secret]).to be_nil
        expect(request.env["omniauth.strategy"].options[:site]).to be_nil
      end
    end
  end
end
