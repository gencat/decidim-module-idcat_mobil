# frozen_string_literal: true

module Decidim
  module Verifications
    # A Handler form object that just holds OAuth2 data provided by AOC when performing "VÀLid" authentication.
    class ValidHandler < AuthorizationHandler
      attribute :oauth_data, Hash, default: {}

      validates :unique_id, presence: true
      validate :supported_method?, :has_ok_status?, :consistent_identity?

      def self.handler_name
        "valid"
      end

      def unique_id
        oauth_data[:uid] if @authentication_checked
      end

      def metadata
        Decidim::Valid::Authentication.payload(oauth_data)
      end

      def user
        Decidim::User.find_by(id: oauth_data[:user_id]) if @authentication_checked
      end

      def to_partial_path
        "decidim/valid/verifications/form"
      end

      def valid_authentication?
        # Only the job calls this boundary; form parameters cannot set it.
        @authentication_checked = true
        errors.clear
        errors.add(:unique_id, :blank) if unique_id.blank?
        supported_method?
        has_ok_status?
        consistent_identity?
        errors.empty?
      end

      #-----------------------------------------------------------
      private

      #-----------------------------------------------------------

      def supported_method?
        return true if Decidim::Valid::Authentication::METHODS.include?(oauth_data.dig(:raw_data, :extra, :method))

        errors.add(:base, I18n.t("decidim.verifications.valid.errors.invalid_method"))
        false
      end

      def has_ok_status?
        return true if oauth_data.dig(:raw_data, :extra, :status) == "ok"

        errors.add(:base, I18n.t("decidim.verifications.valid.errors.invalid_status"))
        false
      end

      def consistent_identity?
        return true if matching_raw_identity? && matching_account_identity?

        errors.add(:base, I18n.t("decidim.verifications.valid.errors.invalid_identity"))
        false
      end

      def matching_raw_identity?
        raw_data = oauth_data[:raw_data]
        raw_data.is_a?(Hash) &&
          oauth_data[:provider].to_s == Decidim::Valid::Authentication::PROVIDER &&
          raw_data[:provider].to_s == oauth_data[:provider].to_s &&
          raw_data[:uid].present? && raw_data[:uid] == unique_id
      end

      def matching_account_identity?
        identity = Decidim::Identity.find_by(id: oauth_data[:identity_id], user:)
        identity.present? && identity.provider == oauth_data[:provider].to_s &&
          identity.uid == unique_id && identity.organization == user&.organization
      end
    end
  end
end
