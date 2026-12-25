# frozen_string_literal: true

module Decidim
  module IdcatMobil
    # Resolves per-organization OmniAuth strategy options for IdCat mòbil.
    class OmniauthSetup
      def self.call(env)
        new(env).call
      end

      def initialize(env)
        @env = env
      end

      def call
        provider_config = enabled_provider_config
        raise OmniAuth::Error, "provider_disabled" unless provider_config

        strategy_options = @env["omniauth.strategy"].options
        strategy_options[:client_id] = resolve_option(provider_config, :client_id, "IDCAT_MOBIL_CLIENT_ID")
        strategy_options[:client_secret] = resolve_option(provider_config, :client_secret, "IDCAT_MOBIL_CLIENT_SECRET")
        strategy_options[:site] = resolve_option(provider_config, :site_url, "IDCAT_MOBIL_SITE_URL")
      end

      private

      def organization
        return @env["decidim.current_organization"] if @env["decidim.current_organization"].present?

        host = Rack::Request.new(@env).host
        return if host.blank?

        Decidim::Organization.find_by(host: host.downcase)
      end

      def enabled_provider_config
        config = organization&.enabled_omniauth_providers&.dig(:idcat_mobil)
        config if config.is_a?(Hash) && config[:enabled] != false
      end

      def resolve_option(provider_config, key, env_key)
        provider_config[key].presence ||
          default_provider_config[key].presence ||
          ENV.fetch(env_key, nil).presence
      end

      def default_provider_config
        config = Decidim.omniauth_providers&.dig(:idcat_mobil)
        config.is_a?(Hash) ? config : {}
      end
    end
  end
end
