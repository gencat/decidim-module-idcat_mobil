# frozen_string_literal: true

module Decidim
  module Valid
    # When VÀLid does not return an email (e.g. login with a digital certificate),
    # Decidim renders the "Complete your profile" form and the user is created on its submission.
    # The OmniAuth hash is only available on the callback request, so on that second request
    # the `raw_data` of the `decidim.user.omniauth_registration` event would be empty, and the
    # ValidHandler could not grant the authorization.
    #
    # This override keeps in the session the VÀLid fields needed by the ValidHandler
    # (no personal data) and restores them when the form is submitted for the same uid.
    #
    # Also, `raw_data` is never accepted from the request params, as it is not covered by the
    # `oauth_signature`.
    module OmniauthRegistrationsControllerOverride
      SESSION_KEY = "valid_oauth_data"
      EXTRA_KEYS = %w(method status assurance_level identifier_type).freeze

      def create
        if request.env["omniauth.auth"].present?
          store_valid_data_in_session
        else
          restore_valid_data_from_session
        end

        super

        session.delete(SESSION_KEY) if response.redirect?
      end

      private

      def store_valid_data_in_session
        auth = request.env["omniauth.auth"].to_hash.with_indifferent_access
        return session.delete(SESSION_KEY) unless auth[:provider].to_s == OnOmniauthRegistrationListener::PROVIDER

        session[SESSION_KEY] = {
          "uid" => auth[:uid].to_s,
          "extra" => auth.fetch(:extra, {}).to_hash.slice(*EXTRA_KEYS)
        }
      end

      def restore_valid_data_from_session
        user_params = params[:user]
        return unless user_params.is_a?(ActionController::Parameters)

        user_params.delete(:raw_data)

        data = session[SESSION_KEY]
        return if data.blank?
        return unless user_params[:provider].to_s == OnOmniauthRegistrationListener::PROVIDER
        return unless data["uid"].present? && data["uid"] == user_params[:uid].to_s

        user_params[:raw_data] = {
          provider: OnOmniauthRegistrationListener::PROVIDER,
          uid: data["uid"],
          extra: data["extra"]
        }
      end
    end
  end
end
