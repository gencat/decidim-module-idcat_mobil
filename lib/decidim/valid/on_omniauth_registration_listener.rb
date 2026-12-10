# frozen_string_literal: true

module Decidim
  module Valid
    #
    # Simply delegates the management of verifying IdCat mòbil to the VerificationJob.
    #
    class OnOmniauthRegistrationListener
      PROVIDER = "idcat_mobil"

      # Called after a user registers via OmniAuth.
      def self.on_omniauth_registration(oauth_data)
        return unless idcat_mobil?(oauth_data)

        VerificationJob.perform_later(oauth_data)
      end

      # Called after an already registered user logs in via OmniAuth.
      # Retries the verification (e.g. it failed or it has expired), without notifying the user if it fails again.
      def self.on_omniauth_login(oauth_data)
        return unless idcat_mobil?(oauth_data)

        VerificationJob.perform_later(oauth_data, notify_invalid: false)
      end

      def self.idcat_mobil?(oauth_data)
        oauth_data.with_indifferent_access[:provider].to_s == PROVIDER
      end
    end
  end
end
