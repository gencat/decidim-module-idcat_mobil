# frozen_string_literal: true

module Decidim
  module Valid
    module Registration
      def call
        raw_data = Authentication.raw_data(form.raw_data || {})
        validate_valid_authentication!(raw_data)
        require_administrator_certificate!(raw_data)

        super
      end

      private

      def validate_valid_authentication!(raw_data)
        return unless form.provider == Authentication::PROVIDER
        return if Authentication.valid?(raw_data) && raw_data[:uid] == form.uid

        raise AuthenticationError, "invalid_authentication"
      end

      def require_administrator_certificate!(raw_data)
        target = existing_identity&.user
        target ||= Decidim::User.find_by(email: verified_email, organization:) if verified_email.present?
        require_certificate_identity_link!(target, raw_data) unless existing_identity
        return unless SessionPolicy.required?(target)
        return if form.provider == Authentication::PROVIDER && Authentication.certificate?(raw_data)

        raise AuthenticationError, "certificate_required"
      end

      def require_certificate_identity_link!(user, raw_data)
        return unless user&.admin? && form.provider == Authentication::PROVIDER && Authentication.certificate?(raw_data)

        raise AuthenticationError, "identity_link_required"
      end

      def initialize_user
        super
        return unless form.provider == Authentication::PROVIDER &&
                      Authentication.certificate?(Authentication.raw_data(form.raw_data)) &&
                      verified_email.blank? && !@user.confirmed?

        @user.update!(extended_data: @user.extended_data.merge("valid_email_confirmation_required" => true))
      end
    end

    module CertificateConfirmation
      def active_for_authentication?
        super && !(extended_data["valid_email_confirmation_required"] && !confirmed?)
      end

      def inactive_message
        return :unconfirmed if extended_data["valid_email_confirmation_required"] && !confirmed?

        super
      end
    end
  end
end
