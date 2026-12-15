# frozen_string_literal: true

module Decidim
  module Valid
    class AuthenticationError < StandardError; end

    module Authentication
      PROVIDER = "idcat_mobil"
      METHODS = %w(idcatmobil certificat).freeze
      LIFETIME = 30.minutes
      PENDING_KEY = "decidim.valid.pending"
      REQUEST_KEY = "decidim.valid.authentication"
      SESSION_KEY = "valid_certificate"

      def self.raw_data(data)
        data = data.deep_symbolize_keys
        {
          provider: data[:provider].to_s,
          uid: data[:uid],
          extra: (data[:extra].is_a?(Hash) ? data[:extra] : {}).slice(:method, :status)
        }
      end

      def self.valid?(data)
        data[:provider].to_s == PROVIDER && data[:uid].present? &&
          METHODS.include?(data.dig(:extra, :method)) && data.dig(:extra, :status) == "ok"
      end

      def self.certificate?(data)
        valid?(data) && data.dig(:extra, :method) == "certificat"
      end

      def self.payload(data)
        data = data.deep_symbolize_keys
        data.slice(:user_id, :identity_id, :provider, :uid).merge(
          raw_data: raw_data(data[:raw_data].is_a?(Hash) ? data[:raw_data] : {})
        )
      end

      def self.fresh?(timestamp)
        timestamp.is_a?(Integer) && timestamp <= Time.current.to_i &&
          timestamp > LIFETIME.ago.to_i
      end
    end
  end
end
