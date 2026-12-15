# frozen_string_literal: true

module Decidim
  module Valid
    #
    # Simply delegates the management of verifying IdCat mòbil to the VerificationJob.
    #
    class OnOmniauthRegistrationListener
      def self.on_omniauth_registration(oauth_data)
        oauth_data = oauth_data.deep_symbolize_keys
        return unless oauth_data[:provider].to_s == Authentication::PROVIDER

        VerificationJob.perform_later(Authentication.payload(oauth_data))
      end
    end
  end
end
