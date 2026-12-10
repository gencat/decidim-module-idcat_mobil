# frozen_string_literal: true

module Decidim
  module Verifications
    # A Handler form object that just holds OAuth2 data provided by AOC when performing "VÀLid" authentication.
    class ValidHandler < AuthorizationHandler
      attribute :oauth_data, Hash

      validates :unique_id, presence: true
      validate :accepted_method?, :has_ok_status?

      # The Authorization must be named as the registered workflow (:valid), not as the class
      # ("valid_handler"), otherwise the permissions requiring the "valid" authorization never find it.
      def self.handler_name
        "valid"
      end

      def unique_id
        oauth_data[:uid]
      end

      def metadata
        oauth_data
      end

      def user
        Decidim::User.find_by(id: oauth_data[:user_id])
      end

      def to_partial_path
        "decidim/valid/verifications/form"
      end

      #-----------------------------------------------------------
      private

      #-----------------------------------------------------------

      def accepted_method?
        return true if Decidim::Valid.accepted_methods.include?(oauth_data.dig(:raw_data, :extra, :method))

        errors.add(:base, I18n.t("decidim.verifications.valid.errors.invalid_method", accepted_methods: Decidim::Valid.accepted_methods.join(", ")))
        false
      end

      def has_ok_status?
        return true if oauth_data.dig(:raw_data, :extra, :status) == "ok"

        errors.add(:base, I18n.t("decidim.verifications.valid.errors.invalid_status"))
        false
      end
    end
  end
end
